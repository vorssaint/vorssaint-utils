// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import UniformTypeIdentifiers

typealias ProductionLyricsParser = NotchLyricsSupport
typealias ProductionLyricsLocalFiles = NotchLyricsLocalFiles

/// Production lifecycle bodies are extracted by generate_sources.py. Only the
/// session, chooser, preference source and network entry point are test doubles.
enum NotchLyricsContract {
    enum State { case idle, consent, loading, unavailable, failed, ready }
    enum Preferences {
        static var enabled = true
        static var online = false
        static func isEnabled() -> Bool { enabled }
        static func onlineEnabled() -> Bool { enabled && online }
        static let maximumBytes = ProductionLyricsParser.maximumBytes
        static let maximumSearchBytes = ProductionLyricsParser.maximumSearchBytes
        typealias Candidate = ProductionLyricsParser.Candidate
        typealias ArtistIdentity = ProductionLyricsParser.ArtistIdentity
        static func artistCacheKey(for track: NotchMusicIdentity) -> String { ProductionLyricsParser.artistCacheKey(for: track) }
        static func artistIdentityURL(for track: NotchMusicIdentity) -> URL? { ProductionLyricsParser.artistIdentityURL(for: track) }
        static func artistIdentities(_ data: Data, for track: NotchMusicIdentity, allowTruncated: Bool = false) -> [ArtistIdentity] { ProductionLyricsParser.artistIdentities(data, for: track, allowTruncated: allowTruncated) }
        static func artistRecordingURL(for track: NotchMusicIdentity, candidates: [ArtistIdentity]) -> URL? { ProductionLyricsParser.artistRecordingURL(for: track, candidates: candidates) }
        static func recordingArtistIdentity(_ data: Data, for track: NotchMusicIdentity, candidates: [ArtistIdentity]) -> ArtistIdentity? { ProductionLyricsParser.recordingArtistIdentity(data, for: track, candidates: candidates) }
        static func artistAlbumURL(for track: NotchMusicIdentity) -> URL? { ProductionLyricsParser.artistAlbumURL(for: track) }
        static func artistIdentity(_ data: Data, for track: NotchMusicIdentity, candidates: [ArtistIdentity]) -> ArtistIdentity? { ProductionLyricsParser.artistIdentity(data, for: track, candidates: candidates) }
        static func aliasSearchURLs(for track: NotchMusicIdentity, identity: ArtistIdentity) -> [URL] { ProductionLyricsParser.aliasSearchURLs(for: track, identity: identity) }
        static func lookupURL(for track: NotchMusicIdentity) -> URL? { ProductionLyricsParser.lookupURL(for: track) }
        static func prefersDiscovery(for track: NotchMusicIdentity) -> Bool { ProductionLyricsParser.prefersDiscovery(for: track) }
        static func discoveryURLs(for track: NotchMusicIdentity) -> [URL] { ProductionLyricsParser.discoveryURLs(for: track) }
        static func searchURLs(for track: NotchMusicIdentity) -> [URL] { ProductionLyricsParser.searchURLs(for: track) }
        static func decode(_ data: Data, for track: NotchMusicIdentity) -> NotchLyrics? { ProductionLyricsParser.decode(data, for: track) }
        static func decodeCatalogMatch(_ data: Data, for track: NotchMusicIdentity) -> NotchLyrics? { ProductionLyricsParser.decodeCatalogMatch(data, for: track) }
        static func searchCandidates(_ data: Data, for track: NotchMusicIdentity, verifiedArtistAliases: [String] = []) -> [Candidate] { ProductionLyricsParser.searchCandidates(data, for: track, verifiedArtistAliases: verifiedArtistAliases) }
        static func containsCatalogRecording(_ data: Data, for track: NotchMusicIdentity) -> Bool { ProductionLyricsParser.containsCatalogRecording(data, for: track) }
        static func bestLyrics(in candidates: [Candidate]) -> NotchLyrics? { ProductionLyricsParser.bestLyrics(in: candidates) }

        static func parse(_ source: String, duration: Double) -> [NotchLyricLine] {
            ProductionLyricsParser.parse(source, duration: duration)
        }
    }
    typealias NotchLyricsSupport = Preferences
    /// The real remembered-file store, kept in a private defaults domain.
    enum NotchLyricsLocalFiles {
        static let suite = "com.vorssaint.tests.notch-lyrics-local-files"
        static let defaults: UserDefaults = {
            let defaults = UserDefaults(suiteName: suite)!
            defaults.removePersistentDomain(forName: suite)
            return defaults
        }()
        static func reset() { defaults.removePersistentDomain(forName: suite) }
        static func contains(_ track: NotchMusicIdentity) -> Bool { ProductionLyricsLocalFiles.contains(track, in: defaults) }
        static func lines(for track: NotchMusicIdentity) -> (lines: [NotchLyricLine], offset: Double)? {
            ProductionLyricsLocalFiles.lines(for: track, in: defaults)
        }
        static func location(of url: URL) -> ProductionLyricsLocalFiles.Location? { ProductionLyricsLocalFiles.location(of: url) }
        static func save(_ location: ProductionLyricsLocalFiles.Location, offset: Double, for track: NotchMusicIdentity,
                         now: Date = Date()) {
            ProductionLyricsLocalFiles.save(location, offset: offset, for: track, in: defaults, now: now)
        }
        static func setOffset(_ offset: Double, for track: NotchMusicIdentity) {
            ProductionLyricsLocalFiles.setOffset(offset, for: track, in: defaults)
        }
        static func read(_ url: URL, duration: Double) -> [NotchLyricLine] { ProductionLyricsLocalFiles.read(url, duration: duration) }
    }
    enum NotchLyricsDownload {
        struct Request {
            let url: URL
            let maximumBytes: Int
            let session: Session
            let completion: (NotchLyricsDownloadResult) -> Void
        }
        static var requests: [Request] = []
        static func load(_ url: URL, maximumBytes: Int = Preferences.maximumBytes,
                         completion: @escaping (NotchLyricsDownloadResult) -> Void) -> Session {
            let session = Session()
            requests.append(Request(url: url, maximumBytes: maximumBytes, session: session, completion: completion))
            return session
        }
    }
    final class Session {
        var cancelled = false
        func invalidateAndCancel() { cancelled = true }
    }
    final class Window {
        struct Level { let rawValue: Int }
        var level = Level(rawValue: 26)
        var isVisible = true
        var attached = false
        var focused = false
        var focusReturns = 0
    }
    typealias NSWindow = Window
    enum NSApplication { enum ModalResponse { case OK, cancel } }
    final class Panel {
        static weak var current: Panel?
        var level = Window.Level(rawValue: 0)
        var hidesOnDeactivate = true
        var cancelled = false
        var focused = false
        var allowedContentTypes: [UTType] = []
        var allowsMultipleSelection = true
        var canChooseDirectories = true
        var message = ""
        var url: URL?
        weak var parent: Window?
        private var completed: ((NSApplication.ModalResponse) -> Void)?
        func begin(completionHandler: @escaping (NSApplication.ModalResponse) -> Void) {
            Self.current = self
            completed = completionHandler
        }
        func makeKeyAndOrderFront(_ sender: Any?) { focused = true }
        func finish(_ response: NSApplication.ModalResponse) {
            Self.current = nil
            completed?(response)
            parent?.focused = false
        }
        func cancel(_ sender: Any?) { cancelled = true; finish(.cancel) }
    }
    typealias NSOpenPanel = Panel
    enum L10n {
        static let shared = Localization()
        final class Localization { let language: AppLanguage = .enUS }
    }
    enum DispatchQueue {
        static var main = Queue()
        static var worker = Queue()
        static func global(qos: DispatchQoS.QoSClass) -> Queue { worker }
        final class Queue {
            var jobs: [() -> Void] = []
            func async(execute action: @escaping () -> Void) { jobs.append(action) }
            func asyncAfter(deadline: DispatchTime, execute work: DispatchWorkItem) { jobs.append { work.perform() } }
            func drain() { while !jobs.isEmpty { jobs.removeFirst()() } }
        }
    }
    final class NotchService {
        static var shared = NotchService()
        var presentationWindow: Window? = Window()
        var acceptsSystemFeedback = true
        var acceptsUserInteraction = true
        var expanded = true
        var selected: NotchModule = .music
        var showingAppPanel = false
        var selectedMetric: Bool?
        var captureControls: Bool?
        var pinned = false
        func open(_ module: NotchModule, feedback: Bool) {
            selected = module
            presentationWindow?.focused = true
            presentationWindow?.focusReturns += 1
        }
    }
    static let NSApp = Application()
    final class Application {
        func activate(ignoringOtherApps: Bool) {
            let notch = NotchService.shared
            if Panel.current == nil, !notch.pinned { notch.expanded = false }
        }
    }
    static func resetPresentation() {
        NotchService.shared = NotchService()
        NotchLyricsLocalFiles.reset()
        DispatchQueue.main = DispatchQueue.Queue()
        DispatchQueue.worker = DispatchQueue.Queue()
    }
}

enum NotchQueueContract {
    enum Preferences { static func isEnabled() -> Bool { true } }
    typealias NotchQueueSupport = Preferences
}

enum NotchQueueHoldContract {}

/// Production control and recovery methods run with a deterministic scheduler
/// and a recording pipe, without a player process or a window.
enum NotchMusicCommandContract {
    enum NotchQueueSupport { static func isEnabled() -> Bool { true } }
    enum NotchLyricsService {
        static let shared = Reader()
        final class Reader {
            var onChange: ((NotchPlayback?) -> Void)?
            func playbackChanged(_ playback: NotchPlayback?) { onChange?(playback) }
        }
    }
    final class Scheduler {
        var jobs: [() -> Void] = []
        func async(execute action: @escaping () -> Void) { jobs.append(action) }
        func asyncAfter(deadline: DispatchTime, execute work: DispatchWorkItem) { jobs.append { work.perform() } }
        func drain() { while !jobs.isEmpty { jobs.removeFirst()() } }
    }
    enum DispatchQueue { static var main = Scheduler() }
    /// Records the song still published each time a new one is announced.
    final class TrackChanges {
        var shown: () -> NotchPlayback? = { nil }
        var announcedOver: [NotchPlayback?] = []
        func send() { announcedOver.append(shown()) }
    }
    final class Process { var isRunning = true }
    final class Pipe {
        let fileHandleForWriting = Handle()
        final class Handle {
            var written: [Data] = []
            func write(contentsOf data: Data) throws { written.append(data) }
        }
    }
}

enum NotchMusicHardeningTests {
    private final class Scheduler {
        var work: [() -> Void] = []
        func enqueue(_ action: @escaping () -> Void) { work.append(action) }
        func drain() { while !work.isEmpty { work.removeFirst()() } }
    }

    static func run(_ suite: TestSuite) {
        sourcePriority(suite)
        sourceSwitching(suite)
        sourceRestore(suite)
        sourcePreference(suite)
        artworkInheritance(suite)
        trackChanges(suite)
        playbackGap(suite)
        standInGap(suite)
        NotchPlaybackRoutingTests.run(suite)
        lyricExpansion(suite)
        lyricLifecycle(suite)
        spotifyCrossfade(suite)
        lyricLookup(suite)
        lyricPicker(suite)
        rememberedLyrics(suite)
        queueSelection(suite)
        queueHold(suite)
        framing(suite)
        pendingCommands(suite)
        controlLifecycle(suite)
        NotchMusicAutomationTests.run(suite)
    }

    private static func sourceSwitching(_ suite: TestSuite) {
        let service = NotchMusicCommandContract.Service()
        service.start()
        var current = playback("music")
        current.commandContext = NotchPlaybackContext(pid: 42, revision: UUID())
        current.canSendCommandsDirectly = true
        service.playback = current
        let browser = NotchPlaybackSource(pid: 202, bundleIdentifier: "test.browser", isMusicApp: false,
                                          isPlaying: true, hasTrack: true)
        service.sources = [browser]
        service.selectSource(.init(pid: 202, bundleIdentifier: "missing.app"))
        suite.expect(service.playback == current && service.queue.jobs.isEmpty,
                     "an obsolete source menu cannot clear playback or queue a selection")
        service.selectSource(browser.selection)
        suite.expect(service.playback == nil && service.awaitingPlayback && !service.queueVisible,
                     "source switching retires the old controls and queue until new playback arrives")
        suite.expect(!service.send(.toggle, context: current.commandContext),
                     "a control rendered before the source switch cannot send to the old player")
        service.queue.drain()
        let request = service.input?.fileHandleForWriting.written.last.flatMap {
            String(data: $0, encoding: .utf8).flatMap { NotchPlaybackRequest(message: $0.trimmingCharacters(in: .newlines)) }
        }
        suite.expect(request == NotchPlaybackRequest(command: .source(browser.selection)),
                     "the production writer preserves the exact source chosen by the user")
        service.awaitingPlayback = false
        let count = service.input?.fileHandleForWriting.written.count ?? 0
        service.selectSource(browser.selection)
        service.queue.drain()
        suite.expect(service.awaitingPlayback && service.input?.fileHandleForWriting.written.count == count + 1,
                     "a discovered source is selectable from the empty playback state")
        suite.expect(!service.send(.toggle) && !service.send(.next) && !service.send(.seek(10)),
                     "allowing source selection without playback never enables transport commands")
        let written = service.input?.fileHandleForWriting.written.count ?? 0
        service.playback = current
        service.selectSource(nil)
        service.queue.drain()
        suite.expect(service.playback == current && service.input?.fileHandleForWriting.written.count == written,
                     "choosing Automatic while it is already in effect leaves the page and the adapter alone")
        service.sourceIsAutomatic = false
        service.selectedSourcePID = 42
        service.sources = [browser, NotchPlaybackSource(pid: 42, bundleIdentifier: "test.music", isMusicApp: true,
                                                        isPlaying: true, hasTrack: true)]
        service.selectSource(.init(pid: 42, bundleIdentifier: "test.music"))
        service.queue.drain()
        suite.expect(service.playback == current && service.input?.fileHandleForWriting.written.count == written,
                     "choosing the source already shown leaves the page and the adapter alone")
        // The chosen browser waits for its next video while music fills the gap.
        service.selectedSourcePID = 202
        service.selectSource(browser.selection)
        service.queue.drain()
        suite.expect(service.playback == current && service.input?.fileHandleForWriting.written.count == written,
                     "choosing the source that waits for its next track leaves the stand-in shown")
        service.playback = nil
        service.selectSource(nil)
        service.queue.drain()
        let automatic = service.input?.fileHandleForWriting.written.last.flatMap {
            String(data: $0, encoding: .utf8).flatMap { NotchPlaybackRequest(message: $0.trimmingCharacters(in: .newlines)) }
        }
        suite.expect(automatic == NotchPlaybackRequest(command: .source(nil)),
                     "a selected source that is not responding can be released from the empty state")
        service.stop()
    }

    /// The adapter keeps a choice only while it runs, and it stops on lock,
    /// sleep or when the page closes. The service gives the choice back.
    private static func sourceRestore(_ suite: TestSuite) {
        typealias Contract = NotchMusicCommandContract
        Contract.DispatchQueue.main = Contract.Scheduler()
        defer { Contract.DispatchQueue.main = Contract.Scheduler() }
        let service = Contract.Service()
        let browser = NotchPlaybackSource(pid: 202, bundleIdentifier: "test.browser", isMusicApp: false,
                                          isPlaying: true, hasTrack: true)
        func lastRequest() -> NotchPlaybackRequest? {
            service.queue.drain()
            let line = service.input?.fileHandleForWriting.written.last.flatMap { String(data: $0, encoding: .utf8) }
            return line.flatMap { NotchPlaybackRequest(message: $0.trimmingCharacters(in: .newlines)) }
        }
        let restore = NotchPlaybackRequest(command: .source(browser.selection))
        service.start()
        service.sources = [browser]
        service.selectSource(browser.selection)
        service.stop()
        service.start()
        suite.expect(lastRequest() == restore && service.restoringSource,
                     "locking, sleeping or closing the page gives the next adapter the chosen source back")
        suite.expect(!service.acceptsSourceReply(automatic: true, sources: [browser]),
                     "the new adapter's reading from before the restored choice is not shown")
        suite.expect(service.acceptsSourceReply(automatic: true, sources: [browser]),
                     "only that one reading is held back")
        suite.expect(service.chosenSource == browser.selection, "a choice the adapter still lists is kept")
        service.connectionEnded()
        Contract.DispatchQueue.main.drain()
        suite.expect(lastRequest() == restore, "an adapter restarted after it ended gets the choice back as well")
        suite.expect(service.acceptsSourceReply(automatic: true, sources: []) && service.chosenSource == nil,
                     "a choice the adapter reports gone is forgotten")
        service.connectionEnded()
        Contract.DispatchQueue.main.drain()
        suite.expect(lastRequest() == nil && !service.restoringSource, "a forgotten choice is not restored")
        service.selectSource(browser.selection)
        service.sourceIsAutomatic = false
        service.selectSource(nil)
        suite.expect(service.chosenSource == nil, "choosing Automatic forgets the choice")
        service.stop()
    }

    private static func sourcePreference(_ suite: TestSuite) {
        typealias Contract = NotchMusicCommandContract
        let preferences = Contract.Service.UserDefaults.standard
        preferences.includeOtherPlayers = false
        defer { preferences.includeOtherPlayers = false }
        let service = Contract.Service()
        service.start()
        suite.expect(service.launches == 1 && !service.includeOtherPlayers,
                     "music-only automatic playback starts the adapter without other players")
        service.start()
        suite.expect(service.launches == 1, "an unchanged playback scope does not restart the adapter")
        service.chosenSource = .init(pid: 20, bundleIdentifier: "test.browser")
        preferences.includeOtherPlayers = true
        service.start()
        suite.expect(service.launches == 2 && service.includeOtherPlayers && service.restoringSource,
                     "including other players restarts discovery and preserves a manual choice")
        preferences.includeOtherPlayers = false
        service.start()
        suite.expect(service.launches == 3 && !service.includeOtherPlayers && service.restoringSource,
                     "turning the option off restores music-only discovery without losing the chosen source")
        service.stop()
    }

    /// The island announces a new song, never what a playing song keeps
    /// reporting or what a reader finds when it starts.
    private static func trackChanges(_ suite: TestSuite) {
        func reading(_ title: String?, artist: String? = "Artist", player: String = "com.example.player",
                     playing: Bool = true, elapsed: TimeInterval = 0) -> NotchPlayback {
            NotchPlayback(track: RadialNowPlayingSnapshot(title: title, artist: artist, album: nil, artworkData: nil,
                                                          appBundleIdentifier: player, appPID: 42),
                          isPlaying: playing, elapsed: elapsed, duration: 200, rate: 1, sampledAt: Date(), canSeek: true)
        }
        var tracker = NotchTrackChange()
        suite.expect(!tracker.isNewSong(reading("One"), first: true), "the reader's first song only sets where the player is")
        suite.expect(!tracker.isNewSong(reading("One", elapsed: 30), first: false)
                     && !tracker.isNewSong(reading("One", playing: false), first: false)
                     && !tracker.isNewSong(reading("One"), first: false),
                     "seeking, pausing and resuming the same song is not a new song")
        suite.expect(tracker.isNewSong(reading("Two"), first: false), "a player moving on to another song is a new song")
        suite.expect(!tracker.isNewSong(reading("Two", artist: nil), first: false)
                     && !tracker.isNewSong(reading("Two", artist: "Artist"), first: false),
                     "a reading that lacks the artist still names the same song")
        suite.expect(!tracker.isNewSong(reading("Three", playing: false), first: false)
                     && tracker.isNewSong(reading("Three"), first: false),
                     "the next song counts once it plays, even when first reported paused")
        suite.expect(!tracker.isNewSong(reading("Elsewhere", player: "com.example.other"), first: false)
                     && !tracker.isNewSong(reading("Three"), first: false),
                     "another player standing in between tracks is a new song for neither")
        suite.expect(!tracker.isNewSong(reading(nil), first: false) && !tracker.isNewSong(reading("  "), first: false)
                     && !tracker.isNewSong(nil, first: false),
                     "a reading without a title is never announced")
        suite.expect(!tracker.isNewSong(reading("Four"), first: true) && !tracker.isNewSong(reading("Four"), first: false),
                     "a reader that starts again or changes source reports its song without announcing it")
        tracker.reset()
        suite.expect(!tracker.isNewSong(reading("Five"), first: false),
                     "after the reader stops, a player's first song is not a change")
        let playing = reading("Song")
        suite.expect(NotchTrackChange.isBetweenSongs(nil, after: playing)
                     && NotchTrackChange.isBetweenSongs(reading("Other", player: "com.example.other", playing: false), after: playing)
                     && NotchTrackChange.isBetweenSongs(reading("Next", playing: false), after: playing),
                     "nothing playing, another player's paused song or the next song paused is a player between songs")
        suite.expect(!NotchTrackChange.isBetweenSongs(reading("Song", playing: false), after: playing)
                     && !NotchTrackChange.isBetweenSongs(reading("Song", artist: nil, playing: false), after: playing)
                     && !NotchTrackChange.isBetweenSongs(reading("Next"), after: playing)
                     && !NotchTrackChange.isBetweenSongs(reading("Other", player: "com.example.other"), after: playing)
                     && !NotchTrackChange.isBetweenSongs(reading("Other", player: "com.example.other", playing: false),
                                                         after: reading("Song", playing: false)),
                     "a pause, a song that plays, or a change after a paused song is shown at once")
        func listing(hasTrack: Bool) -> NotchPlaybackSource {
            NotchPlaybackSource(pid: 42, bundleIdentifier: "com.example.player", isMusicApp: false,
                                isPlaying: false, hasTrack: hasTrack)
        }
        suite.expect(!NotchTrackChange.isBetweenSongs(reading("Other", player: "com.example.other", playing: false),
                                                      after: playing, sources: [listing(hasTrack: true)]),
                     "a player paused while automatic playback moves to another player's paused song is a pause")
        suite.expect(NotchTrackChange.isBetweenSongs(reading("Other", player: "com.example.other", playing: false),
                                                     after: playing, sources: [listing(hasTrack: false)])
                     && NotchTrackChange.isBetweenSongs(reading("Next", playing: false), after: playing,
                                                        sources: [listing(hasTrack: true)]),
                     "a stand-in for a player that lists no song, or that player's own next song paused, is still a gap")
        suite.expect(NotchEvent.track.priority == 0 && NotchEvent.track.duration == 3,
                     "a new song gives way to any other notice and leaves after three seconds")
    }

    /// A player moving on to its next song can report nothing playing for a
    /// moment. The production reading path keeps the last song through it.
    private static func playbackGap(_ suite: TestSuite) {
        typealias Contract = NotchMusicCommandContract
        Contract.DispatchQueue.main = Contract.Scheduler()
        defer { Contract.DispatchQueue.main = Contract.Scheduler() }
        let service = Contract.Service()
        service.trackChanges.shown = { [unowned service] in service.playback }
        let player = NotchPlaybackSource(pid: 42, bundleIdentifier: "org.example.player", isMusicApp: true,
                                         isPlaying: true, hasTrack: true)
        let other = NotchPlaybackSource(pid: 202, bundleIdentifier: "test.browser", isMusicApp: false,
                                        isPlaying: false, hasTrack: true)
        func reading(_ playback: NotchPlayback?, sources: [NotchPlaybackSource] = [player, other]) -> Contract.Service.Reading {
            Contract.Service.Reading(playback: playback, artwork: nil, tint: nil, sources: sources,
                                     automatic: true, selectedPID: nil)
        }
        func controllable(_ item: String) -> NotchPlayback {
            var song = playback(item)
            song.commandContext = NotchPlaybackContext(pid: 42, revision: UUID())
            song.canSendCommandsDirectly = true
            return song
        }
        let current = controllable("current"), next = controllable("next")
        service.start()
        service.receive(reading(current))
        service.receive(reading(nil, sources: [other]))
        suite.expect(service.playback == current && service.sources == [player, other] && !service.awaitingPlayback,
                     "a player between songs keeps its last song and sources instead of the empty page")
        suite.expect(!service.send(.next) && !service.commandFailed,
                     "the held song's controls send nothing, so a press cannot read as a failure")
        service.receive(reading(nil, sources: [other]))
        suite.expect(Contract.DispatchQueue.main.jobs.count == 1, "another empty reading does not extend the grace period")
        service.receive(reading(next))
        suite.expect(service.playback == next && service.gapWork == nil && service.trackChanges.announcedOver == [current],
                     "the next song replaces the held one at once, announced while the old one is still shown")
        suite.expect(service.send(.next), "the next song's controls work at once")
        Contract.DispatchQueue.main.drain()
        suite.expect(service.playback == next, "the ended gap cannot clear the next song later")
        service.receive(reading(nil, sources: [other]))
        Contract.DispatchQueue.main.drain()
        suite.expect(service.playback == nil && service.sources == [other] && !service.awaitingPlayback,
                     "playback that stays gone empties the page after the grace period, with the latest sources")
        service.receive(reading(next))
        service.receive(reading(nil, sources: [other]))
        service.selectSource(other.selection)
        Contract.DispatchQueue.main.drain()
        suite.expect(service.playback == nil && service.awaitingPlayback,
                     "choosing another source during a gap still waits for that source's first reading")
        service.receive(reading(current))
        service.receive(reading(nil, sources: [other]))
        service.stop()
        Contract.DispatchQueue.main.drain()
        suite.expect(service.playback == nil && service.gapWork == nil,
                     "stopping during a gap ends it, and the held song cannot come back")
    }

    /// Between songs another player's paused song can stand in, or the next
    /// song can be reported paused before it starts. The production reading
    /// path keeps the song that played through both, as through an empty one.
    private static func standInGap(_ suite: TestSuite) {
        typealias Contract = NotchMusicCommandContract
        Contract.DispatchQueue.main = Contract.Scheduler()
        defer { Contract.DispatchQueue.main = Contract.Scheduler() }
        let service = Contract.Service()
        service.trackChanges.shown = { [unowned service] in service.playback }
        service.trackEnds.shown = { [unowned service] in service.playback }
        let player = NotchPlaybackSource(pid: 42, bundleIdentifier: "org.example.player", isMusicApp: true,
                                         isPlaying: true, hasTrack: true)
        let other = NotchPlaybackSource(pid: 202, bundleIdentifier: "test.music", isMusicApp: true,
                                        isPlaying: false, hasTrack: true)
        func reading(_ playback: NotchPlayback, sources: [NotchPlaybackSource] = [player, other]) -> Contract.Service.Reading {
            Contract.Service.Reading(playback: playback, artwork: nil, tint: nil, sources: sources,
                                     automatic: true, selectedPID: nil)
        }
        func paused(_ song: NotchPlayback) -> NotchPlayback {
            NotchPlayback(track: song.track, isPlaying: false, elapsed: 0, duration: song.duration, rate: 0,
                          sampledAt: song.sampledAt, canSeek: false, itemIdentifier: song.itemIdentifier)
        }
        let current = playback("current"), next = playback("next"), later = playback("later")
        let standIn = paused(NotchPlayback(track: RadialNowPlayingSnapshot(title: "Elsewhere", artist: "Other", album: nil,
                                                                           artworkData: nil, appBundleIdentifier: "test.music",
                                                                           appPID: 202),
                                           isPlaying: false, elapsed: 30, duration: 200, rate: 0,
                                           sampledAt: Date(timeIntervalSinceReferenceDate: 0), canSeek: false))
        service.start()
        service.receive(reading(current))
        service.receive(reading(standIn, sources: [other]))
        suite.expect(service.playback == current && service.sources == [player, other] && service.gapWork != nil,
                     "another player's paused song standing in between songs keeps the song that played")
        let listed = NotchPlaybackSource(pid: 42, bundleIdentifier: "org.example.player", isMusicApp: false,
                                         isPlaying: false, hasTrack: true)
        service.receive(reading(standIn, sources: [listed, other]))
        suite.expect(service.playback == current && service.gapWork != nil,
                     "a player that lists its next song again while it loads keeps the gap going")
        service.receive(reading(next))
        suite.expect(service.playback == next && service.gapWork == nil && service.trackChanges.announcedOver == [current],
                     "the next song replaces it at once, announced while the song before is still shown")
        service.receive(reading(paused(later)))
        suite.expect(service.playback == next && service.gapWork != nil,
                     "the next song reported paused before it starts keeps the song that played")
        suite.expect(service.trackEnds.announcedOver.isEmpty, "a gap that ends in a new song ends nothing")
        Contract.DispatchQueue.main.drain()
        suite.expect(service.playback == paused(later) && service.gapWork == nil,
                     "a song that stays paused is shown after the grace period")
        suite.expect(service.trackEnds.announcedOver == [next],
                     "the end of the song is announced while it is still shown")
        service.receive(reading(later))
        service.receive(reading(paused(later)))
        suite.expect(service.playback == paused(later) && service.gapWork == nil && service.trackEnds.announcedOver == [next],
                     "pausing the song that plays is shown at once, and ends nothing")
        service.receive(reading(later))
        service.receive(reading(standIn, sources: [listed, other]))
        suite.expect(service.playback == standIn && service.gapWork == nil && service.sources == [listed, other],
                     "a pause that hands automatic playback to another player's paused song is shown at once")
        suite.expect(service.trackEnds.announcedOver == [next, later],
                     "the strip leaves such a pause as its own song")
    }

    /// The adapter flags bytes equal to its previous reading as unchanged,
    /// even when that reading belonged to the previous song.
    private static func artworkInheritance(_ suite: TestSuite) {
        let start = Date(timeIntervalSince1970: 100)
        func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }
        func reading(_ title: String, _ artwork: String = "") -> NotchPlayback? {
            NotchPlayback.decode(Data("{\"pid\":42,\"kMRMediaRemoteNowPlayingInfoTitle\":\"\(title)\"\(artwork)}".utf8),
                                 previousArtwork: Data([1, 2, 3]))
        }
        let first = reading("First", ",\"artworkBase64\":\"AQID\"")
        let repeated = reading("Second", ",\"artworkUnchanged\":true")
        let missing = reading("Second")
        let own = reading("Second", ",\"artworkBase64\":\"BAUG\"")
        suite.expect(repeated?.track.artworkData == first?.track.artworkData && missing?.track.artworkData == nil,
                     "an unchanged-artwork reply for a new song decodes to the previous song's cover")
        var cache = NotchArtworkCache<String>()
        cache.update("first", for: first, now: start)
        cache.update("first", for: repeated, now: at(0.2))
        cache.update("first", for: repeated, now: at(0.4))
        suite.expect(cache.artwork == "first" && cache.expiresAt == nil,
                     "a cover repeated on a new song stays visible without flickering")
        cache.update(nil, for: missing, now: at(0.8))
        cache.expire(at: at(1.6))
        suite.expect(cache.artwork == "first", "the repeated cover keeps the usual grace period")
        cache.expire(at: at(1.8))
        suite.expect(cache.artwork == nil, "a new song without artwork cannot keep the previous song's cover")

        cache = NotchArtworkCache<String>()
        cache.update("first", for: first, now: start)
        cache.update("first", for: repeated, now: at(0.2))
        cache.update(nil, for: missing, now: at(10))
        suite.expect(cache.artwork == "first" && cache.expiresAt == nil,
                     "songs sharing one cover keep it through later metadata-only replies")
        cache = NotchArtworkCache<String>()
        cache.update("first", for: first, now: start)
        cache.update("first", for: repeated, now: at(0.2))
        cache.update("second", for: own, now: at(0.4))
        cache.update(nil, for: missing, now: at(0.8))
        suite.expect(cache.artwork == "second" && cache.expiresAt == nil,
                     "the new song's own cover survives its metadata-only replies")
    }

    private static func sourcePriority(_ suite: TestSuite) {
        func source(_ pid: Int32, music: Bool, playing: Bool = true, track: Bool = true) -> NotchPlaybackSource {
            NotchPlaybackSource(pid: pid, bundleIdentifier: "test.player.\(pid)", isMusicApp: music,
                                isPlaying: playing, hasTrack: track)
        }
        let music = source(10, music: true)
        let paused = source(10, music: true, playing: false)
        let browser = source(20, music: false)
        let other = source(30, music: true)
        suite.expect(NotchPlaybackSource.isMusicApplication(bundleIdentifier: "com.apple.Music", parentBundleIdentifier: nil,
                                                             category: nil)
                     && NotchPlaybackSource.isMusicApplication(bundleIdentifier: "com.spotify.client.helper",
                                                               parentBundleIdentifier: "com.spotify.client", category: nil)
                     && NotchPlaybackSource.isMusicApplication(bundleIdentifier: "com.example.player",
                                                               parentBundleIdentifier: nil, category: "public.app-category.music")
                     && !NotchPlaybackSource.isMusicApplication(bundleIdentifier: "com.example.browser",
                                                                parentBundleIdentifier: nil, category: "public.app-category.video"),
                     "music apps and Spotify helpers stay eligible while video apps are excluded")
        func choose(_ sources: [NotchPlaybackSource], previous: Int32? = nil, system: Int32? = 20,
                    includeOtherPlayers: Bool = false) -> NotchPlaybackSource? {
            NotchPlaybackSource.preferred(in: sources, previousPID: previous, systemPID: system,
                                          includeOtherPlayers: includeOtherPlayers)
        }
        suite.expect(choose([browser, music]) == music, "a browser video cannot take controls from playing music")
        suite.expect(choose([music, browser]) == music, "source discovery order does not change music priority")
        suite.expect(choose([browser, paused], previous: 10) == paused && choose([browser]) == nil,
                     "music-only automatic playback ignores videos, even when they own the system session")
        suite.expect(choose([browser, paused], previous: 10, includeOtherPlayers: true) == browser
                     && choose([browser], includeOtherPlayers: true) == browser,
                     "with other players included, automatic playback follows other apps")
        suite.expect(choose([paused, browser], previous: 10, system: 10, includeOtherPlayers: true) == browser,
                     "a playing browser takes over when the system player still points at paused music")
        suite.expect(choose([browser], previous: nil, system: 99, includeOtherPlayers: true) == browser,
                     "a newly registered playing client does not need an existing follow relationship")
        suite.expect(choose([music, browser], previous: 20, system: 20, includeOtherPlayers: true) == music,
                     "including other players preserves priority for actively playing music")
        let idleBrowser = source(20, music: false, playing: false)
        suite.expect(NotchPlaybackSource.preferred(in: [music, browser], previousPID: 10, systemPID: 10,
                                                   selection: browser.selection) == browser,
                     "an explicit browser selection overrides simultaneous music playback")
        suite.expect(choose([paused, idleBrowser], previous: 10, system: 10, includeOtherPlayers: true) == paused,
                     "an unrelated paused browser cannot replace a music resume control")
        suite.expect(choose([paused, idleBrowser], previous: 20, system: 20, includeOtherPlayers: true) == idleBrowser
                     && choose([paused, idleBrowser], previous: 20, system: 20) == paused,
                     "pausing a followed browser keeps its place instead of switching to paused music")
        let otherVideo = source(40, music: false)
        suite.expect(choose([paused, idleBrowser, otherVideo], previous: 20, system: 20, includeOtherPlayers: true) == otherVideo
                     && choose([idleBrowser, otherVideo], previous: 20, system: 20, includeOtherPlayers: true) == otherVideo
                     && choose([music, idleBrowser], previous: 20, system: 20, includeOtherPlayers: true) == music,
                     "another playing player or playing music takes over from a paused followed browser")
        suite.expect(NotchPlaybackSource.preferred(in: [music, idleBrowser], previousPID: 20, systemPID: 10,
                                                   selection: browser.selection) == idleBrowser,
                     "pausing a chosen browser keeps its resume control reachable")
        suite.expect(NotchPlaybackSource.preferred(in: [music], previousPID: 20, systemPID: 10,
                                                   selection: browser.selection) == music,
                     "closing the chosen source restores automatic selection")
        suite.expect(NotchPlaybackSource.preferred(in: [music, source(20, music: false, track: false)],
                                                   previousPID: 20, systemPID: 10, selection: browser.selection) == music,
                     "a chosen source that loses its track no longer hides available playback")
        let decoded = NotchPlaybackSource.decode([browser.reply, music.reply, browser.reply])
        suite.expect(decoded == [music, browser], "source replies have stable ordering and reject duplicate processes")
        var helper = browser
        helper.displayName = "Browser"
        suite.expect(NotchPlaybackSource.decode([helper.reply]) == [helper] && helper.selection == browser.selection,
                     "a browser helper displays its owning app without changing the command destination")
        helper.displayName = String(repeating: "x", count: 257)
        suite.expect(NotchPlaybackSource.decode([helper.reply]).first?.displayName == nil,
                     "unbounded source names fall back to the local application name")
        var malformed = browser.reply
        malformed["pid"] = true
        suite.expect(NotchPlaybackSource.decode([malformed]).isEmpty
                     && NotchPlaybackSource.decode(Array(repeating: browser.reply, count: 17)).isEmpty,
                     "invalid and unbounded source replies cannot populate the chooser")
        var waiting = browser.reply
        waiting["hasTrack"] = false
        let chosen = NotchPlaybackSource.decode([waiting], selectedPID: 20).first
        suite.expect(NotchPlaybackSource.decode([waiting]).isEmpty && chosen?.pid == 20 && chosen?.hasTrack == false,
                     "a source without a track is listed only while it is the chosen one")
        suite.expect(NotchPlaybackSource.decodePID(20) == 20 && NotchPlaybackSource.decodePID(true) == nil,
                     "the chosen source's process is validated like a listed one")
        for command in [NotchPlaybackCommand.source(browser.selection), .source(nil)] {
            let request = NotchPlaybackRequest(command: command)
            suite.expect(request.message.flatMap(NotchPlaybackRequest.init(message:)) == request,
                         "source selection round-trips without borrowing a playback revision")
        }
        for message in ["source 0 YXBw", "source 20 !!!", "source 20 ", "source-auto extra"] {
            suite.expect(NotchPlaybackRequest(message: message) == nil, "malformed source choices are rejected")
        }
        suite.expect(choose([idleBrowser, paused], previous: 10) == paused,
               "pausing music keeps its resume control reachable once nothing is playing")
        suite.expect(choose([idleBrowser, paused]) == paused, "reopening the music surface can still reach paused music")
        suite.expect(choose([browser, paused, other], previous: 10) == other,
               "playing music still outranks a playing browser and a paused music app")
        // A music app open but stopped, a video playing in the browser: the
        // island used to go blank, since paused music outranked everything.
        suite.expect(choose([paused, browser], previous: nil, system: 20, includeOtherPlayers: true) == browser,
               "with other players enabled, a stopped music app does not hide a playing video")
        suite.expect(choose([browser, source(10, music: true, track: false)], includeOtherPlayers: true) == browser,
               "with other players enabled, an empty music app does not hide browser playback")
        suite.expect(choose([browser], previous: 10, includeOtherPlayers: true) == browser,
                     "with other players enabled, closing the music app releases its priority")
        suite.expect(choose([source(10, music: true, track: false)], previous: 10) == nil,
               "clearing the track never preserves a stale music selection")
        suite.expect(choose([music, other, browser], previous: 30) == other,
               "two playing music apps keep the previously controlled app")
        suite.expect(choose([paused, other, browser], previous: 10) == other,
               "newly playing music takes priority over another app's paused track")
        suite.expect(choose([music, other], system: 30) == other,
               "the system's choice breaks an initial tie between playing music apps")
        suite.expect(choose([browser], system: 99) == nil, "an unrelated remembered video never becomes a fallback")
        suite.expect(choose([source(0, music: true), browser], includeOtherPlayers: true) == browser,
                     "invalid process identities are not controllable")
        suite.expect(choose([], previous: 10) == nil, "no surviving session leaves no command destination")
    }

    private static func lyricExpansion(_ suite: TestSuite) {
        let repeated = String(repeating: "[00:01]", count: 2000) + String(repeating: "x", count: 110_000)
        suite.expect(repeated.utf8.count < NotchLyricsSupport.maximumBytes,
               "the expansion regression fixture fits inside the transport's input bound")
        suite.expect(NotchLyricsSupport.parse(repeated, duration: 180).isEmpty,
               "many timestamps cannot amplify a small response into hundreds of megabytes")
        let voices = (0..<2000).map { "[00:01]voice \($0)" }.joined(separator: "\n")
        let grouped = NotchLyricsSupport.parse(voices, duration: 180)
        suite.expect(grouped.count == 1 && grouped.first?.text.hasPrefix("voice 0\nvoice 1\n") == true
               && grouped.first?.text.hasSuffix("voice 1999") == true,
               "grouping equal timestamps preserves ordered voices with one final join")
        suite.expect(grouped.reduce(0) { $0 + $1.text.utf8.count } <= NotchLyricsSupport.maximumBytes,
               "the expanded display text stays within the same byte budget")
        let distinct = (0..<2000).map { "[\($0 / 60):\($0 % 60)]" }.joined() + String(repeating: "界", count: 30)
        suite.expect(distinct.utf8.count < NotchLyricsSupport.maximumBytes
               && NotchLyricsSupport.parse(distinct, duration: 2200).isEmpty,
               "the expansion bound counts UTF-8 bytes across distinct timestamps as well")
        let normal = NotchLyricsSupport.parse("[00:01][00:03]Chorus\n[00:02]", duration: 10)
        suite.expect(normal.map(\.text) == ["Chorus", "", "Chorus"], "normal repeated verses and timed instrumental gaps still work")
    }

    private static func playback(_ item: String) -> NotchPlayback {
        let track = RadialNowPlayingSnapshot(title: item, artist: "Example", album: "Recording",
            artworkData: nil, appBundleIdentifier: "org.example.player", appPID: 42)
        return NotchPlayback(track: track, isPlaying: true, elapsed: 0, duration: 180, rate: 1,
            sampledAt: Date(timeIntervalSinceReferenceDate: 0), canSeek: false, itemIdentifier: item)
    }

    private static func lyricLifecycle(_ suite: TestSuite) {
        NotchLyricsContract.Preferences.enabled = true
        NotchLyricsContract.Preferences.online = false
        defer { NotchLyricsContract.Preferences.enabled = true; NotchLyricsContract.Preferences.online = false }
        let current = playback("current"), next = playback("next")
        let identity = NotchMusicIdentity(current)
        let imported = NotchLyrics(lines: [NotchLyricLine(time: 1, text: "Imported")], plain: "", instrumental: false)
        let service = NotchLyricsContract.Service()
        service.update(playback: current, visible: true)
        _ = service.memory.replace(imported, for: identity)
        service.memory.adjustOffset(by: 0.75)
        let generation = service.generation
        service.hide()
        suite.expect(!service.visible && service.generation != generation && service.lyrics == imported
               && service.memory.offset == 0.75, "the real hide path cancels work without discarding this song's imported lyrics or adjustment")
        service.update(playback: current, visible: true)
        suite.expect(service.state == .ready && service.lyrics == imported && service.loads.isEmpty
               && service.memory.offset == 0.75, "returning to the same song reuses its import without a network request")
        service.update(playback: current, visible: false)
        service.update(playback: nil, visible: false)
        suite.expect(service.lyrics == imported, "hiding or stopping the metadata consumer is not evidence that the song changed")
        service.playbackChanged(next)
        suite.expect(service.track == NotchMusicIdentity(next) && service.lyrics == nil && service.memory.offset == 0,
               "an observed track change clears the one-song cache while hidden")
        suite.expect(!service.memory.replace(imported, for: identity), "a late result cannot replace the new recording's lyrics")
        service.playbackChanged(nil)
        suite.expect(service.track == nil && service.lyrics == nil, "an actual empty playback snapshot clears the cache")
        NotchLyricsContract.Preferences.online = true
        service.update(playback: current, visible: true)
        let download = service.session
        let panel = NotchLyricsContract.Panel(); service.importPanel = panel
        let requested = service.generation
        service.hide()
        suite.expect(download?.cancelled == true && panel.cancelled && service.session == nil && service.importPanel == nil
               && service.generation != requested, "hiding executes the real cancellation path for both remote lookup and file selection")
        service.update(playback: current, visible: false)
        suite.expect(service.loads.count == 1, "a hidden song never starts an online lookup")
        service.update(playback: current, visible: true)
        suite.expect(service.loads.count == 2, "reopening an uncached song starts one fresh lookup")
        _ = service.memory.replace(imported, for: identity)
        service.memory.adjustOffset(by: 1)
        service.stop()
        suite.expect(service.track == nil && service.lyrics == nil && service.memory.offset == 0 && !service.visible,
               "explicit shutdown releases the retained song, lyrics and offset")
        service.update(playback: current, visible: true)
        _ = service.memory.replace(imported, for: identity)
        NotchLyricsContract.Preferences.enabled = false
        service.hide()
        suite.expect(service.lyrics == nil && service.track == nil, "feature removal clears the cache even when it arrives through the hide path")
    }

    private static func spotifyCrossfade(_ suite: TestSuite) {
        typealias Adapter = NotchPlaybackRoutingContract
        typealias Music = NotchMusicCommandContract
        typealias Context = NotchLyricsContract
        typealias Download = Context.NotchLyricsDownload
        let music = Music.Service(), lyrics = Context.LookupService()
        let previousPlayer = NotchPreferredPlayer.lastPlayed
        Context.Preferences.online = true
        Music.NotchLyricsService.shared.onChange = lyrics.playbackChanged
        defer {
            Music.NotchLyricsService.shared.onChange = nil
            NotchPreferredPlayer.lastPlayed = previousPlayer
            Context.Preferences.online = false
            Download.requests = []
            Adapter.publish(nil)
            Adapter.lastPosition = nil
        }
        let epoch = Date(timeIntervalSinceReferenceDate: 100)
        // Publish the adapter's real revision and clock, then use the same
        // decoded snapshot for the music service and the view's follow-up.
        func reading(_ duration: Double, at time: Double, item: String? = "one",
                     player: String = "com.spotify.client", pid: Int32 = 42,
                     elapsed: Double? = 0.25, sampled: Double = 0, playing: Bool = true,
                     album: String = "Recording") -> NotchPlayback {
            let target = Adapter.Target(pid: pid, bundleIdentifier: player, path: NSObject())
            let now = epoch.addingTimeInterval(time)
            var reply: [String: Any] = ["pid": pid, "displayID": player, "isPlaying": playing,
                "kMRMediaRemoteNowPlayingInfoTitle": "Song", "kMRMediaRemoteNowPlayingInfoArtist": "Example",
                "kMRMediaRemoteNowPlayingInfoAlbum": album, "kMRMediaRemoteNowPlayingInfoDuration": duration,
                "kMRMediaRemoteNowPlayingInfoPlaybackRate": playing ? 1.0 : 0.0]
            reply["itemIdentifier"] = item
            let context = Adapter.publish(target, info: reply)
            reply["playbackRevision"] = context?.revision.uuidString
            if let elapsed {
                Adapter.settlePosition(&reply, sample: (elapsed, epoch.addingTimeInterval(sampled)),
                                       revision: context?.revision, now: now)
            } else { Adapter.lastPosition = nil }
            return NotchPlayback.decode(Adapter.encodedReply(reply), now: now,
                                        commandContext: NotchPlaybackContext(reply: reply))!
        }
        func show(_ playback: NotchPlayback?, visible: Bool = true) {
            music.apply(.init(playback: playback, artwork: nil, tint: nil, sources: [], automatic: true, selectedPID: nil))
            lyrics.update(playback: music.playback, visible: visible)
        }
        func begin(_ playback: NotchPlayback) {
            lyrics.stop()
            Download.requests = []
            show(playback)
        }
        let payload = Data(#"{"trackName":"Song","artistName":"Example","albumName":"Recording","duration":93.257,"syncedLyrics":"[00:01]Verse"}"#.utf8)
        let full = reading(93.257, at: 0), shorter = reading(89.257, at: 1)
        let original = NotchMusicIdentity(full)
        suite.expect(full.rate == 1 && shorter.rate == 1 && full.elapsed == 0.25 && shorter.elapsed == 1.25,
                     "the adapter advances playback from its original timestamp")
        suite.expect(full.commandContext != nil && full.commandContext == shorter.commandContext
                     && original != NotchMusicIdentity(shorter), "the adapter keeps its revision while durations remain distinct")
        begin(full)
        Download.requests[0].completion(.payload(payload))
        Context.DispatchQueue.main.drain()
        lyrics.memory.adjustOffset(by: 0.75)
        let generation = lyrics.generation
        show(shorter)
        suite.expect(music.playback?.duration == 89.257 && lyrics.track == original && lyrics.state == .ready
                     && lyrics.lyrics?.lines.first?.text == "Verse" && lyrics.memory.offset == 0.75
                     && lyrics.generation == generation && Download.requests.count == 1,
                     "Spotify 93.257 to 89.257 keeps the original lyrics, offset and lookup while playback uses the new length")
        show(reading(89.257, at: 20, playing: false))
        lyrics.hide()
        show(reading(89.257, at: 30))
        suite.expect(lyrics.state == .ready && lyrics.memory.offset == 0.75 && Download.requests.count == 1,
                     "pausing and reopening the confirmed track later keeps the lyric adjustment")
        show(reading(89.257, at: 31, item: "two"))
        suite.expect(lyrics.lyrics == nil && lyrics.memory.offset == 0 && Download.requests.count == 2,
                     "equal labels and length with a different item still start a new lookup")

        Context.Preferences.online = false
        begin(full)
        let imported = NotchLyrics(lines: [.init(time: 1, text: "Imported")], plain: "", instrumental: false)
        lyrics.memory.replace(imported, for: original)
        lyrics.memory.adjustOffset(by: 1)
        lyrics.hide()
        show(shorter, visible: false)
        lyrics.update(playback: music.playback, visible: true)
        suite.expect(lyrics.lyrics == imported && lyrics.memory.offset == 1 && Download.requests.isEmpty,
                     "a hidden import survives the transition and reopening offline")
        show(nil)
        suite.expect(lyrics.track == nil && lyrics.lyrics == nil, "the adapter reporting no song clears the import")
        Context.Preferences.online = true
        let start = reading(93.257, at: 0)
        begin(start)
        let pending = Download.requests[0]
        show(reading(81.257, at: 1))
        pending.completion(.payload(payload))
        Context.DispatchQueue.main.drain()
        suite.expect(!pending.session.cancelled && lyrics.state == .ready && Download.requests.count == 1,
                     "the original in-flight lookup can finish at the twelve-second boundary")
        show(reading(80.257, at: 2))
        suite.expect(lyrics.lyrics == nil && Download.requests.count == 2, "successive reductions cannot accumulate")
        begin(start)
        Download.requests[0].completion(.failed)
        Context.DispatchQueue.main.drain()
        show(reading(89.257, at: 1))
        suite.expect(lyrics.state == .failed && Download.requests.count == 1, "a fade does not retry a failed lookup")
        lyrics.retry()
        let late = Download.requests.last!
        show(reading(89.257, at: 2, item: "two"))
        late.completion(.payload(payload))
        Context.DispatchQueue.main.drain()
        suite.expect(late.session.cancelled && lyrics.lyrics == nil && lyrics.state == .loading,
                     "a late retry result cannot reach the next item")

        func changed(_ first: NotchPlayback, _ next: NotchPlayback, _ reason: String) {
            begin(first)
            let request = Download.requests.first
            show(next)
            suite.expect(lyrics.track == NotchMusicIdentity(next) && request?.session.cancelled == true
                         && (next.duration == 0 ? lyrics.state == .unavailable : Download.requests.count == 2), reason)
        }
        let first = reading(93.257, at: 0)
        changed(first, reading(81.2, at: 1), "a reduction over twelve seconds is rejected before rounding")
        changed(first, reading(94, at: 1), "duration increases are ordinary corrections")
        changed(first, reading(89.257, at: 18), "a mid-song correction is not a crossfade")
        changed(first, reading(89.257, at: 60, sampled: 60), "a long sleep breaks continuity even near the start")
        changed(first, reading(89.257, at: -1, elapsed: 1), "out-of-order readings cannot confirm a fade")
        changed(first, reading(89.257, at: 0, elapsed: 0.5), "the sample clock must advance")
        changed(first, reading(89.257, at: 1, elapsed: 9), "a seek breaks continuity even during the intro")
        changed(first, reading(89.257, at: 1, elapsed: nil), "a missing playback position is not evidence")
        changed(first, reading(89.257, at: 1, elapsed: 0, sampled: 1), "a restarted position with a reused ID is a new play")
        changed(first, reading(89.257, at: 1, album: "Other"), "a reused ID cannot override different metadata")
        var noContext = reading(89.257, at: 1)
        noContext.commandContext = nil
        changed(first, noContext, "an item alone cannot prove that the same playback continued")
        changed(first, reading(0, at: 1), "an unknown duration clears the old lookup")
        show(reading(89.257, at: 2))
        suite.expect(lyrics.state == .loading && Download.requests.count == 2, "a duration arriving later enables the lookup")
        begin(first)
        show(reading(93.257, at: 0.5, playing: false))
        show(reading(89.257, at: 1))
        suite.expect(Download.requests.count == 2, "resuming does not establish a fade across the pause")
        Adapter.publish(nil)
        changed(first, reading(89.257, at: 1), "the same ID in a new adapter revision cannot reuse the lookup")
        changed(reading(93.257, at: 0), reading(89.257, at: 1, pid: 43), "a new process is a new playback")
        changed(reading(93.257, at: 0, player: "com.apple.Music"), reading(89.257, at: 1, player: "com.apple.Music"),
                "another player still uses its exact duration")
        for item: String? in [nil, "", "bad\0id", String(repeating: "a", count: 513)] {
            let a = reading(93.257, at: 0, item: item), b = reading(89.257, at: 1, item: item)
            suite.expect(a.itemIdentifier == nil && b.itemIdentifier == nil && a.commandContext != b.commandContext,
                         "without a valid ID the adapter's revision includes the duration")
            changed(a, b, "a metadata-only match cannot keep the old lyrics")
        }
    }

    private static func lyricLookup(_ suite: TestSuite) {
        typealias Context = NotchLyricsContract
        Context.resetPresentation()
        Context.Preferences.enabled = true
        Context.Preferences.online = true
        defer {
            Context.Preferences.online = false
            Context.NotchLyricsDownload.requests = []
            Context.resetPresentation()
        }
        let playback = NotchPlayback(
            track: RadialNowPlayingSnapshot(title: "Режиссёр", artist: "группа Градусы", album: "Градусы",
                                           artworkData: nil, appBundleIdentifier: nil, appPID: nil),
            isPlaying: true, elapsed: 0, duration: 219, rate: 1, sampledAt: .now, canSeek: false)
        let record: [String: Any] = ["trackName": "Режиссёр", "artistName": "Градусы",
                                     "albumName": "Самые модные хиты", "duration": 219.0,
                                     "syncedLyrics": "[00:01]Fixture", "plainLyrics": "Fixture"]
        let searchReply = try! JSONSerialization.data(withJSONObject: [record])
        let emptyReply = Data("[]".utf8)
        func start(_ source: NotchPlayback = playback) -> Context.LookupService {
            Context.NotchLyricsDownload.requests = []
            let service = Context.LookupService()
            service.update(playback: source, visible: true)
            return service
        }
        let recovered = start()
        suite.expect(Context.NotchLyricsDownload.requests.count == 1
                     && Context.NotchLyricsDownload.requests[0].url.path == "/api/get",
                     "the production lookup starts with one exact request")
        Context.NotchLyricsDownload.requests[0].completion(.missing) // 404
        Context.DispatchQueue.main.drain()
        var index = 1
        while recovered.state == .loading && index < Context.NotchLyricsDownload.requests.count {
            let request = Context.NotchLyricsDownload.requests[index]
            suite.expect(request.url.path == "/api/search" && request.url.host == "lrclib.net"
                         && request.maximumBytes == NotchLyricsSupport.maximumSearchBytes,
                         "fallback requests use the bounded search envelope on the same host")
            request.completion(.payload(index == 2 ? searchReply : emptyReply))
            Context.DispatchQueue.main.drain()
            index += 1
        }
        suite.expect(recovered.state == .ready && recovered.lyrics?.plain == "Fixture"
                     && Context.NotchLyricsDownload.requests.count <= 4,
                     "the real sequential fallback recovers lyrics within four requests")
        let failed = start()
        Context.NotchLyricsDownload.requests[0].completion(.failed)
        Context.DispatchQueue.main.drain()
        suite.expect(failed.state == .failed && Context.NotchLyricsDownload.requests.count == 1,
                     "transport failures do not trigger broad searches")
        failed.hide()
        failed.update(playback: playback, visible: true)
        suite.expect(failed.state == .failed && Context.NotchLyricsDownload.requests.count == 1,
                     "reopening a recent network failure sends no extra request")
        failed.retry()
        suite.expect(failed.state == .loading && Context.NotchLyricsDownload.requests.count == 2,
                     "explicit Retry bypasses the short failure cache")
        Context.NotchLyricsDownload.requests[1].completion(.failed)
        Context.DispatchQueue.main.drain()
        failed.settledAttempt?.expires = Date.distantPast
        failed.hide()
        failed.update(playback: playback, visible: true)
        suite.expect(failed.state == .loading && Context.NotchLyricsDownload.requests.count == 3,
                     "expired attempts allow a fresh lookup without changing the track")
        let missing = start()
        Context.NotchLyricsDownload.requests[0].completion(.missing)
        Context.DispatchQueue.main.drain()
        var requestIndex = 1
        while missing.state == .loading && requestIndex < Context.NotchLyricsDownload.requests.count {
            Context.NotchLyricsDownload.requests[requestIndex].completion(.payload(emptyReply))
            Context.DispatchQueue.main.drain()
            requestIndex += 1
        }
        let attempted = Context.NotchLyricsDownload.requests.count
        missing.hide()
        missing.update(playback: playback, visible: true)
        suite.expect(missing.state == .unavailable && Context.NotchLyricsDownload.requests.count == attempted,
                     "a recent unavailable recording reuses its result when reopened")
        missing.playbackChanged(nil)
        missing.update(playback: playback, visible: true)
        suite.expect(missing.state == .loading && Context.NotchLyricsDownload.requests.count == attempted + 1,
                     "a playback identity change clears the attempt cache")
        let featuredPlayback = NotchPlayback(
            track: RadialNowPlayingSnapshot(title: "Fictional Song (feat. Guest)", artist: "Main Artist",
                                           album: "Album", artworkData: nil, appBundleIdentifier: nil, appPID: nil),
            isPlaying: true, elapsed: 0, duration: 180, rate: 1, sampledAt: .now, canSeek: false)
        let healthyMissing = start(featuredPlayback)
        var healthyCursor = 0
        while healthyMissing.state == .loading && healthyCursor < Context.NotchLyricsDownload.requests.count {
            let request = Context.NotchLyricsDownload.requests[healthyCursor]
            let response = request.url.host == "musicbrainz.org"
                ? Data(#"{"count":0,"artists":[]}"#.utf8) : emptyReply
            request.completion(request.url.path == "/api/get" ? .missing : .payload(response))
            Context.DispatchQueue.main.drain()
            healthyCursor += 1
        }
        suite.expect(healthyMissing.state == .unavailable && Context.NotchLyricsDownload.requests.count <= 6,
                     "healthy empty discovery and alias results are unavailable, not a provider failure")
        let unavailable = start()
        Context.NotchLyricsDownload.requests[0].completion(.serviceUnavailable)
        Context.DispatchQueue.main.drain()
        suite.expect(unavailable.state == .loading && Context.NotchLyricsDownload.requests.count == 2,
                     "HTTP server failures may recover through a working search endpoint")
        Context.NotchLyricsDownload.requests[1].completion(.failed) // network error or rate limit
        Context.DispatchQueue.main.drain()
        suite.expect(unavailable.state == .failed && Context.NotchLyricsDownload.requests.count == 2,
                     "network errors and rate limits stop the fallback chain")
        for mode in 0..<4 {
            let cancelled = start()
            Context.NotchLyricsDownload.requests[0].completion(.missing)
            Context.DispatchQueue.main.drain()
            let pending = Context.NotchLyricsDownload.requests[1]
            switch mode {
            case 0: cancelled.hide()
            case 1: cancelled.stop()
            case 2: Context.Preferences.online = false
            default: cancelled.playbackChanged(nil)
            }
            pending.completion(.payload(searchReply))
            Context.DispatchQueue.main.drain()
            suite.expect(cancelled.lyrics == nil && Context.NotchLyricsDownload.requests.count == 2,
                         "late fallback results cannot publish or continue after hiding, shutdown, lost consent or song changes")
            Context.Preferences.online = true
        }
        let mismatch = start()
        // A 200 response with mismatching album metadata still enters fallback.
        Context.NotchLyricsDownload.requests[0].completion(.payload(try! JSONSerialization.data(withJSONObject: record)))
        Context.DispatchQueue.main.drain()
        suite.expect(mismatch.state == .loading && Context.NotchLyricsDownload.requests.count == 2,
                     "an unusable successful exact response receives the same fallback as a 404")
        func reachMetadata(_ service: Context.LookupService) -> Context.NotchLyricsDownload.Request? {
            var cursor = 0
            while service.state == .loading && cursor < Context.NotchLyricsDownload.requests.count {
                let request = Context.NotchLyricsDownload.requests[cursor]
                if request.url.host == "musicbrainz.org" { return request }
                request.completion(request.url.path == "/api/get" ? .missing : .payload(emptyReply))
                Context.DispatchQueue.main.drain()
                cursor += 1
            }
            return nil
        }
        let artistReply = try! JSONSerialization.data(withJSONObject: ["count": 1, "artists": [[
            "id": UUID().uuidString, "name": "Alternate Artist", "aliases": [["name": "Градусы"]]
        ]]])
        var aliasRecord = record; aliasRecord["artistName"] = "Alternate Artist"
        let aliasReply = try! JSONSerialization.data(withJSONObject: [aliasRecord])
        let verified = start()
        let metadata = reachMetadata(verified)
        suite.expect(metadata?.url.host == "musicbrainz.org",
                     "generic alias verification occurs only after empty catalog searches")
        metadata?.completion(.payload(artistReply))
        Context.DispatchQueue.main.drain()
        let aliasRequest = Context.NotchLyricsDownload.requests.last!
        suite.expect(aliasRequest.url.host == "lrclib.net" && aliasRequest.url.absoluteString.contains("Alternate"),
                     "verified identity provides a bounded catalog query without artist-specific lists")
        aliasRequest.completion(.payload(aliasReply))
        Context.DispatchQueue.main.drain()
        suite.expect(verified.state == .ready && Context.NotchLyricsDownload.requests.count <= 8,
                     "the real lookup recovers a generic artist alias within the total request budget")
        let requestsBeforeReopen = Context.NotchLyricsDownload.requests.count
        verified.hide(); verified.update(playback: playback, visible: true)
        suite.expect(Context.NotchLyricsDownload.requests.count == requestsBeforeReopen,
                     "reopening resolved lyrics never repeats catalog or identity requests")
        let secondPlayback = NotchPlayback(
            track: RadialNowPlayingSnapshot(title: "Second Song", artist: "группа Градусы", album: "Градусы",
                                           artworkData: nil, appBundleIdentifier: nil, appPID: nil),
            isPlaying: true, elapsed: 0, duration: 219, rate: 1, sampledAt: .now, canSeek: false)
        verified.playbackChanged(secondPlayback)
        var cachedCursor = requestsBeforeReopen
        while verified.state == .loading && cachedCursor < Context.NotchLyricsDownload.requests.count {
            let request = Context.NotchLyricsDownload.requests[cachedCursor]
            if request.url.absoluteString.contains("Alternate") {
                var secondRecord = aliasRecord; secondRecord["trackName"] = "Second Song"
                request.completion(.payload(try! JSONSerialization.data(withJSONObject: [secondRecord])))
            } else {
                request.completion(request.url.path == "/api/get" ? .missing : .payload(emptyReply))
            }
            Context.DispatchQueue.main.drain()
            cachedCursor += 1
        }
        suite.expect(verified.state == .ready
                     && Context.NotchLyricsDownload.requests.filter { $0.url.host == "musicbrainz.org" }.count == 1,
                     "another song from the same artist and album reuses verified metadata without extra identity requests")
        verified.stop()
        suite.expect(verified.artistCache.isEmpty, "stopping lyrics clears its bounded metadata cache")
        let wrongLength = start()
        var longRecord = record; longRecord["artistName"] = "Градусы"; longRecord["duration"] = 223
        let wrongReply = try! JSONSerialization.data(withJSONObject: [longRecord])
        var wrongCursor = 0
        while wrongLength.state == .loading && wrongCursor < Context.NotchLyricsDownload.requests.count {
            let request = Context.NotchLyricsDownload.requests[wrongCursor]
            request.completion(request.url.path == "/api/get" ? .missing : .payload(wrongReply))
            Context.DispatchQueue.main.drain()
            wrongCursor += 1
        }
        suite.expect(wrongLength.state == .unavailable
                     && Context.NotchLyricsDownload.requests.allSatisfy { $0.url.host == "lrclib.net" },
                     "a known artist and title with the wrong duration never triggers unnecessary identity verification")
        for mode in 0..<3 {
            let cancelledAlias = start()
            let pending = reachMetadata(cancelledAlias)
            switch mode {
            case 0: cancelledAlias.hide()
            case 1: cancelledAlias.playbackChanged(nil)
            default: Context.Preferences.online = false
            }
            let count = Context.NotchLyricsDownload.requests.count
            pending?.completion(.payload(artistReply))
            Context.DispatchQueue.main.drain()
            suite.expect(cancelledAlias.lyrics == nil && Context.NotchLyricsDownload.requests.count == count,
                         "late identity replies cannot launch catalog queries after hiding, track changes or lost consent")
            Context.Preferences.online = true
        }

    }

    private static func lyricPicker(_ suite: TestSuite) {
        typealias Context = NotchLyricsContract
        Context.Preferences.enabled = true
        Context.Preferences.online = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("notch-lyrics-picker-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder); Context.resetPresentation() }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("selected.lrc")
            try "[00:01]Selected verse".write(to: file, atomically: true, encoding: .utf8)
            for pinned in [false, true] {
                Context.resetPresentation()
                let service = Context.Service()
                let notch = Context.NotchService.shared
                let parent = notch.presentationWindow!
                notch.pinned = pinned
                notch.acceptsSystemFeedback = false
                service.update(playback: playback("same-song"), visible: true)
                service.importLyrics()
                guard let panel = service.importPanel else { suite.expect(false, "a visible lyrics surface can choose a file"); continue }
                suite.expect(panel.parent == nil && !parent.attached && panel.focused && panel.level.rawValue > parent.level.rawValue
                       && !panel.hidesOnDeactivate && notch.expanded && notch.pinned == pinned,
                       "lyrics imports focus a standalone chooser above the island without moving it or changing its pin")
                panel.url = file
                panel.finish(.OK)
                suite.expect(!parent.focused && service.lyrics == nil,
                       "the picker waits for native dismissal and imports off the presentation lane")
                Context.DispatchQueue.main.drain()
                suite.expect(parent.focused && parent.focusReturns == 1 && notch.selected == .music && notch.pinned == pinned,
                       "dismissal returns to the same music and lyrics surface without pinning it")
                Context.DispatchQueue.worker.drain()
                Context.DispatchQueue.main.drain()
                suite.expect(service.lyrics?.lines.first?.text == "Selected verse" && service.visible,
                       "the real bounded import and parser retain the chosen lyrics for the unchanged song")
            }
            for interruption in 0..<6 {
                Context.resetPresentation()
                let service = Context.Service()
                let parent = Context.NotchService.shared.presentationWindow!
                service.update(playback: playback("same-song"), visible: true)
                service.importLyrics()
                let panel = service.importPanel!
                panel.url = file
                switch interruption {
                case 0: service.hide()
                case 1: service.playbackChanged(playback("next-song"))
                case 2: Context.NotchService.shared.acceptsUserInteraction = false
                case 3: Context.NotchService.shared.selected = .downloads
                case 4: Context.NotchService.shared.presentationWindow = Context.Window()
                default: Context.Preferences.enabled = false
                }
                panel.finish(.OK)
                Context.DispatchQueue.worker.drain()
                Context.DispatchQueue.main.drain()
                suite.expect(parent.focusReturns == 0 && service.lyrics == nil,
                       "hide, track change, lock, another section, replacement or disable rejects the old import and focus")
                Context.Preferences.enabled = true
            }
            Context.resetPresentation()
            let cancelled = Context.Service()
            cancelled.update(playback: playback("same-song"), visible: true)
            let old = NotchLyrics(lines: [NotchLyricLine(time: 1, text: "Existing verse")], plain: "", instrumental: false)
            _ = cancelled.memory.replace(old, for: NotchMusicIdentity(playback("same-song")))
            cancelled.memory.adjustOffset(by: 0.5)
            cancelled.importLyrics()
            cancelled.importPanel?.finish(.cancel)
            Context.DispatchQueue.main.drain()
            suite.expect(cancelled.lyrics == old && cancelled.memory.offset == 0.5
                   && Context.DispatchQueue.worker.jobs.isEmpty && Context.NotchService.shared.presentationWindow?.focused == true,
                   "Cancel keeps the current lyrics and adjustment and returns without reading a file")
            cancelled.importLyrics()
            cancelled.importPanel?.url = file
            cancelled.importPanel?.finish(.OK)
            let returns = Context.NotchService.shared.presentationWindow!.focusReturns
            cancelled.hide()
            Context.DispatchQueue.worker.drain()
            Context.DispatchQueue.main.drain()
            suite.expect(Context.NotchService.shared.presentationWindow!.focusReturns == returns && cancelled.lyrics == old,
                   "leaving after dismissal cancels both the queued focus return and a late file result")
        } catch { suite.expect(false, "lyrics picker fixture failed: \(error)") }
    }

    private static func rememberedLyrics(_ suite: TestSuite) {
        typealias Context = NotchLyricsContract
        typealias Files = Context.NotchLyricsLocalFiles
        Context.resetPresentation()
        Context.Preferences.enabled = true
        Context.Preferences.online = false
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("notch-lyrics-remembered-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: folder)
            Context.Preferences.online = false
            Context.NotchLyricsDownload.requests = []
            Context.resetPresentation()
        }
        func relaunched(_ title: String, duration: Double = 180, pid: Int32 = 77) -> NotchPlayback {
            NotchPlayback(track: RadialNowPlayingSnapshot(title: title, artist: "Example", album: "Recording",
                                                          artworkData: nil, appBundleIdentifier: "org.example.player", appPID: pid),
                          isPlaying: true, elapsed: 0, duration: duration, rate: 1,
                          sampledAt: Date(timeIntervalSinceReferenceDate: 0), canSeek: false, itemIdentifier: "session-\(pid)")
        }
        func drain() { Context.DispatchQueue.worker.drain(); Context.DispatchQueue.main.drain() }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("chosen.lrc")
            try "[00:01]Chosen verse".write(to: file, atomically: true, encoding: .utf8)
            let service = Context.Service()
            service.update(playback: playback("same-song"), visible: true)
            suite.expect(service.state == .consent, "an unchosen song without consent shows the normal empty state")
            service.importLyrics()
            service.importPanel?.url = file
            service.importPanel?.finish(.OK)
            drain()
            let original = NotchMusicIdentity(playback("same-song"))
            suite.expect(service.lyrics?.lines.first?.text == "Chosen verse" && service.memory.isLocal && Files.contains(original),
                         "a successful import remembers the chosen file for this song")
            service.adjustOffset(by: 0.5)
            service.adjustOffset(by: 0.25)
            suite.expect(Files.lines(for: original)?.offset == 0.75, "adjusting a remembered file's timing is remembered with it")

            service.playbackChanged(nil)
            service.playbackChanged(playback("other-song"))
            suite.expect(service.lyrics == nil, "another song does not show the remembered file")
            let other = NotchMusicIdentity(playback("other-song"))
            _ = service.memory.replace(NotchLyrics(lines: [NotchLyricLine(time: 1, text: "Online")], plain: "", instrumental: false),
                                       for: other)
            service.adjustOffset(by: 1)
            service.resetOffset()
            suite.expect(!Files.contains(other) && Files.lines(for: original)?.offset == 0.75,
                         "adjusting online lyrics never creates or changes a remembered choice")
            service.playbackChanged(nil)
            service.update(playback: relaunched("same-song"), visible: true)
            suite.expect(service.state == .loading && service.lyrics == nil, "the remembered file is read off the presentation lane")
            drain()
            suite.expect(service.lyrics?.lines.first?.text == "Chosen verse" && service.state == .ready
                         && service.memory.offset == 0.75 && service.memory.isLocal && service.loads.isEmpty,
                         "the same song in a relaunched player shows the same file and adjustment without consent or a lookup")

            let moved = folder.appendingPathComponent("renamed.lrc")
            try FileManager.default.moveItem(at: file, to: moved)
            service.playbackChanged(nil)
            service.update(playback: relaunched("same-song", duration: 181), visible: true)
            drain()
            suite.expect(service.lyrics?.lines.first?.text == "Chosen verse",
                         "a renamed file and a slightly different reported length still match the same song")
            service.playbackChanged(nil)
            service.update(playback: NotchPlayback(track: RadialNowPlayingSnapshot(title: "  SAME-song", artist: "EXAMPLE",
                                                                                     album: " Recording ", artworkData: nil,
                                                                                     appBundleIdentifier: "org.example.other", appPID: 9),
                                                   isPlaying: true, elapsed: 0, duration: 180, rate: 1,
                                                   sampledAt: Date(timeIntervalSinceReferenceDate: 0), canSeek: false),
                           visible: true)
            drain()
            suite.expect(service.lyrics?.lines.first?.text == "Chosen verse",
                         "case and surrounding space differences, another player and a missing item ID still name the same song")
            service.playbackChanged(nil)
            service.update(playback: relaunched("same-song", duration: 186), visible: true)
            drain()
            suite.expect(service.lyrics?.lines.first?.text == "Chosen verse",
                         "a player reporting the same song several seconds longer than at import still shows its file")
            service.playbackChanged(nil)
            service.update(playback: relaunched("same song", duration: 180), visible: true)
            drain()
            suite.expect(service.lyrics == nil && service.state == .consent, "a different title is a different song")

            try FileManager.default.removeItem(at: moved)
            service.playbackChanged(nil)
            service.update(playback: relaunched("same-song"), visible: true)
            drain()
            suite.expect(service.lyrics == nil && service.state == .consent && service.loads.isEmpty,
                         "a deleted file quietly returns to the normal surface")

            Context.Preferences.online = true
            let lookup = Context.LookupService()
            Context.NotchLyricsDownload.requests = []
            lookup.update(playback: relaunched("same-song"), visible: true)
            drain()
            suite.expect(Context.NotchLyricsDownload.requests.count == 1 && lookup.lyrics == nil,
                         "with online lookup on, a missing remembered file falls back to the normal lookup")
            Context.Preferences.online = false

            let replacement = folder.appendingPathComponent("replacement.lrc")
            try "[00:03]Replacement verse".write(to: replacement, atomically: true, encoding: .utf8)
            Files.save(Files.location(of: replacement)!, offset: -1.5, for: original)
            service.playbackChanged(nil)
            service.update(playback: relaunched("same-song"), visible: true)
            drain()
            suite.expect(service.lyrics?.lines.first?.text == "Replacement verse" && service.memory.offset == -1.5,
                         "choosing another file for the same song replaces the earlier choice")
            service.resetOffset()
            suite.expect(Files.lines(for: original)?.offset == 0, "resetting a remembered file's timing is remembered")
            service.playbackChanged(nil)
            service.update(playback: relaunched("same-song"), visible: true)
            service.hide()
            drain()
            suite.expect(service.lyrics == nil, "hiding before the read finishes discards the late file result")

            let trash = folder.appendingPathComponent(".Trash")
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            let trashed = trash.appendingPathComponent("replacement.lrc")
            try FileManager.default.moveItem(at: replacement, to: trashed)
            suite.expect(ProductionLyricsLocalFiles.lines(for: original, in: Files.defaults) == nil
                         && Files.contains(original),
                         "a file moved to the Trash is treated as gone without forgetting the choice")

            let restored = folder.appendingPathComponent("restored.lrc")
            try "[00:04]Restored verse".write(to: restored, atomically: true, encoding: .utf8)
            Files.save(.init(bookmark: Data([1]), path: restored.path), offset: 0, for: original)
            suite.expect(Files.lines(for: original)?.lines.first?.text == "Restored verse"
                         && Files.location(of: restored).map { ProductionLyricsLocalFiles.Location(bookmark: $0.bookmark, path: restored.path) } != nil,
                         "a bookmark this build cannot open still finds the file at its last known path")
            try FileManager.default.moveItem(at: restored, to: folder.appendingPathComponent("restored-moved.lrc"))
            suite.expect(Files.lines(for: original)?.lines.first?.text == "Restored verse",
                         "reading through the path renews the bookmark, so a later move is still followed")

            let placeholder = ProductionLyricsLocalFiles.Location(bookmark: Data([1]), path: "/nonexistent.lrc")
            let untitled = NotchMusicIdentity(relaunched("  "))
            Files.save(placeholder, offset: 0, for: untitled)
            suite.expect(!Files.contains(untitled) && !Files.contains(NotchMusicIdentity(relaunched("other-title"))),
                         "a song without a title is never remembered or matched")
            Files.reset()
            func song(_ title: String, _ artist: String, _ album: String) -> NotchMusicIdentity {
                NotchMusicIdentity(NotchPlayback(track: RadialNowPlayingSnapshot(title: title, artist: artist, album: album,
                                                                                 artworkData: nil, appBundleIdentifier: nil, appPID: nil),
                                                 isPlaying: true, elapsed: 0, duration: 185, rate: 1, sampledAt: .now, canSeek: false))
            }
            Files.reset()
            let credited = folder.appendingPathComponent("credited.lrc")
            try "[00:01]Credited verse".write(to: credited, atomically: true, encoding: .utf8)
            Files.save(Files.location(of: credited)!, offset: 0.5, for: song("Barsaat", "Banjaare", "Barsaat"))
            suite.expect(Files.lines(for: song("Barsaat", "Banjaare, Roni", "Barsaat"))?.offset == 0.5
                         && Files.lines(for: song("Barsaat", "Roni & Banjaare", "Barsaat")) != nil,
                         "a player listing every credited artist finds the file chosen where only the main artist was reported")
            Files.save(Files.location(of: credited)!, offset: 1.5, for: song("Barsaat", "Banjaare, Roni", "Barsaat"))
            let replaced = (try? PropertyListDecoder().decode([String: ProductionLyricsLocalFiles.Entry].self,
                                                             from: Files.defaults.data(forKey: DefaultsKey.notchLyricsLocalFiles) ?? Data())) ?? [:]
            suite.expect(replaced.count == 1 && Files.lines(for: song("Barsaat", "Banjaare", "Barsaat"))?.offset == 1.5,
                         "choosing a file from the other player replaces the song's one choice")
            suite.expect(!Files.contains(song("Barsaat", "Someone Else", "Barsaat"))
                         && !Files.contains(song("Barsaat", "Banjaare", "Monsoon Hits")),
                         "the same title by other artists, or on another album, is a different song")
            Files.save(placeholder, offset: 0, for: song("बरसात", "Banjaare", "Single"))
            suite.expect(!Files.contains(song("बरसत", "Banjaare", "Single")),
                         "titles in other scripts that differ only by a vowel sign stay different songs")
            Files.reset()
            Files.save(placeholder, offset: 1, for: NotchMusicIdentity(relaunched("same-song")))
            Files.save(placeholder, offset: 2, for: NotchMusicIdentity(relaunched("Same-Song", duration: 240)))
            let saved = (try? PropertyListDecoder().decode([String: ProductionLyricsLocalFiles.Entry].self,
                                                          from: Files.defaults.data(forKey: DefaultsKey.notchLyricsLocalFiles) ?? Data())) ?? [:]
            suite.expect(saved.count == 1 && saved.values.first?.offset == 2,
                         "one song keeps one choice: a re-import replaces it whatever length the player reports")
            Files.reset()
            let start = Date(timeIntervalSinceReferenceDate: 0)
            for index in 0...ProductionLyricsLocalFiles.limit {
                Files.save(placeholder, offset: 0, for: NotchMusicIdentity(relaunched("song \(index)")),
                           now: start.addingTimeInterval(Double(index)))
            }
            suite.expect(!Files.contains(NotchMusicIdentity(relaunched("song 0")))
                         && Files.contains(NotchMusicIdentity(relaunched("song \(ProductionLyricsLocalFiles.limit)"))),
                         "the remembered choices stay bounded and drop the oldest first")
            suite.expect(!SettingsBackupSupport.exportKeys().contains(DefaultsKey.notchLyricsLocalFiles),
                         "remembered file locations are machine state and never leave this Mac in a backup")
        } catch { suite.expect(false, "remembered lyrics fixture failed: \(error)") }
    }

    private static func selection(_ request: UUID, item: String = "next") -> NotchQueueSelection {
        NotchQueueSelection(requestID: request, pid: 42, currentIdentifier: "current", itemIdentifier: item, offset: 2)
    }

    private static func queueSelection(_ suite: TestSuite) {
        let selected = selection(UUID())
        suite.expect(selected.matches(pid: 42, currentIdentifier: "current", itemIdentifier: "next", offset: 2),
               "the native action can match exactly the immutable row the user chose")
        suite.expect(!selected.matches(pid: 43, currentIdentifier: "current", itemIdentifier: "next", offset: 2)
               && !selected.matches(pid: 42, currentIdentifier: "changed", itemIdentifier: "next", offset: 2)
               && !selected.matches(pid: 42, currentIdentifier: "current", itemIdentifier: "different", offset: 2)
               && !selected.matches(pid: 42, currentIdentifier: "current", itemIdentifier: "next", offset: 3),
               "a refreshed native cache cannot retarget a queued click to another player, track, entry or offset")
        let command = NotchPlaybackCommand.queuePlay(selected)
        suite.expect(command.message.flatMap(NotchPlaybackCommand.init(message:)) == command,
               "process, anchor track and native offset all survive the command transport")
        suite.expect(NotchPlaybackCommand(message: "queue-play \(selected.requestID.uuidString) bmV4dA==") == nil,
               "the old unbound command shape is rejected")
        suite.expect(!selection(UUID(), item: "bad\0item").isValid,
               "the row, writer and native bridge share rejection of NUL identifiers")

        let service = NotchQueueContract.Service()
        let row = NotchQueueItem(id: "next", offset: 2, title: "Next", artist: "", duration: 0)
        service.queueRequest = selected.requestID
        service.playback = playback("current")
        service.upcoming = NotchQueueSnapshot(requestID: selected.requestID, currentIdentifier: "current", pid: 42,
            items: [row], canPlay: true)
        service.sendAllowed = false
        service.playQueued(row)
        suite.expect(!service.queueActionPending && service.queueActionFailed,
               "the real row action releases pending state when the writer rejects a command")
        service.commands.removeAll()
        service.sendAllowed = true
        service.playQueued(row)
        suite.expect(service.commands == [.queuePlay(selected)] && service.queueActionPending,
               "the real UI action captures its displayed process, current song, requested item and native offset")
        service.queueVisible = false
        service.queueActionPending = false
        service.playQueued(row)
        suite.expect(service.commands.count == 1, "a hidden queue cannot enqueue another row action")
        service.queueVisible = true
        service.commands.removeAll()
        service.upcoming = NotchQueueSnapshot(requestID: selected.requestID, currentIdentifier: "current", pid: 42,
            items: [NotchQueueItem(id: "next", offset: 2, title: "Next", artist: "", duration: 0, artwork: Data([1]))],
            canPlay: true)
        service.playQueued(row)
        suite.expect(service.commands == [.queuePlay(selected)], "a row drawn before its cover arrived still plays")
    }

    private static func queueHold(_ suite: TestSuite) {
        let service = NotchQueueHoldContract.Service()
        let request = UUID()
        let cover = Data([1, 2, 3])
        func reply(anchor: String, pid: Int32 = 42, rows: [[String: Any]]) -> [String: Any] {
            ["queueRequest": request.uuidString, "queueAvailable": true, "currentIdentifier": anchor,
             "pid": pid, "queueCanPlay": true, "queueItems": rows]
        }
        let covered = reply(anchor: "a", rows: [["id": "b", "offset": 1, "title": "B", "artworkBase64": cover.base64EncodedString()],
                                                ["id": "c", "offset": 2, "title": "C"]])
        service.queueRequest = request
        service.playback = playback("a")
        service.queueReply = covered
        service.updateQueue()
        suite.expect(service.upcoming?.items.map(\.id) == ["b", "c"] && service.upcomingArtwork == ["b": cover]
               && !service.upcomingIsHeld, "a decoded queue publishes the covers its rows carry")
        let shown = service.upcoming
        service.playback = playback("b")
        service.updateQueue()
        suite.expect(service.upcoming == shown && service.upcomingArtwork == ["b": cover],
               "a song change keeps the rows and covers on screen until the new song's queue arrives")
        suite.expect(service.upcomingIsHeld && service.upcomingRows.map(\.id) == ["c"],
               "held rows leave out the song now playing and refuse row actions")
        service.queueReply = reply(anchor: "b", rows: [["id": "c", "offset": 1, "title": "C"]])
        service.updateQueue()
        suite.expect(service.upcoming?.currentIdentifier == "b" && !service.upcomingIsHeld
               && service.upcomingRows.map(\.id) == ["c"], "the new song's queue replaces the held rows")
        var anonymous = playback("b")
        anonymous.itemIdentifier = nil
        var old = covered
        old["queueRequest"] = UUID().uuidString
        let endings: [(NotchPlayback, [String: Any])] = [
            (playback("b"), ["queueRequest": request.uuidString, "queueAvailable": false]),
            (playback("b"), reply(anchor: "a", pid: 43, rows: [])),
            (playback("b"), old),
            (anonymous, covered)
        ]
        for (current, ending) in endings {
            service.playback = playback("a")
            service.queueReply = covered
            service.updateQueue()
            service.playback = current
            service.queueReply = ending
            service.updateQueue()
            suite.expect(service.upcoming == nil && service.upcomingArtwork.isEmpty,
                   "an unavailable queue, another player, an old request or an unidentified song clears the rows")
        }
    }

    private static func framing(_ suite: TestSuite) {
        let request = UUID()
        let large = NotchQueueSelection(requestID: request, pid: 42,
            currentIdentifier: String(repeating: "c", count: 512), itemIdentifier: String(repeating: "n", count: 512), offset: 20)
        let context = NotchPlaybackContext(pid: 42, revision: UUID())
        let commands = [NotchPlaybackCommand.queue(request), .queuePlay(large), .queueStop, .previous, .next]
            .map { NotchPlaybackRequest(command: $0, context: context) }
        let batch = Data(commands.compactMap(\.message).map { $0 + "\n" }.joined().utf8)
        suite.expect(batch.count > 1024, "the framing fixture exceeds the old combined-buffer limit")
        var framer = NotchPlaybackCommandFramer()
        suite.expect(framer.append(batch).compactMap { $0 } == commands, "one pipe delivery preserves every complete command, including queue-stop")
        var split = NotchPlaybackCommandFramer()
        var decoded: [NotchPlaybackRequest] = []
        for byte in batch { decoded += split.append(Data([byte])).compactMap { $0 } }
        suite.expect(decoded == commands, "commands survive arbitrary byte boundaries")
        var bad = NotchPlaybackCommandFramer()
        let next = NotchPlaybackRequest(command: .next, context: context)
        let oversized = Data((String(repeating: "x", count: NotchPlaybackCommand.maximumMessageBytes + 1) + "\nqueue-stop\n" + next.message! + "\n").utf8)
        let recovered = bad.append(oversized)
        suite.expect(recovered.count == 3 && recovered[0] == nil && recovered[1]?.command == .queueStop && recovered[2] == next,
               "an oversized frame cannot swallow the following cancellation or valid command")
        var unterminated = NotchPlaybackCommandFramer()
        suite.expect(unterminated.append(Data(String(repeating: "x", count: 100_000).utf8)).isEmpty,
               "a long unterminated frame is discarded without retaining the growing input")
        suite.expect(unterminated.append(Data("\nqueue-stop\n".utf8)).compactMap { $0?.command } == [.queueStop],
               "the framer resumes at the next newline after a rejected partial frame")
        for message in ["toggle", "next", "previous", "seek 75", "play 0 \(context.revision) next",
                        "play 42 invalid next", "play 42 \(context.revision) queue-stop"] {
            suite.expect(NotchPlaybackRequest(message: message) == nil, "unbound or malformed playback context cannot reach native dispatch")
        }
    }

    private static func pendingCommands(_ suite: TestSuite) {
        let scheduler = Scheduler()
        let writer = NotchMusicCommandWriter(schedule: scheduler.enqueue)
        var written: [NotchPlaybackCommand] = []
        var failures = 0
        func write(_ data: Data) throws {
            let message = String(data: data, encoding: .utf8)!.trimmingCharacters(in: .newlines)
            if let request = NotchPlaybackRequest(message: message) { written.append(request.command) }
        }
        let first = UUID(), second = UUID()
        writer.start(); writer.setQueueRequest(first)
        suite.expect(writer.submit(.queue(first), write: write, failed: { failures += 1 }), "an active query is accepted for scheduling")
        writer.setQueueRequest(nil)
        _ = writer.submit(.queueStop, write: write, failed: { failures += 1 })
        scheduler.drain()
        suite.expect(written == [.queueStop] && failures == 0, "closing the queue cancels an unsent query while preserving its native stop")
        written.removeAll()
        writer.setQueueRequest(first)
        _ = writer.submit(.queuePlay(selection(first)), write: write, failed: { failures += 1 })
        writer.setQueueRequest(second)
        _ = writer.submit(.queue(second), write: write, failed: { failures += 1 })
        scheduler.drain()
        suite.expect(written == [.queue(second)], "replacing the queue request cancels an unsent play from the previous surface")
        written.removeAll()
        let context = NotchPlaybackContext(pid: 42, revision: UUID())
        _ = writer.submit(.previous, context: context, write: write, failed: { failures += 1 })
        writer.stop(); writer.start()
        scheduler.drain()
        suite.expect(written.isEmpty, "a new adapter process cannot inherit an old pending transport command")
        writer.setQueueRequest(first)
        suite.expect(!writer.submit(.queuePlay(selection(first, item: "bad\0item")), write: write, failed: { failures += 1 })
               && scheduler.work.isEmpty, "invalid identifiers are rejected synchronously so the UI can release its pending state")
        _ = writer.submit(.queue(first), write: { _ in throw NSError(domain: "Test", code: 1) }, failed: { failures += 1 })
        scheduler.drain()
        suite.expect(failures == 1, "an actual write failure is delivered to its still-active request")
        _ = writer.submit(.queue(first), write: { _ in writer.stop(); throw NSError(domain: "Test", code: 1) }, failed: { failures += 1 })
        scheduler.drain()
        suite.expect(failures == 1, "a retired request's write failure cannot alter its replacement")
        suite.expect(!writer.submit(.next, context: context, write: write, failed: { failures += 1 }), "stopped transports reject new commands immediately")
    }

    private static func controlLifecycle(_ suite: TestSuite) {
        typealias Contract = NotchMusicCommandContract
        typealias Adapter = NotchPlaybackRoutingContract
        Contract.DispatchQueue.main = Contract.Scheduler()
        defer {
            Contract.DispatchQueue.main = Contract.Scheduler()
            Adapter.metadata = [:]
            Adapter.publish(nil)
        }
        let service = Contract.Service()
        let nativePath = NSObject()
        let native = Adapter.Target(pid: 42, path: nativePath)
        var metadata: [String: Any] = ["kMRMediaRemoteNowPlayingInfoTitle": "same-title",
                                      "kMRMediaRemoteNowPlayingInfoContentItemIdentifier": "A"]
        Adapter.metadata[ObjectIdentifier(nativePath)] = metadata
        let context = Adapter.publish(native, info: metadata)!
        var current = playback("same-title")
        current.commandContext = context
        current.canSendCommandsDirectly = true
        service.start()
        service.playback = current
        service.seek(to: 75, in: current.track, context: context)
        service.queue.drain()
        func requests() -> [NotchPlaybackRequest] {
            (service.input?.fileHandleForWriting.written ?? []).compactMap {
                String(data: $0, encoding: .utf8).flatMap {
                    NotchPlaybackRequest(message: $0.trimmingCharacters(in: .newlines))
                }
            }
        }
        // The shared playback helper disables seeking; explicitly enable it for this control fixture.
        suite.expect(requests().isEmpty, "read-only native playback cannot enqueue a seek")
        current = NotchPlayback(track: current.track, isPlaying: true, elapsed: 0, duration: 180, rate: 1,
                                sampledAt: Date(), canSeek: true, itemIdentifier: "A", commandContext: context,
                                canSendCommandsDirectly: true)
        service.playback = current
        service.seek(to: 75, in: current.track, context: context)
        service.queue.drain()
        suite.expect(requests().last == NotchPlaybackRequest(command: .seek(75), context: context),
               "the production seek and writer preserve the gesture's process and recording revision")
        Adapter.command = nil
        Adapter.sendPlaybackCommand(requests().last!)
        suite.expect(Adapter.command == 24 && Adapter.destination === nativePath,
               "a stable gesture traverses the real writer, decoder, validation and native dispatch")
        var changed = current
        metadata["kMRMediaRemoteNowPlayingInfoContentItemIdentifier"] = "B"
        Adapter.metadata[ObjectIdentifier(nativePath)] = metadata
        changed.commandContext = Adapter.publish(native, info: metadata)
        Adapter.command = nil
        Adapter.sendPlaybackCommand(requests().last!)
        suite.expect(Adapter.command == nil,
               "a written gesture from the old recording is rejected when native playback changes before dispatch")
        service.playback = changed
        let before = requests().count
        service.seek(to: 90, in: current.track, context: context)
        suite.expect(!service.send(.toggle, context: context) && !service.send(.next, context: nil),
               "an obsolete rendered control or missing revision cannot borrow the current recording")
        service.queue.drain()
        suite.expect(requests().count == before,
               "identical visible metadata cannot retarget an earlier gesture after the recording revision changes")
        _ = service.send(.previous)
        service.queue.drain()
        suite.expect(requests().last?.context == changed.commandContext,
               "the gesture route captures its current playback context at submission")
        _ = service.send(.next)
        let pipe = service.input!
        service.stop()
        service.queue.drain()
        suite.expect(pipe.fileHandleForWriting.written.count == before + 1,
               "closing the last music consumer cancels its still-unwritten controls")

        suite.expect(!service.awaitingPlayback, "a stopped subscription is not waiting for a reading")
        service.start()
        let launches = service.launches
        suite.expect(service.awaitingPlayback, "a fresh subscription waits for the adapter's first reply before reporting nothing playing")
        service.connectionEnded()
        for _ in 0..<100 { service.start() }
        suite.expect(service.launches == launches && Contract.DispatchQueue.main.jobs.count == 1,
               "preference updates cannot bypass a pending recovery or launch extra helpers")
        suite.expect(service.awaitingPlayback, "a pending recovery keeps the first reading outstanding")
        Contract.DispatchQueue.main.drain()
        suite.expect(service.launches == launches + 1, "unexpected termination receives one delayed recovery while music is wanted")
        service.connectionEnded()
        Contract.DispatchQueue.main.drain()
        service.connectionEnded()
        for _ in 0..<100 { service.start() }
        suite.expect(service.launches == launches + 2 && Contract.DispatchQueue.main.jobs.isEmpty,
               "persistent failure stops after two retries even if preferences continue changing")
        suite.expect(!service.awaitingPlayback, "giving up on the adapter ends the wait so the empty state can show")
        service.stop()
        service.start()
        service.connectionEnded()
        let cancelledLaunches = service.launches
        service.stop()
        Contract.DispatchQueue.main.drain()
        suite.expect(service.launches == cancelledLaunches && !service.wantsPlayback && !service.awaitingPlayback,
               "disabling, hiding the last consumer or suspending cancels delayed recovery")
        service.start()
        service.connectionEnded()
        service.stop()
        service.start()
        let replacementLaunches = service.launches
        Contract.DispatchQueue.main.drain()
        suite.expect(service.launches == replacementLaunches,
               "a delayed recovery from an ended subscription cannot launch inside its replacement")
        // Two quick exits spend the budget. An adapter that then runs for over
        // a minute before it ends is not crash looping.
        service.connectionEnded()
        Contract.DispatchQueue.main.drain()
        service.connectionEnded()
        Contract.DispatchQueue.main.drain()
        service.uptime += 61
        let budgetLaunches = service.launches
        service.connectionEnded()
        Contract.DispatchQueue.main.drain()
        suite.expect(service.launches == budgetLaunches + 1,
               "an adapter that ran for over a minute gets a fresh restart budget")
        service.connectionEnded()
        Contract.DispatchQueue.main.drain()
        service.connectionEnded()
        suite.expect(Contract.DispatchQueue.main.jobs.isEmpty && !service.awaitingPlayback,
               "quick exits after that still stop after two retries")

        for raw: Any in [true, 0, -1, 42.5, Double(Int32.max) + 1] {
            suite.expect(NotchPlaybackContext(reply: ["pid": raw, "playbackRevision": UUID().uuidString]) == nil,
                   "metadata cannot bind controls to malformed process identities")
        }
        let raw: [String: Any] = ["pid": 42, "playbackRevision": context.revision.uuidString]
        suite.expect(NotchPlaybackContext(reply: raw) == context,
               "the recording revision survives the adapter reply without depending on UUID letter case")
    }
}
