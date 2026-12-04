// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Runs the production request and mutation bodies against a suspended transport.
/// No requests reach Spotify and no account files are read or written.
enum NotchSpotifyRequestTests {
    @MainActor final class Session {
        var requests: [URLRequest] = []
        var pending: [CheckedContinuation<(Data, URLResponse), Error>] = []
        /// The request each pending reply answers, in the same order.
        var waiting: [URLRequest] = []
        func data(for request: URLRequest) async throws -> (Data, URLResponse) {
            requests.append(request)
            waiting.append(request)
            return try await withCheckedThrowingContinuation { pending.append($0) }
        }
        func finish(_ status: Int, _ body: String = "") { finish(at: 0, status, body) }
        /// Answers the oldest pending request whose method is the one given.
        func finish(method: String, _ status: Int, _ body: String = "") {
            finish(at: waiting.firstIndex { $0.httpMethod == method }!, status, body)
        }
        private func finish(at index: Int, _ status: Int, _ body: String) {
            let url = waiting.remove(at: index).url!
            pending.remove(at: index).resume(returning: (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status,
                                                                                         httpVersion: nil, headerFields: nil)!))
        }
        func fail(_ error: Error = URLError(.notConnectedToInternet)) {
            waiting.removeFirst()
            pending.removeFirst().resume(throwing: error)
        }
    }

    @MainActor final class Service {
        enum Connection { case disconnected, connecting, connected, failed }
        var connection: Connection = .connected
        var item: NotchSpotifySupport.Item? = .init(uri: "spotify:track:4uLU6hMCjMI75M1A2tKUQC", name: "Song")
        var saved: Bool? = false
        var busy = false
        var actionFailed = false
        var needsReconnect = false
        var signInCancelled = false
        /// Stands in for the loopback listener: present while a sign-in waits.
        final class Listener {}
        var listener: Service.Listener?
        var exchangeRequest: Task<(Data, Int)?, Never>?
        var disconnectFailed = false
        var retiredWrites: [String: (id: UUID, task: Task<Void, Never>)] = [:]
        var tokens: NotchSpotifySupport.Tokens? = .init(accessToken: "test-access", refreshToken: "test-refresh",
                                                        expiresAt: .distantFuture)
        var accountGeneration = UUID()
        var mutationID: UUID?
        var mutation: Task<Void, Never>?
        var lookup: Task<Void, Never>?
        var lookupSong: Song?
        var matchedSong: Song?
        let session = Session()
        let clientID = "0123456789abcdef0123456789abcdef"
        func stopListener() { listener = nil }
        enum TokenStore {
            static var saves = true
            @discardableResult static func save(_ tokens: NotchSpotifySupport.Tokens) -> Bool { saves }
            static var deletes = true
            @discardableResult static func delete() -> Bool { deletes }
        }
        init() {
            let current = NotchSpotifyRequestTests.playback()
            NotchMusicService.shared.playback = current
            lookupSong = Song(current)
            matchedSong = lookupSong
        }
        enum AppFeature { static let notchSpotify = Feature(); struct Feature { var isAvailable = true } }
        enum NotchMusicService {
            static var shared = Player()
            struct Player { var playback: NotchPlayback? = nil }
        }
    }

    static func playback(title: String = "Song", artist: String = "Artist", album: String = "Album",
                         identifier: String? = nil, revision: UUID? = nil) -> NotchPlayback {
        let track = RadialNowPlayingSnapshot(title: title, artist: artist, album: album, artworkData: nil,
                                             appBundleIdentifier: "browser", appPID: 42)
        return NotchPlayback(track: track, isPlaying: true, elapsed: 0, duration: 180, rate: 1,
                             sampledAt: Date(), canSeek: false, itemIdentifier: identifier,
                             commandContext: revision.map { NotchPlaybackContext(pid: 42, revision: $0) })
    }

    @MainActor struct MusicView {
        var service: Service.NotchMusicService.Player
        let spotify: Service
        typealias AppFeature = Service.AppFeature
    }

    static func run(_ suite: TestSuite) {
        var finished = false
        Task { @MainActor in
            await mutations(suite)
            await accessFailures(suite)
            await signIn(suite)
            let sameTitle = Service()
            sameTitle.refresh(.init(playback(artist: "Another artist")))
            suite.expect(sameTitle.saved == nil && sameTitle.item == nil,
                         "a different recording with the same title invalidates the previous save target")
            sameTitle.lookup?.cancel()
            let browser = Service()
            browser.item = .init(uri: "spotify:track:4uLU6hMCjMI75M1A2tKUQC", name: "Song")
            browser.saved = nil
            browser.actionFailed = true
            let view = MusicView(service: .init(playback: playback()), spotify: browser)
            suite.expect(view.showsHeart, "a matched browser song retains its warning and retry control")
            finished = true
        }
        let deadline = Date().addingTimeInterval(10)
        while !finished && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.001)) }
        suite.expect(finished, "Spotify request tests finish without a live network")
    }

    @MainActor static func settle(_ condition: @escaping () -> Bool) async {
        for _ in 0..<1000 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @MainActor private static func mutations(_ suite: TestSuite) async {
        let service = Service()
        service.toggleSaved()
        await settle { !service.session.pending.isEmpty }
        suite.expect(service.busy && service.saved == false, "a pending like keeps the last confirmed state")
        suite.expect(service.session.requests.first?.httpMethod == "PUT", "liking sends a save request")
        service.toggleSaved()
        suite.expect(service.session.requests.count == 1, "repeated clicks cannot queue a second mutation")
        service.session.finish(204)
        await settle { !service.busy }
        suite.expect(service.saved == true && !service.actionFailed, "a successful like changes the confirmed state")
        service.toggleSaved()
        await settle { !service.session.pending.isEmpty }
        suite.expect(service.saved == true, "a pending unlike keeps the confirmed like")
        suite.expect(service.session.requests.last?.httpMethod == "DELETE", "unliking sends a remove request")
        service.session.finish(500)
        await settle { !service.busy }
        suite.expect(service.saved == true && service.actionFailed && service.connection == .connected,
                     "a server failure keeps the confirmed like and shows a retryable error")
        try? await Task.sleep(for: .milliseconds(2100))
        suite.expect(service.actionFailed, "a failure remains visible until a retry or new song")
        service.toggleSaved()
        await settle { !service.session.pending.isEmpty }
        service.session.fail()
        await settle { !service.busy }
        suite.expect(service.saved == true && service.actionFailed && service.tokens != nil,
                     "offline failures retain the account and the confirmed like")
        service.toggleSaved()
        await settle { !service.session.pending.isEmpty }
        service.session.finish(204)
        await settle { !service.busy }
        suite.expect(service.saved == false && !service.actionFailed, "a successful retry clears the error")

        let revisionChange = Service()
        revisionChange.toggleSaved()
        await settle { !revisionChange.session.pending.isEmpty }
        revisionChange.refresh(.init(playback(revision: UUID())))
        suite.expect(revisionChange.item == nil && revisionChange.saved == nil && !revisionChange.busy,
                     "a new playback revision retires a pending save even when title and artist match")
        revisionChange.lookup?.cancel()
        revisionChange.session.finish(204)
        for _ in 0..<10 { await Task.yield() }
        suite.expect(revisionChange.saved == nil, "a prior recording's completion cannot restore its heart")

        let stale = Service()
        stale.toggleSaved()
        await settle { !stale.session.pending.isEmpty }
        stale.disconnect()
        stale.session.finish(204)
        await Task.yield()
        suite.expect(stale.saved == nil && !stale.busy && stale.connection == .disconnected,
                     "a reply arriving after disconnect cannot restore state or a spinner")

        let changed = Service()
        changed.toggleSaved()
        await settle { !changed.session.pending.isEmpty }
        changed.refresh(.init(playback(title: "Other song")))
        await settle { changed.session.pending.count == 2 }
        changed.session.finish(204) // Old save completes after the new song starts loading.
        changed.session.finish(200, #"{"item":{"uri":"spotify:track:0123456789abcdefghijkl","name":"Other song","artists":[{"name":"Artist"}],"album":{"name":"Album"}}}"#)
        await settle { !changed.session.pending.isEmpty }
        changed.session.finish(200, "[false]")
        await settle { changed.item?.name == "Other song" }
        suite.expect(changed.saved == false && !changed.busy && !changed.actionFailed,
                     "an old save reply cannot change the next song's saved state")

        // Like A, skip to B before Spotify answers, then return to A.
        let returned = Service()
        returned.toggleSaved()
        await settle { !returned.session.pending.isEmpty }
        returned.refresh(.init(playback(title: "Other song")))
        returned.refresh(.init(playback()))
        // B's lookup is cancelled before it asks; only A's lookup reaches Spotify.
        await settle { returned.session.waiting.contains { $0.httpMethod == "GET" } }
        suite.expect(returned.mutation == nil && !returned.busy && returned.retiredWrites.count == 1,
                     "a like already sent is let finish when its song is left")
        returned.session.finish(method: "GET", 200, #"{"item":{"uri":"spotify:track:4uLU6hMCjMI75M1A2tKUQC","name":"Song","artists":[{"name":"Artist"}],"album":{"name":"Album"}}}"#)
        for _ in 0..<20 { await Task.yield() }
        suite.expect(returned.session.waiting.allSatisfy { $0.url?.path.hasSuffix("contains") != true },
                     "returning to the song waits for its like before reading the saved state")
        returned.session.finish(method: "PUT", 204)
        await settle { returned.session.waiting.contains { $0.url?.path.hasSuffix("contains") == true } }
        returned.session.finish(method: "GET", 200, "[true]")
        await settle { returned.saved != nil }
        suite.expect(returned.saved == true && returned.retiredWrites.isEmpty,
                     "the saved state read after the like settles shows the like")

        // Like A, skip to B and let B load; A's like then fails.
        let leftBehind = Service()
        leftBehind.toggleSaved()
        await settle { !leftBehind.session.pending.isEmpty }
        let write = leftBehind.mutation
        leftBehind.refresh(.init(playback(title: "Other song")))
        await settle { leftBehind.session.waiting.contains { $0.httpMethod == "GET" } }
        leftBehind.session.finish(method: "GET", 200, #"{"item":{"uri":"spotify:track:0123456789abcdefghijkl","name":"Other song","artists":[{"name":"Artist"}],"album":{"name":"Album"}}}"#)
        await settle { leftBehind.session.waiting.contains { $0.url?.path.hasSuffix("contains") == true } }
        leftBehind.session.finish(method: "GET", 200, "[false]")
        await settle { leftBehind.item?.name == "Other song" }
        leftBehind.session.finish(method: "PUT", 429)
        await write?.value
        suite.expect(leftBehind.saved == false && !leftBehind.actionFailed,
                     "a like that fails after its song was left shows no warning on the next song")

        let locked = Service()
        Service.TokenStore.deletes = false
        locked.disconnect()
        Service.TokenStore.deletes = true
        suite.expect(locked.disconnectFailed && locked.tokens != nil && locked.connection == .connected,
                     "a saved account that could not be removed is kept and reported, not shown as disconnected")
        locked.disconnect()
        suite.expect(!locked.disconnectFailed && locked.tokens == nil && locked.connection == .disconnected,
                     "disconnecting again removes the account")
    }

    /// A signing-in service with no account yet, as after Connect is pressed.
    @MainActor private static func signingIn() -> Service {
        let service = Service()
        service.tokens = nil
        service.connection = .connecting
        service.listener = .init()
        return service
    }

    @MainActor private static func signIn(_ suite: TestSuite) async {
        L10n.shared.language = .enUS
        let text = FeatureStrings.notchSpotify(.enUS)
        let clientID = "0123456789abcdef0123456789abcdef"

        let stray = signingIn()
        let strayPage = await stray.finishSignIn(.invalid, from: stray.listener, clientID: clientID, verifier: "v")
        suite.expect(strayPage == nil && stray.connection == .connecting && stray.listener != nil,
                     "a stray request gets no page and the sign-in keeps waiting")

        let declined = signingIn()
        let declinedPage = await declined.finishSignIn(.denied, from: declined.listener, clientID: clientID, verifier: "v")
        suite.expect(declinedPage == text.signInCancelled && declinedPage != text.signedIn,
                     "declining access on Spotify shows a cancellation page, not a signed-in one")
        suite.expect(declined.connection == .disconnected && declined.signInCancelled && declined.session.requests.isEmpty,
                     "a declined sign-in adds no account and requests no tokens")

        let refused = signingIn()
        var refusedPage: String??
        let refusedOrigin = refused.listener
        Task { @MainActor in refusedPage = await refused.finishSignIn(.code("c"), from: refusedOrigin, clientID: clientID, verifier: "v") }
        await settle { !refused.session.pending.isEmpty }
        suite.expect(refusedPage == nil, "the browser gets no page while the code exchange is pending")
        let duplicate = await refused.finishSignIn(.code("c"), from: refusedOrigin, clientID: clientID, verifier: "v")
        suite.expect(duplicate == text.signInFailed && refused.session.requests.count == 1,
                     "a second callback cannot spend the code again")
        refused.session.finish(400, #"{"error":"invalid_grant"}"#)
        await settle { refusedPage != nil }
        suite.expect(refusedPage == .some(text.signInFailed) && refused.connection == .failed && refused.tokens == nil,
                     "a refused code exchange shows a failure page and adds no account")

        let restarted = signingIn()
        let earlier = restarted.listener
        restarted.listener = .init() // Cancelled and started again.
        let stalePage = await restarted.finishSignIn(.code("old"), from: earlier, clientID: clientID, verifier: "v")
        let staleDenial = await restarted.finishSignIn(.denied, from: earlier, clientID: clientID, verifier: "v")
        suite.expect(stalePage == text.signInFailed && staleDenial == text.signInFailed
                     && restarted.listener != nil && restarted.connection == .connecting
                     && restarted.session.requests.isEmpty && !restarted.signInCancelled,
                     "a callback queued by an earlier attempt cannot stop the new sign-in or exchange its old code")

        let failedOnSpotify = signingIn()
        let failedPage = await failedOnSpotify.finishSignIn(.failed, from: failedOnSpotify.listener, clientID: clientID, verifier: "v")
        suite.expect(failedPage == text.signInFailed && failedOnSpotify.connection == .failed && !failedOnSpotify.signInCancelled,
                     "a Spotify error other than declining reports a failure, not a cancellation")

        let unsaved = signingIn()
        Service.TokenStore.saves = false
        var unsavedPage: String??
        let unsavedOrigin = unsaved.listener
        Task { @MainActor in unsavedPage = await unsaved.finishSignIn(.code("c"), from: unsavedOrigin, clientID: clientID, verifier: "v") }
        await settle { !unsaved.session.pending.isEmpty }
        unsaved.session.finish(200, #"{"access_token":"a","refresh_token":"r","expires_in":3600}"#)
        await settle { unsavedPage != nil }
        Service.TokenStore.saves = true
        suite.expect(unsavedPage == .some(text.signInFailed) && unsaved.connection == .failed && unsaved.tokens == nil,
                     "an account that could not be saved is not reported as signed in")

        let switchedOff = signingIn()
        var switchedOffPage: String??
        let switchedOffOrigin = switchedOff.listener
        Task { @MainActor in switchedOffPage = await switchedOff.finishSignIn(.code("c"), from: switchedOffOrigin, clientID: clientID, verifier: "v") }
        await settle { !switchedOff.session.pending.isEmpty }
        let pendingExchange = switchedOff.exchangeRequest
        switchedOff.invalidateRequests() // As turning the feature off or disconnecting does.
        suite.expect(pendingExchange?.isCancelled == true, "turning the feature off cancels a pending code exchange")
        // URLSession ends a cancelled request with an error; the test transport is told to.
        switchedOff.session.fail(CancellationError())
        await settle { switchedOffPage != nil }
        suite.expect(switchedOffPage == .some(text.signInFailed) && switchedOff.tokens == nil,
                     "a cancelled code exchange adds no account and reports that sign-in did not finish")

        let otherClient = Service()
        otherClient.tokens?.clientID = "fedcba9876543210fedcba9876543210"
        otherClient.toggleSaved()
        for _ in 0..<10 { await Task.yield() }
        suite.expect(otherClient.session.requests.isEmpty && otherClient.tokens == nil && otherClient.connection == .disconnected,
                     "an account signed in with another client ID is not used and asks for a new sign-in")

        let offline = signingIn()
        var offlinePage: String??
        let offlineOrigin = offline.listener
        Task { @MainActor in offlinePage = await offline.finishSignIn(.code("c"), from: offlineOrigin, clientID: clientID, verifier: "v") }
        await settle { !offline.session.pending.isEmpty }
        offline.session.fail()
        await settle { offlinePage != nil }
        suite.expect(offlinePage == .some(text.signInFailed) && offline.connection == .failed,
                     "an exchange that cannot reach Spotify shows a failure page")

        let accepted = signingIn()
        var acceptedPage: String??
        let acceptedOrigin = accepted.listener
        Task { @MainActor in acceptedPage = await accepted.finishSignIn(.code("c"), from: acceptedOrigin, clientID: clientID, verifier: "v") }
        await settle { !accepted.session.pending.isEmpty }
        suite.expect(accepted.session.requests.first?.url == NotchSpotifySupport.tokenURL,
                     "the code is exchanged at Spotify's token endpoint")
        accepted.session.finish(200, #"{"access_token":"a","refresh_token":"r","expires_in":3600}"#)
        await settle { acceptedPage != nil }
        suite.expect(acceptedPage == .some(text.signedIn) && accepted.connection == .connected
                     && accepted.tokens?.clientID == clientID,
                     "the signed-in page follows a successful code exchange")
        accepted.lookup?.cancel()
        await settle { !accepted.session.pending.isEmpty }
        while !accepted.session.pending.isEmpty { accepted.session.fail() } // The follow-up song lookup.
    }

    @MainActor private static func accessFailures(_ suite: TestSuite) async {
        let denied = Service()
        denied.toggleSaved()
        await settle { !denied.session.pending.isEmpty }
        denied.session.finish(403)
        await settle { !denied.busy }
        suite.expect(denied.needsReconnect && denied.connection == .failed && denied.saved == nil,
                     "forbidden access clears stale saved state and asks to reconnect")

        let browserPlayback = playback()
        suite.expect(denied.offersHeart(for: browserPlayback) && !denied.hasSavedAnswer(for: browserPlayback),
                     "rejected access retains the matched browser's reconnect action without stale saved state")
        suite.expect(!denied.offersHeart(for: playback(artist: "Other artist")),
                     "a different browser recording cannot inherit another song's reconnect action")

        let expired = Service()
        expired.toggleSaved()
        await settle { !expired.session.pending.isEmpty }
        expired.session.finish(401)
        await settle { !expired.session.pending.isEmpty || !expired.busy }
        if !expired.session.pending.isEmpty {
            suite.expect(expired.session.requests.last?.url == NotchSpotifySupport.tokenURL,
                         "an unauthorized request first refreshes the token")
            expired.session.finish(200, #"{"access_token":"renewed","expires_in":3600}"#)
            await settle { !expired.session.pending.isEmpty }
            if !expired.session.pending.isEmpty { expired.session.finish(204) }
        }
        await settle { !expired.busy }
        suite.expect(expired.saved == true && !expired.needsReconnect && expired.session.requests.count == 3,
                     "one token refresh and one retry recover an expired access token")

        let revoked = Service()
        revoked.toggleSaved()
        await settle { !revoked.session.pending.isEmpty }
        revoked.session.finish(401)
        await settle { !revoked.session.pending.isEmpty || !revoked.busy }
        if !revoked.session.pending.isEmpty { revoked.session.finish(400) }
        await settle { !revoked.busy }
        suite.expect(revoked.needsReconnect && revoked.connection == .failed && revoked.saved == nil,
                     "a revoked refresh token ends the connected state")

        let rejected = Service()
        rejected.toggleSaved()
        await settle { !rejected.session.pending.isEmpty }
        rejected.session.finish(401)
        await settle { !rejected.session.pending.isEmpty }
        rejected.session.finish(200, #"{"access_token":"renewed","expires_in":3600}"#)
        await settle { !rejected.session.pending.isEmpty }
        rejected.session.finish(401)
        await settle { !rejected.busy }
        suite.expect(rejected.needsReconnect && rejected.tokens == nil && rejected.session.requests.count == 3,
                     "a second unauthorized response stops retrying and requests reconnection")

        let limited = Service()
        limited.toggleSaved()
        await settle { !limited.session.pending.isEmpty }
        limited.session.finish(429)
        await settle { !limited.busy }
        suite.expect(limited.saved == false && limited.tokens != nil && !limited.needsReconnect && limited.actionFailed,
                     "rate limits preserve the account without pretending a like succeeded")

        let refreshOffline = Service()
        refreshOffline.tokens?.expiresAt = .distantPast
        refreshOffline.toggleSaved()
        await settle { !refreshOffline.session.pending.isEmpty }
        refreshOffline.session.fail()
        await settle { !refreshOffline.busy }
        suite.expect(refreshOffline.tokens != nil && refreshOffline.connection == .connected && refreshOffline.actionFailed,
                     "an offline token refresh is retryable and does not sign out")

        let retired = Service()
        retired.tokens?.expiresAt = .distantPast
        retired.toggleSaved()
        await settle { !retired.session.pending.isEmpty }
        retired.disconnect()
        retired.session.finish(200, #"{"access_token":"late","expires_in":3600}"#)
        for _ in 0..<10 { await Task.yield() }
        suite.expect(retired.tokens == nil && retired.connection == .disconnected && !retired.busy,
                     "a refresh finishing after disconnect cannot restore credentials")
    }
}
