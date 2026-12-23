// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine

final class NotchMusicService: ObservableObject {
    static let shared = NotchMusicService()
    @Published private(set) var playback: NotchPlayback?
    @Published private(set) var sources: [NotchPlaybackSource] = []
    @Published private(set) var sourceIsAutomatic = true
    /// The chosen source, which the automatic player can stand in for while
    /// it waits for its next track.
    @Published private(set) var selectedSourcePID: Int32?
    /// True from the first request until the adapter's first reply. Until then
    /// a missing playback is unknown, not "nothing playing".
    @Published private(set) var awaitingPlayback = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var artworkTint: NotchArtworkTint?
    @Published private(set) var commandFailed = false
    @Published private(set) var commandPending = false
    @Published private(set) var automationAvailability: NotchMusicAutomation.Availability?
    @Published private(set) var requestingAutomation = false
    @Published private(set) var upcoming: NotchQueueSnapshot? {
        didSet {
            guard upcoming != oldValue else { return }
            queueCovers.update(upcoming, decode: NSImage.init(data:))
            upcomingArtwork = queueCovers.images
        }
    }
    @Published private(set) var upcomingArtwork: [String: NSImage] = [:]
    private var queueCovers = NotchQueueCovers<NSImage>()
    @Published private(set) var queueLoading = false
    @Published private(set) var queueActionPending = false
    @Published private(set) var queueActionFailed = false
    @Published private(set) var audioFocusBrowserJSBlocked: String?
    /// A player moved on to another song; see NotchTrackChange. Sent before
    /// the song is published, while every surface still shows the old one.
    let trackChanges = PassthroughSubject<Void, Never>()
    /// The song shown stops, and no other plays yet: a gap between songs
    /// outlasted its grace period, or another player's paused song took over
    /// from a pause. Sent before that reading is published.
    let trackEnds = PassthroughSubject<Void, Never>()
    /// Immediate visual acknowledgement of an accepted swipe, before metadata arrives.
    let gestureSkips = PassthroughSubject<Bool, Never>()
    private var trackChange = NotchTrackChange()
    private struct Reading {
        let playback: NotchPlayback?
        let artwork: NSImage?
        let tint: NotchArtworkTint?
        let sources: [NotchPlaybackSource]
        let automatic: Bool?
        let selectedPID: Int32?
    }
    /// An empty reading waiting out a gap between songs; see receive(_:).
    private var gapReading: Reading?
    private var gapWork: DispatchWorkItem?
    private var queueVisible = false
    private var queueRequest: UUID?
    private var queueReply: [String: Any]?
    private var process: Process?
    private var output: Pipe?
    private var input: Pipe?
    private var generation = UUID()
    private var wantsPlayback = false
    private var wantsAudioFocus = false
    private var wantsAdapter: Bool { wantsPlayback || wantsAudioFocus }
    private var includeOtherPlayers = false
    private var restartCount = 0
    private var restartWork: DispatchWorkItem?
    private var launchedAt: TimeInterval?
    /// The adapter keeps an explicit choice only while it runs, and it stops
    /// on lock, sleep or when the page closes. Tied to a process, so it is
    /// never saved across launches of the app.
    private var chosenSource: NotchPlaybackSource.Selection?
    private var restoringSource = false
    private static let focusFadeDuration: TimeInterval = 0.75
    private static let focusFadeSteps = 20
    private struct FocusFade {
        let token: UUID
        var work: DispatchWorkItem?
    }
    private var audioFocus = NotchAudioFocusTracker()
    private var focusResumeWork: DispatchWorkItem?
    private var focusFades: [NotchPlaybackSource.Selection: FocusFade] = [:]
    private var pendingFocusPauses: Set<NotchPlaybackSource.Selection> = []
    /// Ordered stack of muted players (most recently muted last) so only one
    /// source is ever unmuted when playback becomes idle.
    private var mutedByFocus: [NotchPlaybackSource.Selection] = []
    private var audioFocusBrowserJSBlockedBundleID: String?
    private var latestFocusSources: [NotchPlaybackSource] = []
    private var lastFocusedAt: [NotchPlaybackSource.Selection: TimeInterval] = [:]

    private func recordMutedByFocus(_ selection: NotchPlaybackSource.Selection) {
        mutedByFocus.removeAll { $0 == selection }
        mutedByFocus.append(selection)
    }
    private var artworkCache = NotchArtworkCache<(image: NSImage, tint: NotchArtworkTint?)>()
    private var artworkWork: DispatchWorkItem?
    private var automationTarget: NotchMusicAutomation.Target?
    private var automationDiscovery = DispatchWorkItem {}
    private var automationCancellation = DispatchWorkItem {}
    private var automationConsentCancellation = DispatchWorkItem {}
    private var automationTimeout: DispatchWorkItem?
    private struct AutomationAction {
        let id = UUID()
        let command: Command
        let playback: NotchPlayback
        let availability: NotchMusicAutomation.Availability
    }
    private var automationAction: AutomationAction?
    private var awaitingAutomationValidation = false
    private let queue = DispatchQueue(label: "com.vorssaint.notch-music", qos: .utility)
    private lazy var commandWriter = NotchMusicCommandWriter { [queue = self.queue] action in queue.async(execute: action) }

    private init() {}

    private static var adapter: [String]? {
        guard let script = Bundle.main.url(forResource: "now-playing", withExtension: "pl"),
              let library = Bundle.main.privateFrameworksURL?.appendingPathComponent("libVorssaintNowPlaying.dylib"),
              FileManager.default.fileExists(atPath: library.path) else { return nil }
        return [script.path, library.path]
    }

    func start() {
        let includeOtherPlayers = UserDefaults.standard.bool(forKey: DefaultsKey.notchIncludeOtherPlayers)
        if wantsAdapter {
            guard self.includeOtherPlayers != includeOtherPlayers else {
                wantsPlayback = true
                return
            }
            disconnect(resettingFocus: false)
        }
        self.includeOtherPlayers = includeOtherPlayers
        wantsPlayback = true
        awaitingPlayback = true
        restartCount = 0
        launch()
    }

    private func launch() {
        guard wantsAdapter, process == nil else { return }
        guard let arguments = Self.adapter else { connectionEnded(); return }
        let process = Process()
        let output = Pipe()
        let input = Pipe()
        // A child can exit between checking isRunning and writing a command.
        // Keep that race an error, never a SIGPIPE that terminates the app.
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else { connectionEnded(); return }
        let requested = UUID()
        generation = requested
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = arguments + [includeOtherPlayers ? "watch_all" : "watch"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = input
        // The adapter's `artworkUnchanged` stands for the player's own last
        // cover, never one found from a tab or Apple, so a later song that
        // keeps the same small cover still gets a lookup of its own.
        var playerArtwork: Data?
        var cachedArtwork: Data?
        var cachedImage: NSImage?
        var cachedTint: NotchArtworkTint?
        let reader = NotchMusicPipeReader { [weak self] data in
            let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            if let reply, reply["validationRequest"] != nil {
                DispatchQueue.main.async {
                    guard let self, self.generation == requested else { return }
                    self.receiveValidation(reply)
                }
                return
            }
            if let reply,
               reply["queueRequest"] != nil || reply["queueAction"] != nil {
                DispatchQueue.main.async {
                    guard let self, self.generation == requested else { return }
                    self.receiveQueue(reply)
                }
                return
            }
            if let reply, let sent = reply["focusResult"] as? Bool,
               let pid = NotchPlaybackSource.decodePID(reply["focusPID"]),
               let action = reply["focusAction"] as? String {
                DispatchQueue.main.async {
                    guard let self, self.generation == requested else { return }
                    self.receiveFocusResult(pid: pid, action: action, sent: sent)
                }
                return
            }
            if let sent = reply?["sent"] as? Bool {
                DispatchQueue.main.async {
                    guard let self, self.generation == requested else { return }
                    self.commandFailed = !sent
                }
                return
            }
            var next = NotchPlayback.decode(data, previousArtwork: playerArtwork,
                                           commandContext: reply.flatMap(NotchPlaybackContext.init(reply:)),
                                           canSendCommandsDirectly: reply?["canSendCommandsDirectly"] as? Bool == true)
            playerArtwork = next?.track.artworkData
            // A cover already found for a Firefox-family browser replaces
            // the player's missing or small cover before it is decoded.
            if let playback = next, let cover = NotchBrowserArtwork.shared.artwork(for: playback) {
                next = playback.withArtwork(cover)
            }
            if cachedArtwork != next?.track.artworkData {
                cachedArtwork = next?.track.artworkData
                cachedImage = cachedArtwork.flatMap { ImageThumbnailer.thumbnail(data: $0, pointSize: 160, scale: 2) }
                cachedTint = cachedImage.flatMap(NotchMusicService.artworkTint(of:))
            }
            let image = cachedImage
            let tint = cachedTint
            let automatic = reply?["sourceIsAutomatic"] as? Bool
            let selectedPID = automatic == false ? NotchPlaybackSource.decodePID(reply?["selectedPID"]) : nil
            let sources = NotchPlaybackSource.decode(reply?["sources"], selectedPID: selectedPID)
            DispatchQueue.main.async {
                guard let self, self.generation == requested,
                      self.acceptsSourceReply(automatic: automatic, sources: sources) else { return }
                // A pipe reply may still be decoding when the player stops
                // or restarts. Only the accepted adapter may start or cancel
                // a lookup, including while a chosen source is restored.
                self.requestBrowserArtwork(for: next)
                self.receive(Reading(playback: next, artwork: image, tint: tint, sources: sources,
                                     automatic: automatic, selectedPID: selectedPID))
            }
        }
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            else { reader.append(data) }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.generation == requested else { return }
                self.connectionEnded()
            }
        }
        do {
            try process.run()
            commandWriter.start()
            self.process = process
            self.output = output
            self.input = input
            launchedAt = ProcessInfo.processInfo.systemUptime
            restoreSource()
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            connectionEnded()
        }
    }

    /// A new adapter starts in Automatic. It finishes its first discovery
    /// before reading any command, so it checks the choice against fresh sources.
    private func restoreSource() {
        guard let chosenSource else { restoringSource = false; return }
        restoringSource = send(.source(chosenSource))
    }

    /// A restarted adapter reads once in Automatic before the restored choice
    /// reaches it. That reading is not shown, so the automatic player does not
    /// flash. A choice the adapter reports gone is forgotten.
    private func acceptsSourceReply(automatic: Bool?, sources: [NotchPlaybackSource]) -> Bool {
        let restoring = restoringSource
        restoringSource = false
        guard automatic == true, let chosenSource else { return true }
        guard sources.contains(where: { $0.selection == chosenSource }) else {
            self.chosenSource = nil
            return true
        }
        return !restoring
    }

    /// A player moving on to its next song can clear its metadata for a
    /// moment, which reads as nothing playing or as another player's paused
    /// song standing in, or report the next song paused before it starts. The
    /// page would empty or change and shrink, and the compact strip leave,
    /// until the next song plays. The last song stays through such a gap and
    /// the next reading replaces it at once. Later readings of the gap never
    /// extend the grace period.
    private func receive(_ reading: Reading) {
        processAudioFocus(sources: reading.sources)
        // A player that still lists a song when another player's paused song
        // takes its place was paused. During a gap it had left, the song it
        // lists again can be its next one, still loading.
        let listing = gapWork == nil ? reading.sources : []
        if let current = playback, !awaitingPlayback,
           NotchTrackChange.isBetweenSongs(reading.playback, after: current, sources: listing) {
            gapReading = reading
            guard gapWork == nil else { return }
            let requested = generation
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.generation == requested, let reading = self.gapReading else { return }
                self.endPlaybackGap()
                self.apply(reading)
            }
            gapWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + NotchPlayback.gapGracePeriod, execute: work)
            return
        }
        endPlaybackGap()
        apply(reading)
    }

    private func endPlaybackGap() {
        gapWork?.cancel()
        gapWork = nil
        gapReading = nil
    }

    private func apply(_ reading: Reading) {
        let first = awaitingPlayback
        if trackChange.isNewSong(reading.playback, first: first) { trackChanges.send() }
        else if !first, let current = playback, NotchTrackChange.isBetweenSongs(reading.playback, after: current) {
            trackEnds.send()
        }
        updateArtwork(reading.artwork, tint: reading.tint, playback: reading.playback)
        playback = reading.playback
        sources = reading.sources
        NotchPreferredPlayer.remember(reading.playback, in: reading.sources)
        sourceIsAutomatic = reading.automatic ?? true
        selectedSourcePID = reading.selectedPID
        awaitingPlayback = false
        updateAutomation(for: reading.playback)
        NotchLyricsService.shared.playbackChanged(reading.playback)
        updateQueue()
    }

    private func connectionEnded() {
        // An adapter that ran for over a minute is not crash looping, so its
        // exit gets a fresh budget instead of leaving music off until a restart.
        if let launchedAt, ProcessInfo.processInfo.systemUptime - launchedAt > 60 { restartCount = 0 }
        launchedAt = nil
        disconnect()
        guard wantsAdapter, restartCount < 2 else { awaitingPlayback = false; return }
        restartCount += 1
        let requested = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.wantsAdapter, self.generation == requested else { return }
            self.restartWork = nil
            self.launch()
        }
        restartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(restartCount), execute: work)
    }

    /// The redraw checks the track playing now, since the adapter can change
    /// it before this queued update reaches the main thread.
    private func requestBrowserArtwork(for playback: NotchPlayback?) {
        NotchBrowserArtwork.shared.request(for: playback) { [weak self] in
            DispatchQueue.main.async { self?.applyBrowserArtwork() }
        }
    }

    /// The option in Settings changed. The adapter replies only when the
    /// player changes, so the track playing now is looked up, or its lookup
    /// stops, at once. A song held through a gap gives way to the reading
    /// that replaces it.
    func syncBrowserCovers() {
        requestBrowserArtwork(for: gapWork == nil ? playback : gapReading?.playback)
    }

    /// The adapter only replies when the player changes, so a cover that
    /// arrives between replies goes in here for the track still playing.
    /// `playback` itself stays put, since a changed track would reset a scrub
    /// in progress. The next reply carries the cover from the lookup anyway.
    private func applyBrowserArtwork() {
        guard let playback, let cover = NotchBrowserArtwork.shared.artwork(for: playback),
              let image = ImageThumbnailer.thumbnail(data: cover, pointSize: 160, scale: 2) else { return }
        updateArtwork(image, tint: Self.artworkTint(of: image), playback: playback.withArtwork(cover))
    }

    private func updateArtwork(_ image: NSImage?, tint: NotchArtworkTint?, playback: NotchPlayback?) {
        artworkWork?.cancel()
        artworkWork = nil
        artworkCache.update(image.map { (image: $0, tint: tint) }, for: playback)
        artwork = artworkCache.artwork?.image
        artworkTint = artworkCache.artwork?.tint
        guard let deadline = artworkCache.expiresAt else { return }
        let requested = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == requested, self.artworkCache.expiresAt == deadline else { return }
            self.artworkCache.expire(at: deadline)
            self.artwork = self.artworkCache.artwork?.image
            self.artworkTint = self.artworkCache.artwork?.tint
            self.artworkWork = nil
        }
        artworkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, deadline.timeIntervalSinceNow), execute: work)
    }

    /// One averaged pixel is all a halo needs, and it costs nothing next to
    /// decoding the cover itself. Runs on the reader's queue, once per cover.
    private static func artworkTint(of image: NSImage) -> NotchArtworkTint? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn = pixel.withUnsafeMutableBytes { buffer -> Bool in
            guard let base = buffer.baseAddress,
                  let context = CGContext(data: base, width: 1, height: 1, bitsPerComponent: 8,
                                          bytesPerRow: 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        return NotchArtworkTint.from(red: Double(pixel[0]) / 255,
                                     green: Double(pixel[1]) / 255,
                                     blue: Double(pixel[2]) / 255)
    }

    func stop() {
        wantsPlayback = false
        awaitingPlayback = false
        guard !wantsAudioFocus else { return }
        restartWork?.cancel()
        restartWork = nil
        restartCount = 0
        trackChange.reset()
        disconnect()
    }

    private func disconnect(resettingFocus: Bool = true) {
        endPlaybackGap()
        if resettingFocus {
            resetAudioFocus()
        } else {
            // In-flight timers capture the old `generation` and drop on wakeup.
            focusResumeWork?.cancel()
            focusResumeWork = nil
        }
        artworkWork?.cancel()
        artworkWork = nil
        artworkCache = .init()
        automationDiscovery.cancel()
        automationConsentCancellation.cancel()
        automationTarget = nil
        automationAvailability = nil
        cancelAutomationAction()
        commandWriter.stop()
        queueVisible = false
        NotchLyricsService.shared.hide()
        NotchBrowserArtwork.shared.cancel()
        queueRequest = nil
        queueReply = nil
        upcoming = nil
        queueCovers = .init()
        queueLoading = false
        queueActionPending = false
        queueActionFailed = false
        generation = UUID()
        output?.fileHandleForReading.readabilityHandler = nil
        try? input?.fileHandleForWriting.close()
        if let process, process.isRunning {
            process.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        process = nil
        input = nil
        output = nil
        playback = nil
        sources = []
        sourceIsAutomatic = true
        selectedSourcePID = nil
        artwork = nil
        artworkTint = nil
        commandFailed = false
    }

    typealias Command = NotchPlaybackCommand

    func selectSource(_ selection: NotchPlaybackSource.Selection?) {
        // Choosing what is already in effect changes nothing in the adapter,
        // so the page, its lyrics and the island's size stay as they are. A
        // choice stays in effect while the automatic player fills its gap.
        if selection == nil ? sourceIsAutomatic
            : !sourceIsAutomatic && selectedSourcePID == selection?.pid { return }
        guard selection == nil || sources.contains(where: { $0.selection == selection }),
              send(.source(selection)) else { return }
        chosenSource = selection
        cancelAutomationAction()
        setQueueVisible(false)
        // Remove the old controls while the adapter validates and reads the
        // new source. No gesture can borrow the previous player's context.
        endPlaybackGap()
        playback = nil
        artwork = nil
        artworkTint = nil
        awaitingPlayback = true
        updateAutomation(for: nil)
        NotchLyricsService.shared.playbackChanged(nil)
    }

    func setQueueVisible(_ visible: Bool) {
        queueVisible = visible && NotchQueueSupport.isEnabled() && playback != nil
        guard queueVisible else {
            commandWriter.setQueueRequest(nil)
            if queueRequest != nil { send(.queueStop) }
            queueRequest = nil
            queueReply = nil
            upcoming = nil
            queueLoading = false
            queueActionPending = false
            queueActionFailed = false
            return
        }
        guard queueRequest == nil else { return }
        refreshQueue()
    }

    func syncQueuePreference() {
        guard !NotchQueueSupport.isEnabled() else { return }
        setQueueVisible(false)
        queueCovers = .init()
    }

    func refreshQueue() {
        guard queueVisible, NotchQueueSupport.isEnabled(), playback != nil else { return }
        let request = UUID()
        queueRequest = request
        commandWriter.setQueueRequest(request)
        queueReply = nil
        upcoming = nil
        queueLoading = true
        queueActionFailed = false
        queueActionPending = false
        if !send(.queue(request)) { queueLoading = false; queueActionFailed = true }
    }

    var upcomingIsHeld: Bool {
        guard let upcoming else { return false }
        return upcoming.currentIdentifier != playback?.itemIdentifier || upcoming.pid != playback?.track.appPID
    }

    var upcomingRows: [NotchQueueItem] {
        upcoming?.items.filter { $0.id != playback?.itemIdentifier } ?? []
    }

    func playQueued(_ item: NotchQueueItem) {
        guard queueVisible, NotchQueueSupport.isEnabled(), let request = queueRequest, let upcoming,
              let playback, upcoming.currentIdentifier == playback.itemIdentifier,
              upcoming.pid == playback.track.appPID, upcoming.canPlay,
              upcoming.items.contains(where: { $0.id == item.id && $0.offset == item.offset }),
              !queueActionPending else { return }
        queueActionFailed = false
        queueActionPending = true
        let selected = NotchQueueSelection(requestID: request, pid: upcoming.pid,
            currentIdentifier: upcoming.currentIdentifier, itemIdentifier: item.id, offset: item.offset)
        if !send(.queuePlay(selected)) { queueActionPending = false; queueActionFailed = true }
    }

    private func receiveQueue(_ reply: [String: Any]) {
        guard let request = queueRequest, NotchQueueSupport.isEnabled() else { return }
        if reply["queueAction"] as? String == request.uuidString {
            queueActionPending = false
            queueActionFailed = reply["queueActionOK"] as? Bool != true
        } else if reply["queueRequest"] as? String == request.uuidString {
            queueLoading = false
            queueReply = reply
            updateQueue()
        }
    }

    private func updateQueue() {
        guard let request = queueRequest, let playback, let queueReply, NotchQueueSupport.isEnabled() else {
            upcoming = nil
            return
        }
        let next = NotchQueueSupport.decode(queueReply, requestID: request, playback: playback)
        if next == nil, upcoming != nil,
           NotchQueueSupport.awaitsSongQueue(queueReply, requestID: request, playback: playback) { return }
        upcoming = next
    }

    func seek(to position: Double, in track: RadialNowPlayingSnapshot, context: NotchPlaybackContext?) {
        guard let playback, playback.track == track,
              let context, context == playback.commandContext,
              let position = playback.seekPosition(position, allowed: canSeek) else { return }
        send(.seek(position), context: context)
    }

    @discardableResult
    func send(_ command: Command) -> Bool {
        send(command, context: playback?.commandContext)
    }

    func skipFromGesture(forward: Bool) {
        let command: Command = forward ? .next : .previous
        guard canPerform(command), send(command) else { return }
        gestureSkips.send(forward)
    }

    @discardableResult
    func send(_ command: Command, context: NotchPlaybackContext?) -> Bool {
        switch command {
        case .queue, .queuePlay: guard queueVisible, NotchQueueSupport.isEnabled() else { return false }
        default: break
        }
        switch command {
        case .source, .queueStop: break
        default: guard playback != nil else { return false }
        }
        guard process?.isRunning == true, let input else { return false }
        if command.requiresPlaybackContext {
            // A song held through a gap has no player left to reach, and a
            // command would come back as a failure.
            guard gapWork == nil, let context, context == playback?.commandContext else { return false }
            guard !commandPending, let playback else { return false }
            if !playback.canSendCommandsDirectly { return beginAutomation(command, playback: playback) }
        }
        let requested = generation
        let requestedQueue = command.queueRequest
        commandFailed = false
        return commandWriter.submit(command, context: context, write: { data in
            try input.fileHandleForWriting.write(contentsOf: data)
        }, failed: { [weak self] in
            DispatchQueue.main.async {
                guard let self, self.generation == requested,
                      requestedQueue == nil || self.queueRequest == requestedQueue else { return }
                self.commandFailed = true
                self.cancelAutomationAction()
                self.queueLoading = false
                self.queueActionPending = false
                self.queueActionFailed = self.queueRequest != nil
            }
        })
    }

    var canSeek: Bool {
        guard let playback, playback.hasPosition, playback.duration > 0 else { return false }
        return playback.canSendCommandsDirectly ? playback.canSeek
            : automationAvailability?.access == .granted && automationAvailability?.capabilities.position != nil
    }

    func canPerform(_ command: Command) -> Bool {
        guard let playback, playback.commandContext != nil, !commandPending else { return false }
        if case .seek = command { return canSeek }
        if playback.canSendCommandsDirectly { return !lacksTrackSkipping(command) }
        guard let available = automationAvailability, available.access == .granted else { return false }
        if command == .toggle { return available.capabilities.canToggle }
        return available.capabilities.event(for: command, isPlaying: playback.isPlaying) != nil
    }

    /// The player itself says it cannot skip this way, so the button is hidden.
    func lacksTrackSkipping(_ command: Command) -> Bool {
        guard let playback, playback.canSendCommandsDirectly else { return false }
        switch command {
        case .next: return playback.canSkipNext == false
        case .previous: return playback.canSkipPrevious == false
        default: return false
        }
    }

    func refreshAutomation() {
        automationTarget = nil
        updateAutomation(for: playback)
    }

    private func updateAutomation(for playback: NotchPlayback?) {
        if let action = automationAction, action.playback.commandContext != playback?.commandContext { cancelAutomationAction() }
        guard let playback, !playback.canSendCommandsDirectly, let target = NotchMusicAutomation.Target(playback) else {
            automationDiscovery.cancel()
            automationConsentCancellation.cancel()
            automationTarget = nil
            automationAvailability = nil
            cancelAutomationAction()
            return
        }
        guard target != automationTarget else { return }
        automationConsentCancellation.cancel()
        automationDiscovery.cancel()
        let cancellation = DispatchWorkItem {}
        automationDiscovery = cancellation
        automationTarget = target
        // Every page that shows the controls asks for a fresh look at the
        // same player. Its last answer stays on screen until the new one
        // lands, instead of the fallback row flashing on each open; sending
        // checks access again anyway. Another player starts from nothing.
        if automationAvailability?.target != target { automationAvailability = nil }
        let requested = generation
        queue.async { [weak self] in
            guard !cancellation.isCancelled else { return }
            let available = NotchMusicAutomation.inspect(target)
            DispatchQueue.main.async {
                guard let self, self.generation == requested, self.automationTarget == target,
                      !cancellation.isCancelled else { return }
                self.automationAvailability = available
            }
        }
    }

    /// Consent never queues the old gesture. The next press supplies a fresh
    /// recording context, which is re-read again before any Apple Event is sent.
    func requestAutomationAccess() {
        guard !requestingAutomation, let available = automationAvailability,
              available.access == .consent, available.target.isCurrent else { return }
        requestingAutomation = true
        let requested = generation
        let context = playback?.commandContext
        let cancellation = DispatchWorkItem {}
        automationConsentCancellation = cancellation
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if !cancellation.isCancelled, available.target.isCurrent {
                _ = AppleScriptRunner.consentToAutomate(bundleID: available.target.bundleIdentifier)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.requestingAutomation = false
                guard !cancellation.isCancelled, self.generation == requested, self.playback?.commandContext == context,
                      self.automationTarget == available.target else { return }
                self.refreshAutomation()
            }
        }
    }

    private func beginAutomation(_ command: Command, playback: NotchPlayback) -> Bool {
        guard canPerform(command), let context = playback.commandContext,
              let available = automationAvailability, available.target.isCurrent else { return false }
        let action = AutomationAction(command: command, playback: playback, availability: available)
        automationAction = action
        awaitingAutomationValidation = true
        automationCancellation = DispatchWorkItem {}
        commandPending = true
        commandFailed = false
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.automationAction?.id == action.id else { return }
            self.cancelAutomationAction()
            self.commandFailed = true
        }
        automationTimeout = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: timeout)
        guard send(.validate(action.id, context)) else {
            cancelAutomationAction(); commandFailed = true; return false
        }
        return true
    }

    private func receiveValidation(_ reply: [String: Any]) {
        guard awaitingAutomationValidation, let action = automationAction,
              reply["validationRequest"] as? String == action.id.uuidString else { return }
        awaitingAutomationValidation = false
        guard reply["validationOK"] as? Bool == true, playback?.commandContext == action.playback.commandContext else {
            cancelAutomationAction(); commandFailed = true; return
        }
        automationTimeout?.cancel(); automationTimeout = nil
        let cancellation = automationCancellation
        let validatedAt = ProcessInfo.processInfo.systemUptime
        queue.async { [weak self] in
            let succeeded = NotchMusicAutomation.send(action.command, playback: action.playback,
                availability: action.availability, cancellation: cancellation, validatedAt: validatedAt)
            DispatchQueue.main.async {
                guard let self, !cancellation.isCancelled, self.automationAction?.id == action.id else { return }
                self.cancelAutomationAction()
                self.commandFailed = !succeeded
                if !succeeded { self.refreshAutomation() }
            }
        }
    }

    private func cancelAutomationAction() {
        automationCancellation.cancel()
        automationTimeout?.cancel(); automationTimeout = nil
        automationAction = nil
        awaitingAutomationValidation = false
        commandPending = false
    }

    func syncAudioFocus() {
        let enabled = UserDefaults.standard.bool(forKey: DefaultsKey.audioFocusEnabled)
        let resumeWhenStopped = UserDefaults.standard.bool(forKey: DefaultsKey.audioFocusResume)
        if !enabled || (!resumeWhenStopped && mutedByFocus.isEmpty) {
            focusResumeWork?.cancel()
            focusResumeWork = nil
        }
        if !enabled {
            resetAudioFocus()
        } else if !focusCrossfadeEnabled {
            let pending = pendingFocusPauses
            pendingFocusPauses.removeAll()
            for fade in focusFades.values { fade.work?.cancel() }
            focusFades.removeAll()
            mutedByFocus.removeAll()
            AppVolumeMixer.shared.clearAllFocusGains()
            for selection in pending {
                deliverFocusPause(selection)
            }
        }
        wantsAudioFocus = enabled
        if enabled {
            if process == nil {
                includeOtherPlayers = UserDefaults.standard.bool(forKey: DefaultsKey.notchIncludeOtherPlayers)
                restartCount = 0
                launch()
            }
        } else if !wantsPlayback {
            restartWork?.cancel()
            restartWork = nil
            restartCount = 0
            trackChange.reset()
            disconnect()
        }
    }

    private func resetAudioFocus() {
        focusResumeWork?.cancel()
        focusResumeWork = nil
        for fade in focusFades.values { fade.work?.cancel() }
        focusFades.removeAll()
        pendingFocusPauses.removeAll()
        mutedByFocus.removeAll()
        latestFocusSources.removeAll()
        lastFocusedAt.removeAll()
        setBrowserJSBlocked(bundleID: nil, name: nil)
        AppVolumeMixer.shared.clearAllFocusGains()
        audioFocus.reset()
    }

    private func setBrowserJSBlocked(bundleID: String?, name: String?) {
        audioFocusBrowserJSBlockedBundleID = bundleID
        audioFocusBrowserJSBlocked = name
    }

    func clearAudioFocusBrowserJSBlocked(ifTerminated bundleID: String?) {
        guard let bundleID, bundleID == audioFocusBrowserJSBlockedBundleID else { return }
        setBrowserJSBlocked(bundleID: nil, name: nil)
    }

    private func clearBrowserJSBlockedIfMatching(_ selection: NotchPlaybackSource.Selection) {
        guard let blocked = audioFocusBrowserJSBlockedBundleID else { return }
        let resolved = NotchMusicAutomation.scriptableBrowserBundleID(for: selection) ?? selection.bundleIdentifier
        if resolved == blocked {
            setBrowserJSBlocked(bundleID: nil, name: nil)
        }
    }

    private var focusCrossfadeEnabled: Bool {
        UserDefaults.standard.object(forKey: DefaultsKey.audioFocusCrossfade) == nil
            ? true : UserDefaults.standard.bool(forKey: DefaultsKey.audioFocusCrossfade)
    }

    private func startFocusFade(for selection: NotchPlaybackSource.Selection,
                                from requestedStart: Float? = nil,
                                to endGain: Float,
                                completion: (() -> Void)? = nil) -> Bool {
        let startGain = requestedStart ?? AppVolumeMixer.shared.currentFocusGain(for: selection) ?? (endGain < 0.5 ? 1 : 0)
        cancelFocusFade(for: selection)
        guard focusCrossfadeEnabled,
              AppVolumeMixer.shared.setFocusGain(startGain, for: selection) else {
            return false
        }
        let token = UUID()
        var entry = FocusFade(token: token, work: nil)
        let steps = Self.focusFadeSteps
        let interval = Self.focusFadeDuration / Double(steps)
        func scheduleStep(_ step: Int) {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.focusFades[selection]?.token == token else { return }
                let progress = min(max(Double(step) / Double(steps), 0), 1)
                let eased = Float(0.5 * (1 - cos(.pi * progress)))
                let gain = startGain + (endGain - startGain) * eased
                _ = AppVolumeMixer.shared.setFocusGain(gain, for: selection)
                if step >= steps {
                    self.focusFades.removeValue(forKey: selection)
                    completion?()
                } else {
                    scheduleStep(step + 1)
                }
            }
            entry.work = work
            self.focusFades[selection] = entry
            DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: work)
        }
        focusFades[selection] = entry
        scheduleStep(1)
        return true
    }

    private func cancelFocusFade(for selection: NotchPlaybackSource.Selection) {
        focusFades.removeValue(forKey: selection)?.work?.cancel()
    }

    private func clearFocusGainIfPaused(_ selection: NotchPlaybackSource.Selection) {
        guard !mutedByFocus.contains(selection),
              !pendingFocusPauses.contains(selection),
              focusFades[selection] == nil,
              !latestFocusSources.contains(where: { $0.selection == selection && $0.isPlaying }) else { return }
        AppVolumeMixer.shared.clearFocusGain(for: selection)
    }

    private func hasOtherUnmutedPlaying(excluding selection: NotchPlaybackSource.Selection?) -> Bool {
        latestFocusSources.contains {
            $0.pid > 0 && $0.hasTrack && $0.isPlaying
                && $0.selection != selection
                && !mutedByFocus.contains($0.selection)
        }
    }

    private func deliverFocusPause(_ selection: NotchPlaybackSource.Selection) {
        pendingFocusPauses.remove(selection)
        guard wantsAdapter, UserDefaults.standard.bool(forKey: DefaultsKey.audioFocusEnabled) else { return }
        guard latestFocusSources.contains(where: { $0.selection == selection && $0.isPlaying }) else {
            mutedByFocus.removeAll { $0 == selection }
            AppVolumeMixer.shared.clearFocusGain(for: selection)
            return
        }
        // If the interrupting player blinked off during the fade-out, keep this
        // player muted and let the idle grace timer restore it only if playback
        // actually stays stopped (prevents buffer-blink ping-pong).
        guard hasOtherUnmutedPlaying(excluding: selection) else {
            if focusCrossfadeEnabled, AppVolumeMixer.shared.setFocusGain(0, for: selection) {
                recordMutedByFocus(selection)
                scheduleIdleResumeIfNeeded(scheduleResumeAfter: nil)
            }
            return
        }
        let requested = generation
        queue.async { [weak self] in
            let result = NotchMusicAutomation.sendFocus(pause: true, to: selection)
            DispatchQueue.main.async {
                guard let self, self.generation == requested, self.wantsAdapter else { return }
                switch result {
                case .succeeded:
                    self.clearBrowserJSBlockedIfMatching(selection)
                    self.mutedByFocus.removeAll { $0 == selection }
                    self.clearFocusGainIfPaused(selection)
                case .browserJSDisabled(let bundleID, let name):
                    self.setBrowserJSBlocked(bundleID: bundleID, name: name)
                    self.sendFocus(.focusPause(selection))
                case .failed:
                    self.sendFocus(.focusPause(selection))
                }
            }
        }
    }

    private func deliverFocusResume(_ selection: NotchPlaybackSource.Selection) {
        guard wantsAdapter, UserDefaults.standard.bool(forKey: DefaultsKey.audioFocusEnabled) else { return }
        let requested = generation
        queue.async { [weak self] in
            let result = NotchMusicAutomation.sendFocus(pause: false, to: selection)
            DispatchQueue.main.async {
                guard let self, self.generation == requested, self.wantsAdapter else { return }
                switch result {
                case .succeeded:
                    self.clearBrowserJSBlockedIfMatching(selection)
                case .browserJSDisabled(let bundleID, let name):
                    self.setBrowserJSBlocked(bundleID: bundleID, name: name)
                    self.sendFocus(.focusResume(selection))
                case .failed:
                    self.sendFocus(.focusResume(selection))
                }
            }
        }
    }

    private func receiveFocusResult(pid: Int32, action: String, sent: Bool) {
        // Failed resumes are not retried: MediaRemote rejects non-current
        // targets with contentItemID on macOS 27.3 (untested on macOS 14-26).
        guard action == "pause",
              let source = latestFocusSources.first(where: { $0.pid == pid }) else { return }
        let selection = source.selection
        if sent {
            mutedByFocus.removeAll { $0 == selection }
            clearFocusGainIfPaused(selection)
        } else if !pendingFocusPauses.contains(selection) {
            guard source.isPlaying else {
                mutedByFocus.removeAll { $0 == selection }
                AppVolumeMixer.shared.clearFocusGain(for: selection)
                return
            }
            // Could not pause this non-current player (for example a browser or
            // PWA without JS from Apple Events, or an app without scripting).
            // Hold it muted until idle.
            let didMute = focusCrossfadeEnabled && AppVolumeMixer.shared.setFocusGain(0, for: selection)
            if didMute {
                recordMutedByFocus(selection)
                scheduleIdleResumeIfNeeded(scheduleResumeAfter: nil)
            }
        }
    }

    private func processAudioFocus(sources: [NotchPlaybackSource]) {
        let enabled = UserDefaults.standard.bool(forKey: DefaultsKey.audioFocusEnabled)
        let resumeWhenStopped = UserDefaults.standard.bool(forKey: DefaultsKey.audioFocusResume)
        guard enabled else {
            resetAudioFocus()
            return
        }
        latestFocusSources = sources
        let activeSelections = Set(sources.filter { $0.pid > 0 && $0.hasTrack }.map(\.selection))
        for removed in mutedByFocus where !activeSelections.contains(removed) {
            AppVolumeMixer.shared.clearFocusGain(for: removed)
        }
        mutedByFocus.removeAll { !activeSelections.contains($0) }
        pendingFocusPauses.formIntersection(activeSelections)
        lastFocusedAt = lastFocusedAt.filter { activeSelections.contains($0.key) }

        // Once a player reports paused outside an active fade or resume, restore
        // its transient gain so a later manual resume always plays at full level.
        for source in sources where !source.isPlaying && !pendingFocusPauses.contains(source.selection) && focusFades[source.selection] == nil {
            mutedByFocus.removeAll { $0 == source.selection }
            AppVolumeMixer.shared.clearFocusGain(for: source.selection)
        }

        let update = audioFocus.update(
            sources: sources,
            enabled: enabled,
            resumeWhenStopped: resumeWhenStopped,
            ignoringMuted: Set(mutedByFocus),
            frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier
        )
        if let focused = update.focused {
            let needsUnmute = mutedByFocus.contains(focused)
                || pendingFocusPauses.contains(focused)
                || focusFades[focused] != nil
                || (AppVolumeMixer.shared.currentFocusGain(for: focused) ?? 1) < 0.999
            mutedByFocus.removeAll { $0 == focused }
            pendingFocusPauses.remove(focused)
            if !update.actions.isEmpty || needsUnmute {
                let now = ProcessInfo.processInfo.systemUptime
                let recentlyFocused = lastFocusedAt[focused].map { now - $0 < 2.0 } == true
                lastFocusedAt[focused] = now
                if !recentlyFocused && !update.actions.isEmpty {
                    _ = startFocusFade(for: focused, from: 0, to: 1)
                } else {
                    _ = startFocusFade(for: focused, to: 1)
                }
            }
        }
        for action in update.actions {
            guard case .pause(let selection) = action else { continue }
            // Never jump an already-muted player back to 1.0 when a 3rd app starts.
            if mutedByFocus.contains(selection) { continue }
            pendingFocusPauses.insert(selection)
            let fading = startFocusFade(for: selection, to: 0) { [weak self] in
                self?.deliverFocusPause(selection)
            }
            if !fading {
                deliverFocusPause(selection)
            }
        }

        scheduleIdleResumeIfNeeded(scheduleResumeAfter: update.scheduleResumeAfter)
    }

    private func scheduleIdleResumeIfNeeded(scheduleResumeAfter: TimeInterval?) {
        let anyUnmutedPlaying = hasOtherUnmutedPlaying(excluding: nil)
        let shouldScheduleIdle = !anyUnmutedPlaying && (scheduleResumeAfter != nil || !mutedByFocus.isEmpty)
        guard shouldScheduleIdle else {
            focusResumeWork?.cancel()
            focusResumeWork = nil
            return
        }
        let delay = scheduleResumeAfter ?? NotchAudioFocusTracker.resumeGracePeriod
        guard focusResumeWork == nil else { return }
        let requested = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == requested, self.wantsAdapter else { return }
            self.focusResumeWork = nil
            let stillEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.audioFocusEnabled)
            let stillResume = UserDefaults.standard.bool(forKey: DefaultsKey.audioFocusResume)
            guard stillEnabled else { self.resetAudioFocus(); return }
            guard !self.hasOtherUnmutedPlaying(excluding: nil) else { return }

            let mutedSet = Set(self.mutedByFocus)
            let resumed = self.audioFocus.resumeIfIdle(
                sources: self.latestFocusSources,
                enabled: stillEnabled,
                resumeWhenStopped: stillResume,
                ignoringMuted: mutedSet
            )
            // Restore at most ONE player so two previously muted/paused apps
            // never blast simultaneously when a third app stops.
            if case .resume(let selection)? = resumed {
                self.pendingFocusPauses.remove(selection)
                if self.mutedByFocus.contains(selection) {
                    self.mutedByFocus.removeAll { $0 == selection }
                    if !self.startFocusFade(for: selection, from: 0, to: 1) {
                        AppVolumeMixer.shared.clearFocusGain(for: selection)
                    }
                } else {
                    if self.focusCrossfadeEnabled {
                        _ = AppVolumeMixer.shared.setFocusGain(0, for: selection)
                    }
                    self.deliverFocusResume(selection)
                    _ = self.startFocusFade(for: selection, from: 0, to: 1)
                }
                return
            }

            if let lastMuted = self.mutedByFocus.popLast() {
                if !self.startFocusFade(for: lastMuted, from: 0, to: 1) {
                    AppVolumeMixer.shared.clearFocusGain(for: lastMuted)
                }
            }
        }
        focusResumeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func sendFocus(_ command: Command) {
        guard process?.isRunning == true, let input else { return }
        _ = commandWriter.submit(command, context: nil, write: { data in
            try input.fileHandleForWriting.write(contentsOf: data)
        }, failed: {})
    }

}

/// Pipe callbacks may split a UTF-8 character or join several replies. Parsing
/// stays serial and bounded before any metadata reaches the main thread.
private final class NotchMusicPipeReader {
    private let queue = DispatchQueue(label: "com.vorssaint.notch-music-reader", qos: .utility)
    private var buffer = Data()
    private let receive: (Data) -> Void
    init(receive: @escaping (Data) -> Void) { self.receive = receive }

    func append(_ data: Data) {
        // Backpressure keeps native metadata bursts from queuing unbounded
        // buffers. The pipe invokes this off-main and delivery never waits on UI.
        queue.sync {
            self.buffer.append(data)
            if self.buffer.count > RadialNowPlayingSupport.maximumAdapterReplyBytes {
                self.buffer.removeAll(keepingCapacity: false)
                return
            }
            while let end = self.buffer.firstIndex(of: 0x0A) {
                let line = Data(self.buffer[..<end])
                self.buffer.removeSubrange(...end)
                self.receive(line)
            }
        }
    }
}
