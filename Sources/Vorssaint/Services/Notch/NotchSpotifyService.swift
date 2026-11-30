// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Network

/// Connects a Spotify account so the island can show whether the playing
/// song is in Liked Songs and change that. Sign-in uses PKCE through the
/// default browser and a one-shot listener on the loopback address. Tokens
/// sit in an owner-only file in the app's container, never in a settings
/// backup and never in the Keychain, which would ask for access whenever a
/// rebuilt app no longer matched the one that saved them.
@MainActor
final class NotchSpotifyService: ObservableObject {
    static let shared = NotchSpotifyService()

    enum Connection: Equatable { case disconnected, connecting, connected, failed }
    @Published private(set) var connection: Connection = .disconnected
    /// The song Spotify reports, once it matches the island's recording.
    @Published private(set) var item: NotchSpotifySupport.Item?
    @Published private(set) var saved: Bool?
    @Published private(set) var busy = false
    @Published private(set) var actionFailed = false
    @Published private(set) var needsReconnect = false
    /// The last sign-in was declined on Spotify's page, so no account was added.
    @Published private(set) var signInCancelled = false
    /// Another app holds the sign-in port, as the other Vorssaint build can.
    @Published private(set) var portBusy = false
    /// Disconnect could not remove the saved account, so it was kept.
    @Published private(set) var disconnectFailed = false

    private var tokens: NotchSpotifySupport.Tokens?
    private var listener: NWListener?
    /// Opened once the listener is ready, so the browser never reaches a
    /// port this sign-in could not take.
    private var pendingAuthorization: URL?
    /// Connections accepted for the current sign-in whose request has not
    /// arrived yet, such as a browser's preconnect; ending the sign-in ends them.
    private var waitingConnections: [NWConnection] = []
    private var exchangeRequest: Task<(Data, Int)?, Never>?
    private var lookup: Task<Void, Never>?
    @Published private(set) var matchedSong: Song?
    private var lookupSong: Song?
    private var accountGeneration = UUID()
    private var mutationID: UUID?
    private var mutation: Task<Void, Never>?
    /// Likes or removals already sent when their song was left. They are let
    /// finish, and a lookup of the same song waits for them, so it cannot read
    /// the saved state from before the change.
    private var retiredWrites: [String: (id: UUID, task: Task<Void, Never>)] = [:]
    private var signInTimeout: Task<Void, Never>?
    private var playbackObserver: AnyCancellable?
    private let session: URLSession

    private init() {
        // Nothing from these calls belongs on disk: no cache and no cookies.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
        // An account belongs to the client ID that signed it in; a restored
        // backup with another client ID starts signed out, and the account
        // that cannot be used is removed rather than left on disk.
        if let saved = TokenStore.load() {
            if saved.belongs(to: clientID) { tokens = saved } else { TokenStore.delete() }
        }
        connection = tokens == nil ? .disconnected : .connected
    }

    var clientID: String {
        (UserDefaults.standard.string(forKey: DefaultsKey.notchSpotifyClientID) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Sign-in

    func connect() {
        guard connection != .connecting, AppFeature.notchSpotify.isAvailable else { return }
        let clientID = clientID
        guard NotchSpotifySupport.validClientID(clientID) else { connection = .failed; return }
        invalidateRequests()
        needsReconnect = false
        actionFailed = false
        signInCancelled = false
        portBusy = false
        let verifier = NotchSpotifySupport.randomToken()
        let state = NotchSpotifySupport.randomToken(bytes: 16)
        guard let url = NotchSpotifySupport.authorizationURL(clientID: clientID, verifier: verifier, state: state),
              startListener(clientID: clientID, verifier: verifier, state: state) else { connection = .failed; return }
        connection = .connecting
        pendingAuthorization = url
        // An abandoned sign-in frees the port again. Nothing went wrong, so
        // Settings offers Connect again rather than an error.
        signInTimeout?.cancel()
        signInTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(180))
            guard let self, !Task.isCancelled, self.connection == .connecting else { return }
            self.stopListener()
            self.connection = self.tokens == nil ? .disconnected : .connected
        }
    }

    /// Follows the island's song from launch, while the island is still
    /// closed, so the heart is ready with everything else when it opens.
    func syncWithPreferences() {
        guard AppFeature.notchSpotify.isAvailable else { stop(); return }
        guard playbackObserver == nil else { return }
        playbackObserver = NotchMusicService.shared.$playback
            .map { Song($0) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] song in MainActor.assumeIsolated { self?.refresh(song) } }
    }

    struct Song: Equatable {
        let recording: NotchMusicIdentity?
        let context: NotchPlaybackContext?

        init(_ playback: NotchPlayback?) {
            recording = playback.map(NotchMusicIdentity.init)
            context = playback?.commandContext
        }

        var title: String? { recording?.title }

        func matches(_ item: NotchSpotifySupport.Item) -> Bool {
            guard let recording else { return false }
            return NotchSpotifySupport.matches(title: recording.title, artist: recording.artist,
                                               album: recording.album, duration: recording.duration,
                                               identifier: recording.itemIdentifier, item: item)
        }
    }

    func offersHeart(for playback: NotchPlayback?) -> Bool {
        guard AppFeature.notchSpotify.isAvailable, let playback else { return false }
        return playback.track.appBundleIdentifier == NotchSpotifySupport.bundleIdentifier
            || matchedSong == Song(playback)
    }

    func hasSavedAnswer(for playback: NotchPlayback?) -> Bool {
        playback != nil && saved != nil && item != nil && matchedSong == Song(playback)
    }

    /// Turning the feature off ends any sign-in and lookup but keeps the
    /// account, so turning it back on needs no new sign-in.
    func stop() {
        playbackObserver?.cancel()
        playbackObserver = nil
        if connection == .connecting { connection = tokens == nil ? .disconnected : .connected }
        stopListener()
        invalidateRequests()
        actionFailed = false
    }

    func disconnect() {
        // An account file that stayed would sign back in at the next launch.
        guard TokenStore.delete() else { disconnectFailed = true; return }
        forget()
    }

    /// Ends every use of the account in memory.
    private func forget() {
        stopListener()
        invalidateRequests()
        tokens = nil
        disconnectFailed = false
        needsReconnect = false
        actionFailed = false
        signInCancelled = false
        connection = .disconnected
    }

    private func cancelMutation() {
        mutationID = nil
        mutation?.cancel()
        mutation = nil
        busy = false
        retiredWrites.values.forEach { $0.task.cancel() }
        retiredWrites = [:]
    }

    /// The song changed while a like or removal was on its way. Its result
    /// no longer belongs on screen, but Spotify may already have it, so the
    /// request is let finish rather than cancelled.
    private func retireMutation() {
        if let mutation, let mutationID, let uri = item?.uri { retiredWrites[uri] = (mutationID, mutation) }
        mutationID = nil
        mutation = nil
        busy = false
    }

    private func invalidateRequests() {
        accountGeneration = UUID()
        exchangeRequest?.cancel()
        exchangeRequest = nil
        lookup?.cancel()
        lookup = nil
        lookupSong = nil
        matchedSong = nil
        cancelMutation()
        item = nil
        saved = nil
    }

    private func accessLost() {
        let previousMatch = matchedSong
        // The account no longer works, so it goes even if the file cannot.
        TokenStore.delete()
        forget()
        matchedSong = previousMatch
        needsReconnect = true
        actionFailed = true
        connection = .failed
    }

    private func startListener(clientID: String, verifier: String, state: String) -> Bool {
        stopListener()
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: NotchSpotifySupport.callbackPort)!)
        parameters.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: parameters) else { return false }
        // Bound to this listener, so a callback from an earlier sign-in cannot
        // end or finish a newer one.
        listener.newConnectionHandler = { [weak self, weak listener] connection in
            MainActor.assumeIsolated { self?.waitingConnections.append(connection) }
            connection.start(queue: .main)
            Self.readRequest(connection) { data in
                let request = String(decoding: data, as: UTF8.self)
                let callback = NotchSpotifySupport.callback(fromRequest: request, expectedState: state)
                // The browser waits on this request, so its page can say how
                // the sign-in actually ended.
                Task { @MainActor [weak self, weak listener] in
                    self?.waitingConnections.removeAll { $0 === connection }
                    let page = await self?.finishSignIn(callback, from: listener, clientID: clientID, verifier: verifier)
                    connection.send(content: NotchSpotifySupport.callbackResponse(page: page),
                                    completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            Task { @MainActor [weak self, weak listener] in
                guard let self, let listener, self.listener === listener, self.connection == .connecting else { return }
                switch state {
                case .ready:
                    if let url = self.pendingAuthorization {
                        self.pendingAuthorization = nil
                        NSWorkspace.shared.open(url)
                    }
                case .failed(let error):
                    self.stopListener()
                    self.portBusy = error == .posix(.EADDRINUSE)
                    self.connection = .failed
                default: break
                }
            }
        }
        listener.start(queue: .main)
        self.listener = listener
        return true
    }

    private func stopListener() {
        signInTimeout?.cancel()
        listener?.cancel()
        listener = nil
        pendingAuthorization = nil
        waitingConnections.forEach { $0.cancel() }
        waitingConnections = []
    }

    /// Reads the browser's request through the end of its headers, however
    /// many pieces it arrives in, up to a size limit.
    nonisolated private static func readRequest(_ connection: NWConnection, _ received: Data = Data(),
                                                completion: @escaping @Sendable (Data) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: max(1, 16 * 1024 - received.count)) { data, _, isComplete, error in
            var request = received
            if let data { request.append(data) }
            if request.range(of: Data("\r\n\r\n".utf8)) != nil || isComplete || error != nil || request.count >= 16 * 1024 {
                completion(request)
            } else {
                readRequest(connection, request, completion: completion)
            }
        }
    }

    /// Ends the sign-in a callback reports and returns the page the browser
    /// shows for it: success only once Spotify has handed over the tokens.
    /// A request without the expected state, such as the browser's favicon,
    /// gets no page and the sign-in keeps waiting.
    private func finishSignIn(_ callback: NotchSpotifySupport.Callback, from origin: AnyObject?,
                              clientID: String, verifier: String) async -> String? {
        if callback == .invalid { return nil }
        let text = FeatureStrings.notchSpotify(L10n.shared.language)
        // Only the current attempt's listener may finish it. The first
        // callback stops that listener, so a second one already accepted, or
        // one queued by an earlier attempt, cannot spend a code or undo it.
        guard connection == .connecting, let origin, listener === origin else { return text.signInFailed }
        stopListener()
        switch callback {
        case .invalid: return nil
        case .denied:
            signInCancelled = tokens == nil
            connection = tokens == nil ? .disconnected : .connected
            return text.signInCancelled
        case .failed:
            connection = tokens == nil ? .failed : .connected
            return text.signInFailed
        case .code(let code):
            let signedIn = await exchange(code: code, clientID: clientID, verifier: verifier)
            // In the language in use once the exchange is over.
            let result = FeatureStrings.notchSpotify(L10n.shared.language)
            return signedIn ? result.signedIn : result.signInFailed
        }
    }

    private func exchange(code: String, clientID: String, verifier: String) async -> Bool {
        let body = NotchSpotifySupport.formBody([("grant_type", "authorization_code"), ("code", code),
                                                 ("redirect_uri", NotchSpotifySupport.redirectURI),
                                                 ("client_id", clientID), ("code_verifier", verifier)])
        let generation = accountGeneration
        // Held so that turning the feature off or disconnecting cancels it.
        let request = Task { await tokenRequest(body) }
        exchangeRequest = request
        let reply = await request.value
        guard generation == accountGeneration, !Task.isCancelled, !request.isCancelled else { return false }
        exchangeRequest = nil
        guard let (data, status) = reply, status == 200,
              var tokens = NotchSpotifySupport.tokens(from: data) else {
            connection = .failed; return false
        }
        tokens.clientID = clientID
        // An account that could not be saved would vanish at the next launch.
        guard TokenStore.save(tokens) else { connection = .failed; return false }
        self.tokens = tokens
        needsReconnect = false
        actionFailed = false
        connection = .connected
        reload()
        return true
    }

    private func tokenRequest(_ body: Data) async -> (Data, Int)? {
        var request = URLRequest(url: NotchSpotifySupport.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        guard let (data, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return nil }
        return (data, status)
    }

    private func store(_ tokens: NotchSpotifySupport.Tokens) {
        self.tokens = tokens
        TokenStore.save(tokens)
    }

    /// A fresh access token, refreshed when it is about to expire. Only a
    /// refresh Spotify refuses, as when access was removed from the account,
    /// signs out; being offline keeps the account for the next try.
    /// `reportFailure` is off for a write whose song may have been left by
    /// the time it fails: its failure belongs to no heart on screen.
    private func accessToken(reportFailure: Bool = true) async -> String? {
        guard let tokens else { return nil }
        // A different client ID cannot use or refresh this account: sign in again.
        guard tokens.belongs(to: clientID) else { TokenStore.delete(); forget(); return nil }
        if tokens.isFresh() { return tokens.accessToken }
        let body = NotchSpotifySupport.formBody([("grant_type", "refresh_token"), ("refresh_token", tokens.refreshToken),
                                                 ("client_id", clientID)])
        let generation = accountGeneration
        let reply = await tokenRequest(body)
        guard generation == accountGeneration, !Task.isCancelled else { return nil }
        guard let (data, status) = reply else { if reportFailure { actionFailed = true }; return nil }
        guard status == 200, var renewed = NotchSpotifySupport.tokens(from: data, previousRefreshToken: tokens.refreshToken) else {
            if NotchSpotifySupport.refreshRevoked(status: status) { accessLost() }
            else if reportFailure { actionFailed = true }
            return nil
        }
        renewed.clientID = tokens.clientID
        store(renewed)
        return renewed.accessToken
    }

    // MARK: Liked Songs

    /// Finds the song Spotify is playing and whether it is saved. Spotify
    /// can trail the island by a moment after a skip, in its own app and in
    /// the web player alike, so a different song is asked about again before
    /// the heart gives up on it.
    private func refresh(_ song: Song, force: Bool = false) {
        let title = song.title
        guard connection == .connected, AppFeature.notchSpotify.isAvailable else { return }
        guard force || song != lookupSong else { return }
        if matchedSong != song {
            retireMutation()
            item = nil
            saved = nil
            matchedSong = nil
        } else if busy { return }
        actionFailed = false
        lookupSong = song
        lookup?.cancel()
        guard title != nil else { return }
        lookup = Task { [weak self] in
            for attempt in 0..<3 {
                if attempt > 0 { try? await Task.sleep(for: .seconds(1.5)) }
                guard let self, !Task.isCancelled else { return }
                guard let current = await self.currentItem() else { continue }
                guard !Task.isCancelled, song.matches(current) else { continue }
                self.matchedSong = song
                if let write = self.retiredWrites[current.uri] { await write.task.value }
                guard !Task.isCancelled else { return }
                let saved = await self.contains(current.uri)
                guard !Task.isCancelled else { return }
                self.item = current
                self.saved = saved
                self.actionFailed = saved == nil
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.item = nil
            self.saved = nil
        }
    }

    /// Asks again for the same song, as when the island opens: the song may
    /// have been liked on another device. The heart keeps its last answer
    /// on screen until the new one lands.
    func reload() {
        guard !busy else { return }
        refresh(Song(NotchMusicService.shared.playback), force: true)
    }

    func toggleSaved() {
        guard connection == .connected, AppFeature.notchSpotify.isAvailable,
              let item, let saved, !busy,
              matchedSong == Song(NotchMusicService.shared.playback) else { return }
        lookup?.cancel()
        busy = true
        actionFailed = false
        let wanted = !saved
        let requestID = UUID()
        let generation = accountGeneration
        mutationID = requestID
        mutation = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.mutationID == requestID {
                    self.busy = false
                    self.mutationID = nil
                    self.mutation = nil
                }
                if self.retiredWrites[item.uri]?.id == requestID { self.retiredWrites[item.uri] = nil }
            }
            let done = await self.send(wanted ? "PUT" : "DELETE", uri: item.uri)
            guard !Task.isCancelled, self.accountGeneration == generation,
                  self.mutationID == requestID, self.item == item else { return }
            // Only Spotify's successful response confirms a change. A failed
            // request keeps the last known state and a persistent retry hint.
            if done { self.saved = wanted }
            self.actionFailed = !done
        }
    }

    private func currentItem() async -> NotchSpotifySupport.Item? {
        guard let components = URLComponents(url: NotchSpotifySupport.apiBase.appendingPathComponent("me/player/currently-playing"),
                                             resolvingAgainstBaseURL: false) else { return nil }
        guard let url = components.url, let (data, status) = await api("GET", url: url), status == 200 else { return nil }
        return NotchSpotifySupport.currentItem(from: data)
    }

    private func contains(_ uri: String) async -> Bool? {
        guard let url = NotchSpotifySupport.libraryURL("me/library/contains", uri: uri),
              let (data, status) = await api("GET", url: url), status == 200 else { return nil }
        return NotchSpotifySupport.saved(from: data)
    }

    private func send(_ method: String, uri: String) async -> Bool {
        guard let url = NotchSpotifySupport.libraryURL("me/library", uri: uri),
              let (_, status) = await api(method, url: url, reportFailure: false) else { return false }
        return (200..<300).contains(status)
    }

    private func api(_ method: String, url: URL, reportFailure: Bool = true) async -> (Data, Int)? {
        let generation = accountGeneration
        guard var token = await accessToken(reportFailure: reportFailure), generation == accountGeneration, !Task.isCancelled else { return nil }
        // A 401 may just be an expired token. Refresh and retry once; a second
        // 401 or a 403 requires the person to restore access and reconnect.
        for attempt in 0..<2 {
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let reply = try? await session.data(for: request)
            guard generation == accountGeneration, !Task.isCancelled else { return nil }
            guard let (data, response) = reply,
                  let status = (response as? HTTPURLResponse)?.statusCode else {
                if reportFailure { actionFailed = true }
                return nil
            }
            if status == 401, attempt == 0 {
                tokens?.expiresAt = .distantPast
                guard let renewed = await accessToken(reportFailure: reportFailure), generation == accountGeneration, !Task.isCancelled else { return nil }
                token = renewed
                continue
            }
            if status == 401 || status == 403 {
                accessLost()
                return nil
            }
            if status >= 400, reportFailure { actionFailed = true }
            return (data, status)
        }
        return nil
    }

    // MARK: Storage

    private enum TokenStore {
        static var file: URL? {
            PrivateFileStore.containerURL?.appendingPathComponent("Spotify", isDirectory: true)
                .appendingPathComponent("account.json")
        }

        static func load() -> NotchSpotifySupport.Tokens? {
            guard let file, let data = try? Data(contentsOf: file) else { return nil }
            return try? JSONDecoder().decode(NotchSpotifySupport.Tokens.self, from: data)
        }

        @discardableResult
        static func save(_ tokens: NotchSpotifySupport.Tokens) -> Bool {
            guard let file, PrivateFileStore.createDirectory(at: file.deletingLastPathComponent()),
                  let data = try? JSONEncoder().encode(tokens) else { return false }
            return PrivateFileStore.write(data, to: file)
        }

        /// Whether no saved account is left; a file that was never there counts.
        @discardableResult
        static func delete() -> Bool {
            guard let file else { return true }
            do { try FileManager.default.removeItem(at: file) } catch let error as CocoaError where error.code == .fileNoSuchFile {
                return true
            } catch {
                return false
            }
            return true
        }
    }
}
