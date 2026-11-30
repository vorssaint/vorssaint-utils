// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Whether the song Apple Music plays is a favorite, and a way to change it,
/// through the same Automation consent the playback buttons use. Read only
/// while the music page is open, only while its heart is on the page, and only
/// through a consent already given: a press on the heart is what asks for it.
final class NotchAppleMusicLikeService: ObservableObject {
    static let shared = NotchAppleMusicLikeService()
    /// What the heart shows, with the track and the song it was read for.
    @Published private(set) var favorite = NotchAppleMusicLikeSupport.Favorite()
    @Published private(set) var busy = false
    @Published private(set) var failed = false
    @Published private(set) var requestingAccess = false
    private let queue = DispatchQueue(label: "com.vorssaint.notch-applemusic-like", qos: .utility)
    private var generation = UUID()

    private init() {}

    /// Nil until Music answers, or while it has not been allowed to.
    var liked: Bool? { favorite.liked }

    func offers(_ playback: NotchPlayback?) -> Bool {
        playback?.track.appBundleIdentifier == NotchAppleMusicLikeSupport.bundleIdentifier
    }

    /// Runs when the page opens and whenever its song or player changes, since
    /// a song can also be favorited in Music itself. Opening the page must not
    /// raise the system's prompt to control Music, so nothing is sent while the
    /// side button is still the audio output, and nothing in the background
    /// unless the consent has been given already.
    func refresh(for playback: NotchPlayback?) {
        let requested = UUID()
        generation = requested
        busy = false
        failed = false
        let choice = NotchMusicSidePlace.sanitized(UserDefaults.standard.string(forKey: DefaultsKey.notchMusicSideButton))
        guard let playback, choice.showsHeart(offered: offers(playback), preview: false),
              let target = NotchMusicAutomation.Target(playback) else { favorite.begin(nil); return }
        favorite.begin(NotchMusicIdentity(playback))
        queue.async { [weak self] in
            var reading: NotchAppleMusicLikeSupport.Reading?
            if NotchMusicAutomation.access(to: target) == .granted {
                let reply = AppleScriptRunner.runDetailed(NotchAppleMusicLikeSupport.readScript)
                reading = reply.ok ? NotchAppleMusicLikeSupport.reading(in: reply.output) : nil
            }
            DispatchQueue.main.async {
                guard let self, self.generation == requested else { return }
                self.favorite.read(reading)
            }
        }
    }

    /// The first press while Music has not been allowed asks for consent only.
    /// A press writes to the track the state was read for, and to no other.
    func toggle(for playback: NotchPlayback?) {
        guard offers(playback), !busy, !requestingAccess else { return }
        switch favorite.press(on: playback.map(NotchMusicIdentity.init)) {
        case .ask:
            requestAccess(for: playback)
        case .reread:
            refresh(for: playback)
        case .write(let track, let liked):
            guard let script = NotchAppleMusicLikeSupport.writeScript(liked, track: track) else { refresh(for: playback); return }
            busy = true
            failed = false
            let requested = generation
            queue.async { [weak self] in
                let reply = AppleScriptRunner.runDetailed(script)
                let result = reply.ok ? NotchAppleMusicLikeSupport.write(in: reply.output) : .failed
                DispatchQueue.main.async {
                    guard let self, self.generation == requested else { return }
                    self.busy = false
                    self.favorite.wrote(result)
                    switch result {
                    case .failed: self.failed = true
                    // The song moved on before the script ran: nothing was written, and the heart reads the one playing now.
                    case .changed: self.refresh(for: NotchMusicService.shared.playback)
                    case .liked: break
                    }
                }
            }
        }
    }

    func stop() {
        generation = UUID()
        favorite.begin(nil)
        busy = false
        failed = false
    }

    private func requestAccess(for playback: NotchPlayback?) {
        requestingAccess = true
        failed = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let allowed = AppleScriptRunner.consentToAutomate(bundleID: NotchAppleMusicLikeSupport.bundleIdentifier)
            DispatchQueue.main.async {
                guard let self else { return }
                self.requestingAccess = false
                if allowed { self.refresh(for: NotchMusicService.shared.playback) } else { self.failed = true }
            }
        }
    }
}
