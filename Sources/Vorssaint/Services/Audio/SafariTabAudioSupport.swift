// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// One Safari tab that plays sound or that was muted or paused from here.
/// Window and tab indexes are the 1-based AppleScript ones; `id` stays the
/// same for the life of the tab and is never handed to another tab.
struct SafariAudioTab: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var webContentPID: Int32?
    var windowIndex: Int
    var tabIndex: Int
    var isSingleTabWindow: Bool
    var isActive: Bool
    var isAudible: Bool
    var isMuted: Bool
    var volume: Double?
    var isPaused: Bool?
    var mediaTitle: String?
    var mediaArtist: String?
    var lastAudibleAt: Date
}

enum SafariTabAudioIssue: Equatable, Sendable {
    case accessibilityDenied, automationDenied, automationUndetermined, javaScriptDisabled
}

/// What the page scripts report. Everything comes from the page, so it is
/// shown at most and never logged.
struct SafariTabPageState: Equatable, Sendable {
    var mediaCount: Int
    var volume: Double?
    var muted: Bool
    var playing: Bool
    var mediaTitle: String?
    var mediaArtist: String?
}

/// Why an Apple Event to Safari failed.
enum SafariScriptFailure: Equatable, Sendable {
    case automationDenied, automationUndetermined, javaScriptDisabled, transient
}

/// Hands out tab ids. A key that leaves a scan is forgotten, and the counter
/// only grows, so an element the system reuses for a new tab never inherits
/// the id, and with it the volume, of the tab that closed.
struct SafariTabIdentityTable<Key: Hashable> {
    private var ids: [Key: String] = [:]
    private var next = 1

    var count: Int { ids.count }

    /// Ids for `keys`, in order. Keys absent from this call are dropped.
    mutating func update(_ keys: [Key]) -> [String] {
        var kept: [Key: String] = [:]
        let result = keys.map { key -> String in
            if let id = kept[key] { return id }
            let id = ids[key] ?? mint()
            kept[key] = id
            return id
        }
        ids = kept
        return result
    }

    mutating func removeAll() {
        ids.removeAll()
    }

    private mutating func mint() -> String {
        defer { next += 1 }
        return "safari-tab-\(next)"
    }
}

/// Pure decisions for the Safari tab list: no Accessibility or Apple Event
/// calls here, so all of it can be tested.
enum SafariTabAudioSupport {
    static let bundleIdentifier = "com.apple.Safari"
    static let tabButtonSubrole = "AXTabButton"
    static let tabIdentifierPrefix = "TabBarTab?"
    static let webViewIdentifierPrefix = "BrowserView?"
    static let audioIndicatorIdentifier = "UnifiedField._audioIndicator"

    /// Scan cadence while a view shows the tabs, and in the background.
    static let visibleScanInterval: TimeInterval = 1
    static let backgroundScanInterval: TimeInterval = 5
    /// A JavaScript refusal is asked again at most this often.
    static let javaScriptRetryInterval: TimeInterval = 60
    /// A tab paused from here stays listed this long, so it can be resumed.
    static let pausedRetention: TimeInterval = 600

    /// How long a tab stays listed after its speaker or playing page was last
    /// seen: Safari hides the speaker briefly after a volume change or unmute,
    /// and a tab paused in its page can still be resumed for a moment.
    static let listedGrace: TimeInterval = 10

    // MARK: - Accessibility identifiers

    /// `TabBarTab?isPinned=false&isNarrow=false&isActive=true`. Nil unless
    /// the identifier is a tab's and says whether it is active.
    static func tabBarAttributes(_ identifier: String) -> (isActive: Bool, isPinned: Bool)? {
        guard let query = query(of: identifier, prefix: tabIdentifierPrefix),
              let active = query["isActive"].flatMap(flag) else { return nil }
        return (active, query["isPinned"].flatMap(flag) ?? false)
    }

    /// `BrowserView?IsPageLoaded=true&WebViewProcessID=97188`: the web
    /// content process of the window's active tab.
    static func webViewProcessID(_ identifier: String) -> Int32? {
        guard let query = query(of: identifier, prefix: webViewIdentifierPrefix),
              let text = query["WebViewProcessID"], let pid = Int32(text), pid > 0 else { return nil }
        return pid
    }

    /// The trimmed title, else a name built from the process.
    static func displayName(title: String?, pid: Int32?) -> String {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? SafariTabAudioStrings.tabFallbackName(pid: pid) : trimmed
    }

    /// Whether the AppleScript tab at an index is the Accessibility tab seen
    /// there. An empty title proves nothing, so it never matches.
    static func titlesMatch(accessibility: String, script: String) -> Bool {
        let lhs = accessibility.trimmingCharacters(in: .whitespacesAndNewlines)
        let rhs = script.trimmingCharacters(in: .whitespacesAndNewlines)
        return !lhs.isEmpty && lhs == rhs
    }

    private static func query(of identifier: String, prefix: String) -> [String: String]? {
        guard identifier.hasPrefix(prefix) else { return nil }
        var pairs: [String: String] = [:]
        for part in identifier.dropFirst(prefix.count).split(separator: "&") {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2, !pair[0].isEmpty else { return nil }
            pairs[String(pair[0])] = String(pair[1])
        }
        return pairs
    }

    private static func flag(_ text: String) -> Bool? {
        switch text {
        case "true", "1": return true
        case "false", "0": return false
        default: return nil
        }
    }

    // MARK: - Scheduling

    /// Nil stops scanning. Scans run while Safari makes sound, quickly while
    /// a view shows them; tabs kept listed while silent (muted or paused
    /// from here) keep the slow scan so they leave when they close. While
    /// Safari makes sound and no tab is listed yet, the speaker icon may not
    /// be drawn, so the scan stays quick even without a view.
    static func scanInterval(enabled: Bool, safariRunning: Bool, audioRunning: Bool,
                             retainsTabs: Bool, viewVisible: Bool) -> TimeInterval? {
        guard enabled, safariRunning else { return nil }
        if audioRunning { return viewVisible || !retainsTabs ? visibleScanInterval : backgroundScanInterval }
        return retainsTabs ? backgroundScanInterval : nil
    }

    /// Whether the speaker found for a tab proves that the tab makes sound.
    /// A tab bar speaker is the tab's own. A window without a tab bar only has
    /// the address field's indicator, which Safari shows while any tab plays,
    /// so the page has to agree, or no other tab may account for the sound.
    /// A nil `pagePlaying` means the page has no media element to ask.
    static func hasOwnSpeaker(isSingle: Bool, hasIndicator: Bool, pagePlaying: Bool?,
                              otherTabHasSpeaker: Bool) -> Bool {
        guard hasIndicator else { return false }
        guard isSingle else { return true }
        return pagePlaying ?? !otherTabHasSpeaker
    }

    /// Whether a tab belongs in the list.
    static func isListed(hasSoundButton: Bool, audioRunning: Bool, mutedHere: Bool,
                         pausedHereAt: Date?, listedAt: Date? = nil, now: Date) -> Bool {
        if hasSoundButton && audioRunning { return true }
        if mutedHere { return true }
        if let pausedHereAt, now.timeIntervalSince(pausedHereAt) < pausedRetention { return true }
        if let listedAt, now.timeIntervalSince(listedAt) < listedGrace { return true }
        return false
    }

    /// Error numbers from running a page script. Anything but consent, a
    /// timeout, a vanished Safari or a tab that moved means Safari refused
    /// the script: the page scripts never throw, so that is the Develop menu
    /// setting being off.
    static func scriptFailure(errorNumber: Int) -> SafariScriptFailure {
        switch errorNumber {
        case -1743: return .automationDenied          // errAEEventNotPermitted
        case -1744: return .automationUndetermined    // errAEEventWouldRequireUserConsent
        // Timeout, canceled, process gone, no such object or index, bad reply.
        case -1712, -128, -600, -609, -903, -1728, -1719, -1700: return .transient
        default: return .javaScriptDisabled
        }
    }

    // MARK: - Merging scans

    /// Keeps what the last scan could not read (volume, play state, media
    /// info) for tabs that are still there, and drops tabs that closed.
    static func merge(previous: [SafariAudioTab], scanned: [SafariAudioTab], now: Date) -> [SafariAudioTab] {
        var earlier: [String: SafariAudioTab] = [:]
        for tab in previous where earlier[tab.id] == nil { earlier[tab.id] = tab }
        return scanned.map { tab in
            var merged = tab
            guard let old = earlier[tab.id] else {
                if tab.isAudible { merged.lastAudibleAt = now }
                return merged
            }
            merged.volume = tab.volume ?? old.volume
            merged.isPaused = tab.isPaused ?? old.isPaused
            merged.mediaTitle = tab.mediaTitle ?? old.mediaTitle
            merged.mediaArtist = tab.mediaArtist ?? old.mediaArtist
            merged.lastAudibleAt = tab.isAudible ? now : old.lastAudibleAt
            return merged
        }
    }

    // MARK: - Page scripts

    /// 0...1; a value that is not a number plays untouched.
    static func clampedVolume(_ volume: Double) -> Double {
        guard volume.isFinite else { return volume == -.infinity ? 0 : 1 }
        return min(max(volume, 0), 1)
    }

    /// A JavaScript number literal for a volume. Formatted from a Double
    /// without a locale, so it can never carry a decimal comma or text.
    static func javaScriptNumber(_ volume: Double) -> String {
        String(format: "%.4f", locale: nil, clampedVolume(volume))
    }

    // Every script is an expression that catches everything and returns a
    // JSON string, so a page cannot make one throw at Safari.
    private static func wrapped(_ body: String) -> String {
        "(function(){try{" + body + "}catch(x){return JSON.stringify({ok:false});}})()"
    }

    private static let mediaList = "var l=document.querySelectorAll('video,audio'),i;"

    /// Installed once per page: media that starts playing later gets the
    /// volume and the mute chosen here.
    private static let playHook = """
        if(!window.__vorssaintTabHook){window.__vorssaintTabHook=true;\
        document.addEventListener('play',function(ev){var t=ev.target;\
        if(!t||(t.tagName!=='VIDEO'&&t.tagName!=='AUDIO'))return;\
        try{if(typeof window.__vorssaintTabVolume==='number')t.volume=window.__vorssaintTabVolume;\
        if(window.__vorssaintTabMuted===true&&!t.muted){t.muted=true;t.__vorssaintMuted=true;}}catch(y){}},true);}
        """

    /// Over every `video` and `audio` element: the loudest volume, whether
    /// all are muted, whether any plays, and the Media Session's title and
    /// artist.
    static let readStateScript = wrapped(mediaList + """
        var v=null,m=l.length>0,p=false,e;\
        for(i=0;i<l.length;i++){e=l[i];if(v===null||e.volume>v)v=e.volume;\
        if(!e.muted)m=false;if(!e.paused&&!e.ended)p=true;}\
        var t=null,a=null;try{var d=navigator.mediaSession&&navigator.mediaSession.metadata;\
        if(d){t=d.title?String(d.title):null;a=d.artist?String(d.artist):null;}}catch(y){}\
        return JSON.stringify({ok:true,count:l.length,volume:v,muted:m,playing:p,title:t,artist:a});
        """)

    static func setVolumeScript(_ volume: Double) -> String {
        wrapped("var v=" + javaScriptNumber(volume) + ";window.__vorssaintTabVolume=v;" + mediaList
                + "for(i=0;i<l.length;i++){try{l[i].volume=v;}catch(y){}}" + playHook
                + "return JSON.stringify({ok:true,count:l.length});")
    }

    /// Muting marks the elements it muted, so unmuting leaves alone the ones
    /// the page muted itself, such as a silent autoplaying preview. When
    /// nothing was muted from here, unmuting unmutes everything.
    static func setMutedScript(_ muted: Bool) -> String {
        let body = muted
            ? "window.__vorssaintTabMuted=true;for(i=0;i<l.length;i++){if(!l[i].muted){l[i].muted=true;l[i].__vorssaintMuted=true;}}"
            : "delete window.__vorssaintTabMuted;var n=0;for(i=0;i<l.length;i++){if(l[i].__vorssaintMuted){l[i].muted=false;delete l[i].__vorssaintMuted;n++;}}"
                + "if(!n){for(i=0;i<l.length;i++){l[i].muted=false;}}"
        return wrapped(mediaList + body + playHook + "return JSON.stringify({ok:true,count:l.length});")
    }

    /// Pauses everything playing; otherwise plays what was paused here, or
    /// the last paused element.
    static let togglePlayPauseScript = wrapped(mediaList + """
        var p=[],r;for(i=0;i<l.length;i++){if(!l[i].paused&&!l[i].ended)p.push(l[i]);}\
        if(p.length){for(i=0;i<p.length;i++){p[i].pause();}window.__vorssaintTabPaused=p;\
        return JSON.stringify({ok:true,playing:false});}\
        r=(window.__vorssaintTabPaused||[]).filter(function(e){return e.isConnected;});\
        if(!r.length){for(i=l.length-1;i>=0;i--){if(l[i].paused){r=[l[i]];break;}}}\
        for(i=0;i<r.length;i++){var q=r[i].play();if(q&&q.catch)q.catch(function(){});}\
        window.__vorssaintTabPaused=null;return JSON.stringify({ok:true,playing:r.length>0});
        """)

    // MARK: - Script replies

    private static func object(_ json: String) -> [String: Any]? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["ok"] as? Bool == true else { return nil }
        return object
    }

    /// Nil for anything but a successful read.
    static func pageState(fromJSON json: String) -> SafariTabPageState? {
        guard let object = object(json), let count = object["count"] as? Int, count >= 0 else { return nil }
        let volume = (object["volume"] as? Double).flatMap { $0.isFinite && (0...1).contains($0) ? $0 : nil }
        return SafariTabPageState(mediaCount: count, volume: volume,
                                  muted: object["muted"] as? Bool ?? false,
                                  playing: object["playing"] as? Bool ?? false,
                                  mediaTitle: mediaText(object["title"]),
                                  mediaArtist: mediaText(object["artist"]))
    }

    /// Whether an action script ran.
    static func actionSucceeded(_ json: String) -> Bool {
        object(json) != nil
    }

    /// The play state a toggle left, when it says.
    static func playingAfterToggle(_ json: String) -> Bool? {
        object(json)?["playing"] as? Bool
    }

    private static func mediaText(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else { return nil }
        return String(text.prefix(200))
    }
}
