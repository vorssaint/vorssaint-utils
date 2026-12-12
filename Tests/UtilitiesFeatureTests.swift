// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine
import CoreAudio
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import VMStatisticsCompat

enum UtilitiesFeatureTests {
    static func run(_ suite: TestSuite) {
        FinderNewFileTests.run(suite)
        // MARK: Port manager parser

        let lsofFixture = """
        p123
        cExample Server
        PTCP
        n127.0.0.1:3000
        n127.0.0.1:3000
        n[::1]:3000
        n*:3001
        p456
        cDNS Resolver
        PUDP
        n*:5353
        n[::]:5353
        n192.168.1.5:61234->1.1.1.1:443
        n[fe80::1%en0]:50000->[2606:4700::1111]:443
        p789
        cOther Server
        PTCP
        n*:3000
        """
        let parsedPorts = PortManagerSupport.parseLsof(lsofFixture)
        suite.expect(parsedPorts.map(\.port) == [3000, 3000, 3000, 3001, 5353, 5353].sorted(),
               "port parser keeps distinct TCP and UDP endpoints and removes exact duplicates")
        suite.expect(parsedPorts.filter { $0.pid == 123 }.count == 3,
               "port parser keeps multiple ports and address families for one process")
        suite.expect(parsedPorts.filter { $0.protocolName == "TCP" }.count == 4
                     && parsedPorts.filter { $0.protocolName == "UDP" }.count == 2,
               "port parser preserves each socket's protocol")
        suite.expect(!parsedPorts.contains { $0.port == 443 || $0.port == 61234 || $0.port == 50000 },
               "connected UDP sockets are not listed, and never under their peer's port")
        suite.expect(PortManagerSupport.lsofArguments.contains("-iUDP")
                     && PortManagerSupport.lsofArguments.contains("-sTCP:LISTEN"),
               "port snapshot includes UDP without broadening TCP beyond listeners")

        let invalidEndpointFixture = """
        p789
        cNo Port Process
        PTCP
        n*:4000
        n127.0.0.1
        """
        let parsedInvalid = PortManagerSupport.parseLsof(invalidEndpointFixture)
        suite.expect(parsedInvalid.count == 1 && parsedInvalid.first?.port == 4000,
               "port parser ignores address lines that lack a port instead of pairing with previous port")

        // MARK: Port manager all-interfaces marker (issue #1785)

        let exposedFixture = """
        p321
        cDev Server
        PTCP
        n*:5173
        n0.0.0.0:8000
        n[::]:8001
        n127.0.0.1:8002
        n[::1]:8003
        n192.168.1.20:8004
        n[fe80::1]:8005
        """
        let exposed = Dictionary(uniqueKeysWithValues: PortManagerSupport.parseLsof(exposedFixture)
            .map { ($0.port, PortManagerSupport.listensOnAllInterfaces($0.address)) })
        suite.expect(exposed[5173] == true && exposed[8000] == true && exposed[8001] == true,
               "wildcard IPv4 and IPv6 binds from lsof are marked as listening on all interfaces")
        suite.expect(exposed[8002] == false && exposed[8003] == false,
               "loopback binds stay unmarked because only this Mac can reach them")
        suite.expect(exposed[8004] == false && exposed[8005] == false,
               "a bind to one specific address is not reported as all interfaces")
        suite.expect(!PortManagerSupport.listensOnAllInterfaces("*")
                && !PortManagerSupport.listensOnAllInterfaces(":80")
                && !PortManagerSupport.listensOnAllInterfaces(""),
               "an endpoint without a host part is not marked")

        // MARK: Port manager browser destinations (issue #1787)

        for (address, expected) in [
            ("*:3000", "http://localhost:3000"),
            ("0.0.0.0:3000", "http://127.0.0.1:3000"),
            ("[::]:3000", "http://[::1]:3000"),
            ("127.0.0.1:3000", "http://127.0.0.1:3000"),
            ("[::1]:3000", "http://[::1]:3000"),
            ("192.168.1.20:3000", "http://192.168.1.20:3000"),
            ("[fe80::1%en0]:3000", "http://[fe80::1%25en0]:3000"),
        ] {
            let entries = PortManagerSupport.parseLsof("p321\ncServer\nPTCP\nn\(address)\n")
            suite.expect(entries.first.flatMap { PortManagerSupport.browserURL(for: $0) }?.absoluteString == expected,
                   "opening \(address) uses a reachable HTTP destination and preserves IPv6 scope")
        }
        let udp = PortManagerSupport.parseLsof("p321\ncServer\nPUDP\nn*:5353\n")
        suite.expect(udp.count == 1 && udp.first.flatMap { PortManagerSupport.browserURL(for: $0) } == nil,
               "UDP rows retain copy actions but have no browser destination")
        for (address, port) in [("", 3000), ("127.0.0.1", 3000), (":3000", 3000), ("*:0", 0), ("*:65536", 65536)] {
            let entry = PortManagerEntry(port: port, protocolName: "TCP", address: address,
                                         pid: 321, processName: "Server", startedAt: nil)
            suite.expect(PortManagerSupport.browserURL(for: entry) == nil,
                   "an incomplete endpoint or invalid port has no browser destination")
        }

        for lang in AppLanguage.allCases {
            let strings = FeatureStrings.portManager(lang)
            suite.expect(!strings.copyPort.isEmpty && !strings.copyAddress.isEmpty,
                   "port row copy actions have labels in \(lang)")
            suite.expect(!strings.hubDescription.isEmpty,
                   "port manager has a non-empty hub description for \(lang)")
            suite.expect(!strings.allInterfaces.isEmpty && !strings.allInterfacesHelp.isEmpty
                   && !strings.allInterfaces.contains("\u{2014}")
                   && !strings.allInterfacesHelp.contains("\u{2014}"),
                   "the all-interfaces marker is labelled and explained in \(lang)")
            if lang != .enUS {
                suite.expect(strings.allInterfaces != PortManagerFeatureStrings.enUS.allInterfaces,
                       "the all-interfaces marker is translated for \(lang)")
            }
        }
        suite.expect(Defaults.registeredDefaults[DefaultsKey.panelUtilityPortManager] as? Bool == true,
               "the port manager panel row ships visible like its siblings and travels in backups")

        // MARK: Meeting recorder (dual-track capture + auto-record policy)

        var decider = MeetingAutoRecordDecider(ownPID: 999, gracePolls: 3)
        let ownConsumer = MeetingMicConsumer(pid: 999, bundleID: "us.zoom.xos")
        let siriConsumer = MeetingMicConsumer(pid: 42, bundleID: "com.apple.corespeechd")
        let zoomConsumer = MeetingMicConsumer(pid: 500, bundleID: "us.zoom.xos")
        let unknownConsumer = MeetingMicConsumer(pid: 600, bundleID: "com.example.voiceapp")
        suite.expect(decider.tick(consumers: [ownConsumer, siriConsumer, unknownConsumer]) == .none,
               "auto-record ignores own pid, denied speech daemons, and unknown non-call apps")
        suite.expect(decider.tick(consumers: [zoomConsumer]) == .begin(trigger: zoomConsumer),
               "a known call app opening the mic starts recording immediately")
        suite.expect(decider.tick(consumers: []) == .none
               && decider.tick(consumers: []) == .none,
               "brief mic releases inside the grace window do not split a meeting")
        suite.expect(decider.tick(consumers: [zoomConsumer]) == .none,
               "the call app reclaiming the mic resets the quiet grace counter")
        suite.expect(decider.tick(consumers: []) == .none
               && decider.tick(consumers: []) == .none
               && decider.tick(consumers: []) == .stop,
               "three consecutive quiet polls end an auto-started meeting cleanly")
        suite.expect(decider.tick(consumers: [zoomConsumer]) == .begin(trigger: zoomConsumer),
               "a later call starts a fresh recording")
        decider.noteRecordingStopped()
        suite.expect(decider.tick(consumers: [zoomConsumer]) == .none
               && decider.tick(consumers: [zoomConsumer]) == .none,
               "manual stop suppresses re-triggering while the same call is still active")
        suite.expect(decider.tick(consumers: []) == .none
               && decider.tick(consumers: []) == .none
               && decider.tick(consumers: []) == .none
               && decider.tick(consumers: [zoomConsumer]) == .begin(trigger: zoomConsumer),
               "suppression clears only after a full quiet grace so the next call records")

        var health = MeetingStreamHealth(kickAfter: 2, wedgedAfter: 4, neverStartedAfter: 4)
        suite.expect(health.observe(bytes: 0) == .pending
               && health.observe(bytes: 1024) == .ok
               && health.observe(bytes: 1024) == .quiet
               && health.observe(bytes: 1024) == .stalled
               && health.observe(bytes: 1024) == .quiet
               && health.observe(bytes: 1024) == .wedged
               && health.isWedged,
               "stream health kicks once on stall and flags wedged only after sustained flat bytes")
        suite.expect(health.observe(bytes: 2048) == .ok && !health.isWedged,
               "resumed byte growth clears the wedged state")

        var deadHealth = MeetingStreamHealth(kickAfter: 2, wedgedAfter: 4, neverStartedAfter: 3)
        suite.expect(deadHealth.observe(bytes: 4096) == .pending
               && deadHealth.observe(bytes: 4096) == .pending
               && deadHealth.observe(bytes: 4096) == .stalled
               && deadHealth.observe(bytes: 4096) == .neverStarted
               && deadHealth.isWedged,
               "a stream stuck before its first byte increase gets one kick attempt before reporting neverStarted")

        suite.expect(MeetingRecorderSupport.shouldApplyDetectorStop(isRecording: true, sessionIsAutomatic: true)
               && !MeetingRecorderSupport.shouldApplyDetectorStop(isRecording: true, sessionIsAutomatic: false)
               && !MeetingRecorderSupport.shouldApplyDetectorStop(isRecording: false, sessionIsAutomatic: true),
               "detector stop events end only auto-started sessions, never manual recordings")

        suite.expect(MeetingRecorderSupport.silenceGapFrames(activeElapsedSeconds: 1.0, writtenFrames: 47_000,
                                                             incomingFrames: 512, sampleRate: 48_000) == 0,
               "normal audio callback jitter below 150 ms inserts no silence gap")
        suite.expect(MeetingRecorderSupport.silenceGapFrames(activeElapsedSeconds: 5.0, writtenFrames: 48_000,
                                                             incomingFrames: 480, sampleRate: 48_000) == 191_520,
               "idle tap gaps insert exact silence frames to keep system audio aligned with the mic track")

        let levels = MeetingLevelHistory(capacity: 16)
        levels.ingest(peak: 0.4, frames: 2400, sampleRate: 48_000)
        levels.ingest(peak: 0.8, frames: 2400, sampleRate: 48_000)
        let snap = levels.snapshot(4)
        suite.expect(snap.count == 4 && snap[0] == 0 && snap[1] == 0
               && abs(snap[2] - 0.4) < 0.0001 && abs(snap[3] - 0.8) < 0.0001,
               "level history left-pads young histories and preserves oldest-first block peaks")

        let refDate = Date(timeIntervalSince1970: 1_764_168_000)
        let stem = MeetingRecorderSupport.sessionStem(date: refDate, appName: "Microsoft Teams",
                                                      timeZone: TimeZone(secondsFromGMT: 0)!)
        suite.expect(stem.hasSuffix("-Microsoft-Teams") && !stem.contains(" "),
               "meeting stems sanitize app names into clean filesystem paths")
        suite.expect(MeetingRecorderSupport.uniqueSessionStem(
            baseStem: stem,
            existingFileNames: ["\(stem.lowercased())-mic.wav", "\(stem)-2-system.wav"]
        ) == "\(stem)-3",
               "duplicate session stems avoid case-variant collisions so existing WAVs are never overwritten")
        suite.expect(MeetingRecorderSupport.uniqueSessionStem(
            baseStem: "2026-11-26_10-00-00-σ",
            fileExists: { $0 == "2026-11-26_10-00-00-σ-mic.wav" }
        ) == "2026-11-26_10-00-00-σ-2",
               "filesystem collision check avoids APFS Unicode-equivalent overwrites")
        suite.expect(MeetingRecorderSupport.isRecorderStem("2026-11-26_10-00-00")
               && MeetingRecorderSupport.isRecorderStem("2026-11-26_10-00-00-Zoom")
               && MeetingRecorderSupport.isRecorderStem("2026-11-26_10-00-00-会議")
               && !MeetingRecorderSupport.isRecorderStem("podcast")
               && !MeetingRecorderSupport.isRecorderStem("2026-11-26_10-00-00-"),
               "recorder stem check matches recorder-generated timestamp names including Unicode app labels")
        suite.expect(MeetingRecorderSupport.elapsedLabel(seconds: 65) == "1:05"
               && MeetingRecorderSupport.elapsedLabel(seconds: 3661) == "1:01:01",
               "elapsed timer formats minutes and hours cleanly")
        suite.expect(MeetingRecorderSupport.isMicSilent(peakDb: -80)
               && !MeetingRecorderSupport.isMicSilent(peakDb: -40),
               "silent mic threshold distinguishes dead silence from speech")
        let scanned = MeetingRecorderSupport.scanRecordings(
            fileNames: [
                "2026-11-26_10-00-00-Zoom-system.wav",
                "2026-11-26_10-00-00-Zoom-mic.wav",
                "2026-11-26_11-00-00-Slack-mic.wav",
                "2026-11-26_12-00-00-Active-system.wav",
                "podcast-mic.wav",
                "notes.txt",
            ],
            sizes: [
                "2026-11-26_10-00-00-Zoom-system.wav": 1000,
                "2026-11-26_10-00-00-Zoom-mic.wav": 500,
                "2026-11-26_11-00-00-Slack-mic.wav": 300,
                "podcast-mic.wav": 9999,
            ],
            dates: [
                "2026-11-26_10-00-00-Zoom-system.wav": refDate,
                "2026-11-26_10-00-00-Zoom-mic.wav": refDate,
                "2026-11-26_11-00-00-Slack-mic.wav": refDate.addingTimeInterval(3600),
                "podcast-mic.wav": refDate.addingTimeInterval(7200),
            ],
            excludingStem: "2026-11-26_12-00-00-Active"
        )
        suite.expect(scanned.count == 2
               && scanned[0].label == "Slack" && !scanned[0].hasSystemTrack && scanned[0].hasMicTrack
               && scanned[1].label == "Zoom" && scanned[1].hasSystemTrack && scanned[1].hasMicTrack
               && scanned[1].totalBytes == 1500,
               "recording scanner pairs recorder-generated tracks newest-first, ignores unrelated WAVs, and hides active sessions")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.meetingRecorderAutoRecord] as? Bool == false
               && Defaults.registeredDefaults[DefaultsKey.meetingRecorderEchoCancellation] as? Bool == true
               && Defaults.registeredDefaults[DefaultsKey.panelUtilityMeetingRecorder] as? Bool == true
               && !SettingsBackupSupport.exportKeys().contains(DefaultsKey.meetingRecorderSaveFolder)
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.meetingRecorderAutoRecord),
               "meeting recorder defaults and backup classification keep folder paths machine-local")
        for lang in AppLanguage.allCases {
            let ms = FeatureStrings.meetingRecorder(lang)
            suite.expect(!ms.title.isEmpty && !ms.hubDescription.isEmpty
                   && !ms.autoRecordToggle.isEmpty && !ms.startButton.isEmpty
                   && !ms.noAudioCapturedError.isEmpty,
                   "meeting recorder strings are populated in \(lang)")
        }

        // MARK: Audio transcription (Parakeet Unified English 0.6B)

        suite.expect(AudioTranscriptionSupport.requiredModelFiles.count == 18
               && AudioTranscriptionSupport.totalExpectedModelBytes > 600_000_000,
               "Parakeet Unified English 0.6B manifest pins all 18 Core ML model artifacts")
        suite.expect(AudioTranscriptionSupport.isSupportedAudioURL(URL(fileURLWithPath: "/tmp/call.wav"))
               && AudioTranscriptionSupport.isSupportedAudioURL(URL(fileURLWithPath: "/tmp/memo.M4A"))
               && AudioTranscriptionSupport.isSupportedAudioURL(URL(fileURLWithPath: "/tmp/clip.mp4"))
               && !AudioTranscriptionSupport.isSupportedAudioURL(URL(fileURLWithPath: "/tmp/notes.txt")),
               "transcription drop filter accepts supported audio/video files and rejects non-media")

        let sampleVocabData = Data(#"{"0":"<unk>","1":"▁Hello","2":"▁world","3":".","4":"▁0","5":".","6":"6","7":"▁billion","8":"▁next"}"#.utf8)
        let parsedVocab = (try? AudioTranscriptionSupport.parseVocabulary(data: sampleVocabData)) ?? [:]
        suite.expect(parsedVocab[1] == "▁Hello" && parsedVocab[6] == "6",
               "Parakeet vocab.json parses SentencePiece token IDs cleanly")

        let leftTokens = [
            AudioTranscriptionSupport.EmittedToken(id: 1, frame: 10, probability: 0.9),
            AudioTranscriptionSupport.EmittedToken(id: 2, frame: 160, probability: 0.9),
            AudioTranscriptionSupport.EmittedToken(id: 3, frame: 165, probability: 0.9),
        ]
        let rightTokens = [
            AudioTranscriptionSupport.EmittedToken(id: 2, frame: 161, probability: 0.95),
            AudioTranscriptionSupport.EmittedToken(id: 3, frame: 166, probability: 0.95),
            AudioTranscriptionSupport.EmittedToken(id: 8, frame: 190, probability: 0.95),
        ]
        let mergedTokens = AudioTranscriptionSupport.mergeWindowTokens(
            existing: leftTokens,
            incoming: rightTokens,
            overlapStartFrame: 155,
            overlapEndFrame: 180
        )
        suite.expect(mergedTokens.map(\.id) == [1, 2, 3, 8],
               "overlapping 15s windows anchor on matching seam tokens without duplicating boundary words")

        let decimalTokens = [
            AudioTranscriptionSupport.EmittedToken(id: 1, frame: 0, probability: 0.9),
            AudioTranscriptionSupport.EmittedToken(id: 4, frame: 5, probability: 0.9),
            AudioTranscriptionSupport.EmittedToken(id: 5, frame: 14, probability: 0.9),
            AudioTranscriptionSupport.EmittedToken(id: 6, frame: 15, probability: 0.9),
            AudioTranscriptionSupport.EmittedToken(id: 7, frame: 18, probability: 0.9),
        ]
        let decimalSegs = AudioTranscriptionSupport.segments(from: decimalTokens, vocabulary: parsedVocab)
        suite.expect(decimalSegs.count == 1 && decimalSegs[0].text == "Hello 0.6 billion",
               "decimal numbers like 0.6 are not split into separate sentences")

        let mergedMeeting = AudioTranscriptionSupport.mergeSpeakerSegments(
            systemSegments: [
                AudioTranscriptionSupport.TranscriptSegment(speaker: "Others", text: "Hi there.", startSeconds: 4.0, endSeconds: 5.5),
            ],
            micSegments: [
                AudioTranscriptionSupport.TranscriptSegment(speaker: "You", text: "Hello!", startSeconds: 1.0, endSeconds: 2.0),
                AudioTranscriptionSupport.TranscriptSegment(speaker: "You", text: "Sounds good.", startSeconds: 8.0, endSeconds: 9.0),
            ]
        )
        let formattedMeeting = AudioTranscriptionSupport.formatTranscript(segments: mergedMeeting, includeTimestamps: true)
        suite.expect(formattedMeeting == "[0:01] You: Hello!\n[0:04] Others: Hi there.\n[0:08] You: Sounds good.",
               "dual-track meeting transcripts merge speakers chronologically with timestamps")

        suite.expect(Defaults.registeredDefaults[DefaultsKey.meetingRecorderAutoTranscribe] as? Bool == false
               && Defaults.registeredDefaults[DefaultsKey.panelUtilityAudioTranscription] as? Bool == true
               && Defaults.registeredDefaults[DefaultsKey.audioTranscriptionIncludeTimestamps] as? Bool == true
               && Defaults.registeredDefaults[DefaultsKey.audioTranscriptionSaveBesideAudio] as? Bool == true
               && Defaults.registeredDefaults[DefaultsKey.audioTranscriptionComputeMode] as? String == ParakeetComputeMode.auto.rawValue
               && Defaults.registeredDefaults[DefaultsKey.audioTranscriptionSummaryEnabled] as? Bool == false
               && Defaults.registeredDefaults[DefaultsKey.audioTranscriptionSummaryPrompt] as? String == AudioTranscriptionSupport.defaultSummaryPrompt
               && Defaults.registeredDefaults[DefaultsKey.audioTranscriptionDictationEnabled] as? Bool == false
               && Defaults.registeredDefaults[DefaultsKey.audioTranscriptionDictationShortcut] as? String == GlobalShortcut.voiceDictationDefault.storageValue
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.meetingRecorderAutoTranscribe)
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.audioTranscriptionComputeMode)
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.audioTranscriptionSummaryEnabled)
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.audioTranscriptionSummaryPrompt)
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.audioTranscriptionDictationEnabled)
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.audioTranscriptionDictationShortcut),
               "audio transcription defaults, summary, dictation, and backup export keys are registered cleanly")
        suite.expect(AudioTranscriptionSupport.resolvedSummaryPrompt("   \n  ") == AudioTranscriptionSupport.defaultSummaryPrompt
               && AudioTranscriptionSupport.resolvedSummaryPrompt("  List only action items.  ") == "List only action items.",
               "custom summary prompts trim cleanly and fall back to default when blank")
        suite.expect(AudioTranscriptionSupport.summaryFileURL(forAudioURL: URL(fileURLWithPath: "/tmp/demo.wav")).path == "/tmp/demo-summary.md"
               && AudioTranscriptionSupport.meetingSummaryFileURL(stem: "2026-04-01_10-00-00-zoom", in: URL(fileURLWithPath: "/tmp")).path == "/tmp/2026-04-01_10-00-00-zoom-summary.md",
               "summary output paths sit beside standalone audio and meeting recordings")
        let sampleTranscript = """
        [0:01] You: We decided to ship the Core ML transcription engine this Friday.
        [0:08] Others: Sounds great, I will update the release notes and QA checklist today.
        [0:15] You: Also remember to add the custom summary prompt field before opening the PR.
        [0:22] Others: Agreed, action item noted for the settings screen.
        """
        let fallbackSummary = AudioTranscriptionSupport.fallbackExtractiveSummary(
            transcript: sampleTranscript,
            prompt: "Summarize key decisions and action items"
        )
        suite.expect(!fallbackSummary.isEmpty && !fallbackSummary.contains("[0:01]"),
               "local extractive summary produces clean bullet output without raw timestamps")
        let longTranscript = Array(repeating: "This is a sentence from a long meeting transcript.", count: 300).joined(separator: "\n")
        let chunks = AudioTranscriptionSupport.summaryChunks(for: longTranscript, maxCharacters: 1_000)
        suite.expect(chunks.count > 1 && chunks.allSatisfy { $0.count <= 1_000 },
               "long transcripts split cleanly within bounded chunk size")
        suite.expect(GlobalShortcutRole.voiceDictation.storageKey == DefaultsKey.audioTranscriptionDictationShortcut
               && GlobalShortcutRole.voiceDictation.defaultShortcut == .voiceDictationDefault
               && GlobalShortcutRole.voiceDictation.requiredEnableKeys == [DefaultsKey.audioTranscriptionDictationEnabled]
               && GlobalShortcutRole.voiceDictation.feature == .audioTranscription,
               "voice dictation global shortcut role wires cleanly to audioTranscription")

        // Chrome/browser helper call detection & startup baseline tests.
        suite.expect(MeetingRecorderSupport.normalizedCallBundleID("com.google.Chrome.helper") == "com.google.Chrome"
               && MeetingRecorderSupport.normalizedCallBundleID("com.google.Chrome.helper.renderer") == "com.google.Chrome"
               && MeetingRecorderSupport.normalizedCallBundleID("com.apple.WebKit.GPU") == "com.apple.Safari"
               && MeetingRecorderSupport.normalizedCallBundleID("org.mozilla.plugincontainer") == "org.mozilla.firefox"
               && MeetingRecorderSupport.normalizedCallBundleID("us.zoom.caphost") == "us.zoom.xos"
               && MeetingRecorderSupport.isKnownCallBundleID("com.google.Chrome.helper"),
               "browser and conferencing helper bundle IDs normalize to their owning call app")
        suite.expect(MeetingRecorderSupport.browserCallLabel(
            baseName: "Chrome",
            windowTitles: ["(1) WhatsApp - Google Chrome"]
        ) == "WhatsApp (Chrome)"
               && MeetingRecorderSupport.browserCallLabel(
                   baseName: "Chrome",
                   windowTitles: ["Meet - abc-defg-hij - Google Chrome"]
               ) == "Google Meet (Chrome)",
               "browser call labels refine WhatsApp Web and Google Meet window titles")
        var chromeHelperDecider = MeetingAutoRecordDecider(ownPID: 999, confirmPolls: 2, gracePolls: 2)
        let chromeHelper = MeetingMicConsumer(pid: 512, bundleID: "com.google.Chrome.helper")
        let unrelatedMicApp = MeetingMicConsumer(pid: 777, bundleID: "com.apple.VoiceMemos")
        suite.expect(chromeHelperDecider.tick(consumers: [unrelatedMicApp]) == .none
               && chromeHelperDecider.tick(consumers: [unrelatedMicApp]) == .none,
               "default known-call auto-record ignores unrelated mic apps like Voice Memos")
        suite.expect(chromeHelperDecider.tick(consumers: [chromeHelper]) == .begin(trigger: chromeHelper),
               "WhatsApp Web / browser helper mic consumers trigger auto-recording immediately")
        // Unrelated app holding the mic after the triggering call ends must NOT keep recording alive.
        suite.expect(chromeHelperDecider.tick(consumers: [unrelatedMicApp]) == .none
               && chromeHelperDecider.tick(consumers: [unrelatedMicApp]) == .stop,
               "auto-record stops once the triggering call app releases the mic even if another mic app is active")

        // Explicit broader any-app mode still baselines always-on apps and confirms new ones after 2 polls.
        var baselineDecider = MeetingAutoRecordDecider(ownPID: 999, confirmPolls: 2, gracePolls: 2, anyAppMode: true)
        let alwaysOnUtility = MeetingMicConsumer(pid: 101, bundleID: "com.example.utility")
        let newCallApp = MeetingMicConsumer(pid: 202, bundleID: "com.example.customcall")
        suite.expect(baselineDecider.tick(consumers: [alwaysOnUtility]) == .none
               && baselineDecider.tick(consumers: [alwaysOnUtility]) == .none,
               "unknown always-on mic consumers present at startup are baselined away in any-app mode")
        suite.expect(baselineDecider.tick(consumers: [alwaysOnUtility, newCallApp]) == .none
               && baselineDecider.tick(consumers: [alwaysOnUtility, newCallApp]) == .begin(trigger: newCallApp),
               "newly active unknown mic consumers confirm after two consecutive polls in explicit any-app mode")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.meetingRecorderDetectAnyMicApp] as? Bool == false,
               "broader any-mic-app auto-record mode is opt-in and off by default")

        // Hebrew specialist model (ivrit.ai Core ML), language routing, RTL, VAD, BPE & hallucination filter.
        suite.expect(Defaults.registeredDefaults[DefaultsKey.meetingRecorderShowIndicator] as? Bool == false,
               "meeting recording stays off-screen by default without floating overlays")
        let indicatorSource = (try? String(contentsOfFile: "Sources/Vorssaint/Services/Recorder/RecorderIndicator.swift", encoding: .utf8)) ?? ""
        let hudSource = (try? String(contentsOfFile: "Sources/Vorssaint/Services/QuickTools/QuickToolHUD.swift", encoding: .utf8)) ?? ""
        suite.expect(indicatorSource.contains("panel.sharingType = .none")
               && hudSource.contains("panel.sharingType = .none"),
               "recording indicator and HUD overlays exclude themselves from screen capture and screen sharing")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.audioTranscriptionModelChoice] as? String == TranscriptionModelChoice.auto.rawValue
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.audioTranscriptionModelChoice)
               && AudioTranscriptionSupport.ivritRequiredModelFiles.count == 17
               && AudioTranscriptionSupport.totalExpectedIvritModelBytes > 850_000_000
               && AudioTranscriptionSupport.ivritDownloadURL(for: "config.json").absoluteString
                   == "https://huggingface.co/eranshir/ivrit-ai-whisper-large-v3-turbo-coreml-int8/resolve/main/config.json",
               "ivrit.ai Hebrew model choice default, Core ML manifest, and Hugging Face URL are registered cleanly")
        suite.expect(AudioTranscriptionSupport.routeModel(choice: .auto, detectedLanguage: "he", confidence: 0.9, parakeetReady: true, ivritReady: true) == .ivritHebrew
               && AudioTranscriptionSupport.routeModel(choice: .auto, detectedLanguage: "he", confidence: 0.4, parakeetReady: true, ivritReady: true) == .parakeetEnglish
               && AudioTranscriptionSupport.routeModel(choice: .auto, detectedLanguage: "en", confidence: 0.95, parakeetReady: true, ivritReady: true) == .parakeetEnglish
               && AudioTranscriptionSupport.routeModel(choice: .auto, detectedLanguage: "he", confidence: 0.95, parakeetReady: true, ivritReady: false) == .parakeetEnglish
               && AudioTranscriptionSupport.routeModel(choice: .ivritHebrew, detectedLanguage: "en", confidence: 1.0, parakeetReady: true, ivritReady: true) == .ivritHebrew,
               "confidence-gated auto language routing picks ivrit.ai for Hebrew and Parakeet for English")
        suite.expect(AudioTranscriptionSupport.isPredominantlyHebrew("שלום עולם אמרתי Cursor")
               && !AudioTranscriptionSupport.isPredominantlyHebrew("Hello world"),
               "Hebrew RTL detection identifies predominantly Hebrew text even with embedded English words")
        let hebrewWord = "שלום"
        let hebrewBytes = Array(hebrewWord.utf8)
        let byteToUnicode = Dictionary(uniqueKeysWithValues: AudioTranscriptionSupport.gpt2UnicodeToByte.map { ($1, $0) })
        let bpeToken = String(hebrewBytes.compactMap { byteToUnicode[$0] })
        suite.expect(AudioTranscriptionSupport.decodeWhisperTokens([42], vocab: [42: bpeToken]) == hebrewWord,
               "Whisper GPT-2 byte-BPE decoder round-trips multi-byte Hebrew UTF-8 cleanly")
        let filteredHallucinations = AudioTranscriptionSupport.filterHallucinations([
            .init(text: "תודה רבה", startSec: 0, endSec: 25, avgProb: 0.9),
            .init(text: "Thank you.", startSec: 0, endSec: 12, avgProb: 0.7),
            .init(text: "שלום, מה נשמע היום?", startSec: 1, endSec: 3, avgProb: 0.92),
        ])
        suite.expect(filteredHallucinations.count == 1 && filteredHallucinations[0].text == "שלום, מה נשמע היום?",
               "Whisper hallucination filter drops stretched Hebrew/English noise filler and keeps genuine speech")
        var vadSamples = [Float](repeating: 0, count: 16_000 * 6)
        for i in (16_000 * 2)..<(16_000 * 4) { vadSamples[i] = 0.25 * sin(Float(i) * 0.1) }
        let vadRegions = AudioTranscriptionSupport.speechRegions(in: vadSamples)
        suite.expect(vadRegions.count == 1 && vadRegions[0].startSec > 1.0 && vadRegions[0].endSec < 5.0,
               "energy VAD isolates active speech regions from surrounding silence")

        // Per-segment bilingual ("Heblish") chunking, timestamp shifting, and mixed-language summarization.
        var bilingualSamples = [Float](repeating: 0, count: 16_000 * 10)
        for i in (16_000 * 1)..<(16_000 * 3) { bilingualSamples[i] = 0.25 * sin(Float(i) * 0.1) }
        for i in (16_000 * 6)..<(16_000 * 8) { bilingualSamples[i] = 0.25 * sin(Float(i) * 0.12) }
        let routingChunks = AudioTranscriptionSupport.languageRoutingChunks(in: bilingualSamples)
        suite.expect(routingChunks.count == 2
               && routingChunks[0].endSec < routingChunks[1].startSec,
               "per-segment language routing splits separated bilingual utterances into distinct chunks")
        let shiftedSegs = AudioTranscriptionSupport.shiftSegments([
            .init(speaker: "You", text: "שלום", startSeconds: 0.5, endSeconds: 1.5),
        ], by: 10.0)
        suite.expect(shiftedSegs.count == 1
               && abs(shiftedSegs[0].startSeconds - 10.5) < 0.001
               && abs(shiftedSegs[0].endSeconds - 11.5) < 0.001,
               "segment timestamp shifting aligns chunk outputs with the original audio timeline")
        suite.expect(AudioTranscriptionSupport.summarizeDetectedLanguages(["en", "he"]) == "mixed"
               && AudioTranscriptionSupport.summarizeDetectedLanguages(["he", "he"]) == "he"
               && AudioTranscriptionSupport.summarizeDetectedLanguages(["en"]) == "en"
               && AudioTranscriptionSupport.summarizeDetectedLanguages([]) == nil,
               "detected language summarization identifies mixed English & Hebrew recordings")

        // Hebrew Parakeet TDT routing, dual-Parakeet language resolution, byte-fallback detokenization, and live preview snippets.
        suite.expect(AudioTranscriptionSupport.routeModel(choice: .auto, detectedLanguage: "he", confidence: 0.9, parakeetReady: true, ivritReady: true, parakeetHebrewReady: true) == .parakeetHebrew
               && AudioTranscriptionSupport.routeModel(choice: .parakeetHebrew, detectedLanguage: nil, confidence: 0, parakeetReady: true, ivritReady: true, parakeetHebrewReady: true) == .parakeetHebrew
               && AudioTranscriptionSupport.routeModel(choice: .parakeetHebrew, detectedLanguage: nil, confidence: 0, parakeetReady: true, ivritReady: true, parakeetHebrewReady: false) == nil
               && AudioTranscriptionSupport.routeModel(choice: .auto, detectedLanguage: "en", confidence: 0.9, parakeetReady: true, ivritReady: false, parakeetHebrewReady: true) == .parakeetEnglish
               && AudioTranscriptionSupport.routeModel(choice: .auto, detectedLanguage: "he", confidence: 0.9, parakeetReady: true, ivritReady: true, parakeetHebrewReady: false) == .ivritHebrew,
               "model router prefers fast Hebrew Parakeet TDT when installed and honors explicit model overrides")
        let dualHe = AudioTranscriptionSupport.resolveDualParakeetLanguage(
            englishText: "Shalom Anibodeka Shavita",
            englishAvgProb: 0.7868,
            englishNLConfidence: 0.05,
            hebrewText: "שלום אני בודק עכשיו",
            hebrewAvgProb: 0.9942
        )
        let dualEn = AudioTranscriptionSupport.resolveDualParakeetLanguage(
            englishText: "Hello I am testing dictation right now",
            englishAvgProb: 0.9417,
            englishNLConfidence: 0.99,
            hebrewText: "הלא אני טועה את אנגלית",
            hebrewAvgProb: 0.6943
        )
        suite.expect(dualHe.languageCode == "he" && dualHe.confidence >= 0.9
               && dualEn.languageCode == "en" && dualEn.confidence >= 0.9,
               "dual-Parakeet language resolver separates Hebrew and English clips decisively without Whisper")
        let byteFallbackDecoded = AudioTranscriptionSupport.cleanDetokenizedText(["\u{2581}<0xD7><0xA9>", "לום"])
        let previewTail = AudioTranscriptionSupport.livePreviewSnippet(from: "שלום אני בודק עכשיו את ההכתבה המהירה בעברית על המחשב שלי היום", maxCharacters: 28)
        suite.expect(byteFallbackDecoded == "שלום"
               && previewTail.hasPrefix("…")
               && previewTail.count <= 28,
               "SentencePiece UTF-8 byte-fallback tokens decode cleanly and live preview snippets clamp to a compact tail")

        // Hold-to-talk dictation trigger mode & Carbon hotkey release support.
        let hotkeySource = (try? String(contentsOfFile: "Sources/Vorssaint/Services/QuickTools/QuickToolHotkey.swift", encoding: .utf8)) ?? ""
        suite.expect(Defaults.registeredDefaults[DefaultsKey.audioTranscriptionDictationMode] as? String == DictationTriggerMode.toggle.rawValue
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.audioTranscriptionDictationMode)
               && hotkeySource.contains("kEventHotKeyReleased")
               && hotkeySource.contains("onRelease"),
               "hold-to-talk dictation trigger mode and hotkey key-up dispatch are registered")

        // Meeting Recorder one-click summary access.
        let meetingPanelSource = (try? String(contentsOfFile: "Sources/Vorssaint/UI/MenuPanel/PanelMeetingRecorderView.swift", encoding: .utf8)) ?? ""
        suite.expect(meetingPanelSource.contains("service.summaryURL(for: item)")
               && meetingPanelSource.contains("service.openSummary(item)"),
               "Meeting Recorder panel rows expose one-click summary opening when a summary exists")

        // Local CLI subscription summary providers & update management.
        suite.expect(Defaults.registeredDefaults[DefaultsKey.audioTranscriptionSummaryProvider] as? String == SummaryInferenceProvider.auto.rawValue
               && Defaults.registeredDefaults[DefaultsKey.audioTranscriptionSummaryProviderUpdateChecks] as? Bool == true
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.audioTranscriptionSummaryProvider)
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.audioTranscriptionSummaryModel),
               "summary inference provider defaults are registered and included in settings backup")
        suite.expect(SummaryProviderSupport.parseSemanticVersion(from: "2.1.332 (Claude Code)") == "2.1.332"
               && SummaryProviderSupport.parseSemanticVersion(from: "codex-cli 0.172.0") == "0.172.0"
               && SummaryProviderSupport.isVersion("2.2.0", newerThan: "2.1.332")
               && !SummaryProviderSupport.isVersion("2.1.332", newerThan: "2.1.332"),
               "summary provider semantic version parsing and update comparisons work accurately")
        suite.expect(SummaryProviderSupport.detectInstallMethod(provider: .claude, executablePath: "/Users/me/.local/bin/claude") == .claudeNative
               && SummaryProviderSupport.detectInstallMethod(provider: .gemini, executablePath: "/Users/me/.bun/bin/gemini") == .bun
               && SummaryProviderSupport.detectInstallMethod(provider: .ollama, executablePath: "/opt/homebrew/bin/ollama") == .homebrew,
               "summary provider install method detection picks the matching updater per binary path")
        let claudeUpdate = SummaryProviderSupport.updateCommand(for: .claude, executablePath: "/Users/me/.local/bin/claude")
        let geminiUpdate = SummaryProviderSupport.updateCommand(for: .gemini, executablePath: "/Users/me/.bun/bin/gemini") { tool in
            tool == "bun" ? "/Users/me/.bun/bin/bun" : nil
        }
        suite.expect(claudeUpdate?.arguments == ["update"]
               && geminiUpdate?.arguments == ["add", "-g", "@google/gemini-cli@latest"],
               "summary provider update commands match native and package-manager installs")
        let claudeSummary = SummaryProviderSupport.summaryCommand(for: .claude, executablePath: "/usr/local/bin/claude", model: "sonnet", transcript: "Hello", instructions: "Summarize")
        let codexSummary = SummaryProviderSupport.summaryCommand(for: .codex, executablePath: "/usr/local/bin/codex", model: "gpt-5.4-mini", transcript: "Hello", instructions: "Summarize", codexOutputFile: "/tmp/out.txt")
        let geminiSummary = SummaryProviderSupport.summaryCommand(for: .gemini, executablePath: "/usr/local/bin/gemini", model: "gemini-2.5-flash", transcript: "Hello", instructions: "Summarize")
        suite.expect(claudeSummary?.arguments.contains("--no-session-persistence") == true
               && claudeSummary?.arguments.contains("--tools") == true
               && codexSummary?.arguments.contains("--ephemeral") == true
               && codexSummary?.arguments.contains("-o") == true
               && geminiSummary?.arguments.contains("-p") == true,
               "headless summary CLI commands disable persistence/tools and pass transcripts via stdin")
        suite.expect(SummaryProviderSupport.autoResolutionOrder(ollamaReady: true) == [.ollama, .appleIntelligence]
               && SummaryProviderSupport.autoResolutionOrder(ollamaReady: false) == [.appleIntelligence]
               && SummaryInferenceProvider.auto.isOnDevice
               && SummaryInferenceProvider.ollama.isOnDevice
               && SummaryInferenceProvider.appleIntelligence.isOnDevice
               && !SummaryInferenceProvider.claude.isOnDevice
               && !SummaryInferenceProvider.codex.isOnDevice
               && !SummaryInferenceProvider.gemini.isOnDevice,
               "auto summary provider stays strictly local on Mac and requires explicit selection before sending text to cloud CLIs")
        let ollamaJSON = #"{"models":[{"name":"qwen2.5:7b"},{"name":"gemma3:4b"}]}"#.data(using: .utf8)!
        suite.expect(SummaryProviderSupport.parseOllamaModels(data: ollamaJSON).map(\.id) == ["gemma3:4b", "qwen2.5:7b"],
               "Ollama tag parser returns sorted local model options")
        let npmJSON = #"{"name":"@openai/codex","version":"0.175.0"}"#.data(using: .utf8)!
        suite.expect(SummaryProviderSupport.parseNpmLatestVersion(data: npmJSON) == "0.175.0",
               "npm latest registry parser extracts CLI update version cleanly")

        // Dictation start gate: releasing hold-to-talk, disabling dictation, or deleting model cancels pending capture.
        var gate = AudioTranscriptionSupport.DictationStartGate()
        let holdToken = gate.beginRequest(holdToTalk: true, fromHotkey: true)
        suite.expect(gate.shouldBeginCapture(token: holdToken, featureAvailable: true, dictationEnabled: true, modelReady: true, alreadyDictating: false),
               "pending hold-to-talk request may start while key is held and feature/model are ready")
        gate.noteHoldReleased()
        suite.expect(!gate.shouldBeginCapture(token: holdToken, featureAvailable: true, dictationEnabled: true, modelReady: true, alreadyDictating: false),
               "releasing hold-to-talk during download or permission prompt cancels pending mic start")
        let toggleToken = gate.beginRequest(holdToTalk: false, fromHotkey: true)
        suite.expect(!gate.shouldBeginCapture(token: toggleToken, featureAvailable: false, dictationEnabled: true, modelReady: true, alreadyDictating: false)
               && !gate.shouldBeginCapture(token: toggleToken, featureAvailable: true, dictationEnabled: false, modelReady: true, alreadyDictating: false)
               && !gate.shouldBeginCapture(token: toggleToken, featureAvailable: true, dictationEnabled: true, modelReady: false, alreadyDictating: false),
               "pending dictation capture rechecks feature availability, enablement, and installed model before opening mic")

        // Smart (tap-or-hold), Toggle, and Hold-to-talk dictation trigger resolver.
        var resolver = AudioTranscriptionSupport.DictationTriggerResolver()
        suite.expect(resolver.handlePress(mode: .auto, isDictating: false, now: 10.0) == .start(holdToTalk: false)
               && resolver.handleRelease(mode: .auto, isDictating: true, wasPendingHold: false, now: 10.12) == .keepListening
               && resolver.handlePress(mode: .auto, isDictating: true, now: 12.0) == .stop
               && resolver.handleRelease(mode: .auto, isDictating: false, wasPendingHold: false, now: 12.08) == .keepListening,
               "smart auto dictation mode treats a quick tap as toggle on/off")
        suite.expect(resolver.handlePress(mode: .auto, isDictating: false, now: 20.0) == .start(holdToTalk: false)
               && resolver.handleRelease(mode: .auto, isDictating: true, wasPendingHold: false, now: 20.45) == .stop
               && resolver.handlePress(mode: .auto, isDictating: false, now: 30.0) == .start(holdToTalk: false)
               && resolver.handleRelease(mode: .auto, isDictating: false, wasPendingHold: false, now: 30.40) == .cancelPending,
               "smart auto dictation mode treats holding past the threshold as push-to-talk")
        suite.expect(resolver.handlePress(mode: .holdToTalk, isDictating: false, now: 40.0) == .start(holdToTalk: true)
               && resolver.handlePress(mode: .holdToTalk, isDictating: true, now: 40.1) == .ignore
               && resolver.handleRelease(mode: .holdToTalk, isDictating: true, wasPendingHold: false, now: 40.15) == .stop
               && resolver.handlePress(mode: .toggle, isDictating: false, now: 50.0) == .start(holdToTalk: false)
               && resolver.handleRelease(mode: .toggle, isDictating: true, wasPendingHold: false, now: 51.0) == .keepListening
               && resolver.handlePress(mode: .toggle, isDictating: true, now: 52.0) == .stop,
               "explicit hold-to-talk and toggle trigger modes resolve presses and releases deterministically")

        // Cursor-following dictation indicator geometry, waveform bars, and preference default.
        let screenRect = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let pillSize = CGSize(width: 120, height: 34)
        let normalOrigin = AudioTranscriptionSupport.dictationCursorPillOrigin(
            pointer: CGPoint(x: 500, y: 500),
            panelSize: pillSize,
            visibleFrame: screenRect
        )
        let bottomEdgeOrigin = AudioTranscriptionSupport.dictationCursorPillOrigin(
            pointer: CGPoint(x: 500, y: 20),
            panelSize: pillSize,
            visibleFrame: screenRect
        )
        let rightEdgeOrigin = AudioTranscriptionSupport.dictationCursorPillOrigin(
            pointer: CGPoint(x: 1420, y: 500),
            panelSize: pillSize,
            visibleFrame: screenRect
        )
        suite.expect(normalOrigin.x > 500 && normalOrigin.y < 500
               && bottomEdgeOrigin.y > 20
               && rightEdgeOrigin.x + pillSize.width <= screenRect.maxX - 8
               && rightEdgeOrigin.x < 1420,
               "cursor-following dictation pill stays beside the pointer and flips away from screen edges")

        let silentBars = AudioTranscriptionSupport.dictationWaveformBarHeights(level: 0.0, phase: 0.4, barCount: 7)
        let loudBars = AudioTranscriptionSupport.dictationWaveformBarHeights(level: 0.9, phase: 0.4, barCount: 7)
        suite.expect(silentBars.count == 7 && loudBars.count == 7
               && silentBars.allSatisfy { $0 >= 0.18 && $0 <= 1.0 }
               && loudBars.allSatisfy { $0 >= 0.18 && $0 <= 1.0 }
               && (loudBars.max() ?? 0) > (silentBars.max() ?? 0),
               "dictation waveform bars stay bounded and rise visibly with microphone input")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.audioTranscriptionDictationCursorIndicator] as? Bool == true
               && SettingsBackupSupport.exportKeys().contains(DefaultsKey.audioTranscriptionDictationCursorIndicator),
               "cursor-following dictation indicator defaults on and exports in settings backups")

        // Focus-bound dictation delivery: never pastes if focus moved to another app/field
        // or if the original or current focused UI element could not be identified.
        suite.expect(AudioTranscriptionSupport.shouldInsertAtFocus(axTrusted: true, capturedAppPID: 42, currentAppPID: 42, hasCapturedElement: true, hasCurrentElement: true, elementsEqual: true)
               && !AudioTranscriptionSupport.shouldInsertAtFocus(axTrusted: true, capturedAppPID: 42, currentAppPID: 99, hasCapturedElement: true, hasCurrentElement: true, elementsEqual: true)
               && !AudioTranscriptionSupport.shouldInsertAtFocus(axTrusted: true, capturedAppPID: 42, currentAppPID: 42, hasCapturedElement: true, hasCurrentElement: true, elementsEqual: false)
               && !AudioTranscriptionSupport.shouldInsertAtFocus(axTrusted: true, capturedAppPID: 42, currentAppPID: 42, hasCapturedElement: false, hasCurrentElement: true, elementsEqual: true)
               && !AudioTranscriptionSupport.shouldInsertAtFocus(axTrusted: true, capturedAppPID: 42, currentAppPID: 42, hasCapturedElement: false, hasCurrentElement: false, elementsEqual: true)
               && !AudioTranscriptionSupport.shouldInsertAtFocus(axTrusted: true, capturedAppPID: 42, currentAppPID: 42, hasCapturedElement: true, hasCurrentElement: false, elementsEqual: true)
               && !AudioTranscriptionSupport.shouldInsertAtFocus(axTrusted: false, capturedAppPID: 42, currentAppPID: 42, hasCapturedElement: true, hasCurrentElement: true, elementsEqual: true),
               "dictation only pastes when Accessibility is granted and both the app and confirmed focused field still match")

        // Non-overwriting automatic saves & latest sibling lookup.
        let saveTestDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-autosave-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: saveTestDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: saveTestDir) }
        let preferredTranscript = saveTestDir.appendingPathComponent("call-transcript.txt")
        let firstSaved = AudioTranscriptionSupport.writeAutomaticTextFile("first version", preferredURL: preferredTranscript)
        let secondSaved = AudioTranscriptionSupport.writeAutomaticTextFile("second version", preferredURL: preferredTranscript)
        let firstContents = firstSaved.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        let secondContents = secondSaved.flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        let latestFound = AudioTranscriptionSupport.latestOutputFileURL(
            baseStem: "call-transcript",
            extension: "txt",
            in: saveTestDir,
            fileNames: ["call-transcript.txt", "call-transcript-2.txt"]
        )
        suite.expect(firstSaved == preferredTranscript
               && secondSaved?.lastPathComponent == "call-transcript-2.txt"
               && firstContents == "first version"
               && secondContents == "second version"
               && latestFound?.lastPathComponent == "call-transcript-2.txt",
               "automatic transcript and summary saves never overwrite existing files and resolve the latest sibling")

        // Streaming bounded audio decoder check.
        let parakeetSource = (try? String(contentsOfFile: "Sources/Vorssaint/Services/Transcription/ParakeetCoreMLTranscriber.swift", encoding: .utf8)) ?? ""
        suite.expect(parakeetSource.contains("Streaming16kMonoReader")
               && parakeetSource.contains("runStreamingSlidingWindows")
               && !parakeetSource.contains("output.reserveCapacity(max(0, expected))"),
               "long audio imports stream through bounded windows with cancellation checks instead of buffering whole tracks")

        for lang in AppLanguage.allCases {
            let ts = FeatureStrings.audioTranscription(lang)
            let extras = FeatureStrings.audioTranscriptionExtras(lang)
            let models = FeatureStrings.transcriptionModels(lang)
            let providers = FeatureStrings.summaryProviders(lang)
            let overlay = FeatureStrings.dictationOverlay(lang)
            suite.expect(!ts.title.isEmpty && !ts.hubDescription.isEmpty
                   && !ts.dropTitle.isEmpty && !ts.autoTranscribeToggle.isEmpty
                   && !ts.downloadModelButton.isEmpty
                   && !extras.summaryToggle.isEmpty && !extras.summaryPromptLabel.isEmpty
                   && !extras.dictationToggle.isEmpty && !extras.startDictationButton.isEmpty
                   && !models.modelAuto.isEmpty && !models.ivritModelTitle.isEmpty
                   && !providers.dictationModeHold.isEmpty && !providers.summaryProviderClaude.isEmpty && !providers.openSummaryTooltip.isEmpty
                   && !overlay.dictationModeAuto.isEmpty && !overlay.cursorIndicatorToggle.isEmpty
                   && !overlay.pillTranscribing.isEmpty && !overlay.pillInserted.isEmpty,
                   "audio transcription, extras, model, summary provider, and dictation overlay strings are populated in \(lang)")
        }

        // MARK: Port manager row numbers

        // An integer interpolated into Text("…") is formatted for the locale, so
        // port 5173 read "5,173" in English and "5.173" in Portuguese.
        for path in ["Sources/Vorssaint/UI/PortManager/PortManagerView.swift",
                     "Sources/Vorssaint/UI/MenuPanel/PanelPortManagerView.swift"] {
            let rowSource = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            suite.expect(rowSource.contains("Text(String(entry.port))")
                   && !rowSource.contains("\\(entry.port)") && !rowSource.contains("\\(entry.pid)"),
                   "\(path) shows ports and PIDs without a thousands separator")
        }

        // MARK: Text snippets engine (issue #201)

        suite.expect(TextSnippetSupport.alertSoundNames(from: ["Tink.aiff", "Basso.aiff"])
                == ["Basso", "Tink"],
               "directory entries become sorted sound names without their extension")
        suite.expect(TextSnippetSupport.alertSoundNames(from: ["Glass.AIFF"]) == ["Glass"],
               "an uppercase extension is still recognized")
        suite.expect(!TextSnippetSupport.alertSoundNames(from: ["Readme.txt", "Sub.caf"]).isEmpty,
               "a listing with no aiff falls back rather than emptying the picker")
        suite.expect(TextSnippetSupport.alertSoundNames(from: ["Readme.txt"])
                == TextSnippetSupport.fallbackAlertSoundNames,
               "an unreadable or foreign sounds directory falls back to the known names")
        suite.expect(TextSnippetSupport.alertSoundNames(from: [])
                == TextSnippetSupport.fallbackAlertSoundNames,
               "an empty directory falls back to the known names")

        suite.expect(TextSnippetSupport.resolvedSoundName(stored: "Tink", available: ["Basso", "Tink"])
                == "Tink", "a stored sound the system still offers is kept")
        suite.expect(TextSnippetSupport.resolvedSoundName(stored: "Gone", available: ["Basso", "Tink"])
                == "Tink",
               "a stored sound this Mac no longer has falls back to the default instead of going silent")
        suite.expect(TextSnippetSupport.resolvedSoundName(stored: nil, available: ["Basso", "Tink"])
                == "Tink", "no stored sound uses the default")
        suite.expect(TextSnippetSupport.resolvedSoundName(stored: "Gone", available: ["Basso"])
                == "Basso",
               "with neither the stored sound nor the default present, the first offered one is used")
        suite.expect(TextSnippetSupport.resolvedSoundName(stored: "Gone", available: []) == nil,
               "nothing to play resolves to nothing rather than a name that cannot load")

        suite.expect(Defaults.registeredDefaults[DefaultsKey.snippetSoundEnabled] as? Bool == false,
               "sound on expansion stays off until asked for")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.snippetSoundName] as? String
                == Defaults.defaultSnippetSoundName,
               "the registered default is the shared constant, not a second copy of the name")
        suite.expect(TextSnippetSupport.fallbackAlertSoundNames.contains(Defaults.defaultSnippetSoundName),
               "the default sound is one the fallback list offers")
        suite.expect(FileManager.default.fileExists(
                atPath: TextSnippetSupport.soundFileURL(for: Defaults.defaultSnippetSoundName).path),
               "the default sound is played from the file macOS ships for it")
        suite.expect(Set(TextSnippetSupport.fallbackAlertSoundNames).count
                == TextSnippetSupport.fallbackAlertSoundNames.count,
               "no duplicate names in the fallback list")

        suite.expect(AlertSoundStrings.displayName(for: "Tink", language: .enUS) == "Boop",
               "macOS has shown Tink as Boop in Sound settings since Big Sur")
        suite.expect(AlertSoundStrings.displayName(for: "Ping", language: .enUS) == "Sonar",
               "macOS has shown Ping as Sonar in Sound settings since Big Sur")
        suite.expect(AlertSoundStrings.displayName(for: "Tink", language: .fr) == "Boop",
               "a supported language other than English gets its own translated name")
        suite.expect(AlertSoundStrings.displayName(for: "Ping", language: .ru) == "Сонар",
               "a supported language other than English gets its own translated name")
        suite.expect(AlertSoundStrings.displayName(for: "Tink", language: .ja) == "Boop",
               "Apple's own table keeps the English display name for Japanese, Korean and Chinese")
        suite.expect(AlertSoundStrings.displayName(for: "Custom", language: .enUS) == "Custom",
               "a name outside the table is shown unchanged rather than dropped")
        suite.expect(TextSnippetSupport.fallbackAlertSoundNames.allSatisfy {
                AlertSoundStrings.displayName(for: $0, language: .enUS) != $0
            }, "every shipped alert sound has a display name distinct from its file name")

        suite.expect(AlertSoundStrings.sortedNames(TextSnippetSupport.fallbackAlertSoundNames,
                                                   language: .enUS)
                == ["Tink", "Blow", "Pop", "Glass", "Funk", "Hero", "Frog",
                    "Basso", "Bottle", "Purr", "Morse", "Ping", "Sosumi", "Submarine"],
               "the picker orders by what each name shows (Boop, Breeze, Bubble, ...), not by the file name")
        suite.expect(AlertSoundStrings.sortedNames(["Basso", "Tink"], language: .enUS).first
                == "Tink", "Boop sorts before Mezzo even though the file name Basso sorts before Tink")
        suite.expect(Set(AlertSoundStrings.sortedNames(TextSnippetSupport.fallbackAlertSoundNames,
                                                      language: .enUS))
                == Set(TextSnippetSupport.fallbackAlertSoundNames),
               "sorting only reorders the list, it never drops or adds a name")

        suite.expect(TextSnippetSupport.sanitizedTrigger("  ;e mail\n") == ";email", "triggers lose whitespace")
        suite.expect(TextSnippetSupport.bufferAppending(String(repeating: "a", count: 64), typed: "b").count
                == TextSnippetSupport.bufferLimit,
               "the buffer stays capped")
        suite.expect(TextSnippetSupport.bufferAppending("abc", typed: "d") == "abcd", "the buffer appends typing")

        let email = TextSnippet(name: "Email", trigger: ";email", replacement: "me@x.com",
                                expansion: .afterDelimiter, enabled: true)
        let email2 = TextSnippet(name: "Email 2", trigger: ";email2", replacement: "us@x.com",
                                 expansion: .afterDelimiter, enabled: true)
        let dateSnippet = TextSnippet(name: "Now", trigger: ";;dt", replacement: "{{datetime}}",
                                      expansion: .immediate, enabled: true)
        let disabledSnippet = TextSnippet(name: "Off", trigger: ";off", replacement: "x",
                                          expansion: .afterDelimiter, enabled: false)

        suite.expect(TextSnippetSupport.match(buffer: "hello ;email", expansion: .afterDelimiter,
                                        snippets: [email, email2, disabledSnippet]) == email,
               "a completed trigger matches at the buffer's end")
        suite.expect(TextSnippetSupport.match(buffer: "x ;email2", expansion: .afterDelimiter,
                                        snippets: [email, email2]) == email2,
               "the longest trigger wins")
        suite.expect(TextSnippetSupport.match(buffer: ";emai", expansion: .afterDelimiter,
                                        snippets: [email]) == nil,
               "a half-typed trigger stays quiet")
        suite.expect(TextSnippetSupport.match(buffer: "abc ;off", expansion: .afterDelimiter,
                                        snippets: [disabledSnippet]) == nil,
               "disabled snippets never fire")
        suite.expect(TextSnippetSupport.match(buffer: "a;;dt", expansion: .afterDelimiter,
                                        snippets: [dateSnippet]) == nil,
               "modes do not cross: immediate snippets ignore the delimiter path")
        suite.expect(TextSnippetSupport.match(buffer: "a;;dt", expansion: .immediate,
                                        snippets: [dateSnippet]) == dateSnippet,
               "immediate snippets fire the moment the trigger completes")

        let fixedDate = Date(timeIntervalSince1970: 1_752_000_000)
        let expandedText = TextSnippetSupport.expand("Report on {{date}} at {{time}}.",
                                                     date: fixedDate, clipboard: nil,
                                                     locale: Locale(identifier: "en_US"))
        suite.expect(expandedText.contains("2025") && !expandedText.contains("{{date}}")
                && !expandedText.contains("{{time}}"),
               "date and time variables expand")
        suite.expect(TextSnippetSupport.expand("clip: {{clipboard}}", date: fixedDate, clipboard: "X")
                == "clip: X",
               "the clipboard variable expands to the copied text")
        suite.expect(TextSnippetSupport.expand("clip: {{clipboard}}", date: fixedDate, clipboard: nil)
                == "clip: ",
               "a missing clipboard expands to nothing")
        suite.expect(TextSnippetSupport.expand("keep {{unknown}}", date: fixedDate, clipboard: nil)
                == "keep {{unknown}}",
               "unknown variables stay visible")
        suite.expect(TextSnippetSupport.expand("plain", date: fixedDate, clipboard: nil) == "plain",
               "text without variables passes through untouched")

        // Only a replacement that names the clipboard pays for reading it: the
        // pasteboard can hang on content nobody renders any more, and that read
        // sits on the keystroke path (issue #887).
        suite.expect(TextSnippetSupport.needsClipboard("clip: {{clipboard}}"),
               "a replacement naming the clipboard needs it read")
        suite.expect(!TextSnippetSupport.needsClipboard("Report on {{date}} at {{time}}."),
               "a replacement with only date variables never reads the clipboard")
        suite.expect(!TextSnippetSupport.needsClipboard("plain"),
               "a replacement without variables never reads the clipboard")
        suite.expect(!TextSnippetSupport.needsClipboard("keep {{unknown}}"),
               "an unknown variable is not the clipboard one")
        suite.expect(TextSnippetSupport.requiresPaste("first\nsecond")
               && TextSnippetSupport.requiresPaste("first\rsecond")
               && !TextSnippetSupport.requiresPaste("one line"),
               "multi-line snippets use paste while single-line snippets keep typed injection")
        suite.expect(TextSnippetSupport.pastePayload(text: "first\nsecond", trailingText: "\r")
                == "first\nsecond\n"
               && TextSnippetSupport.pastePayload(text: "first\nsecond", trailingText: " ")
                == "first\nsecond ",
               "multi-line snippets keep their delimiter in the same ordered paste")

        // A browser's address bar completes "gitgra" to "gitgra[ph]" with the
        // added part selected, and the first backspace only removes that
        // selection (issue #1377). `before` stands in for the field's text
        // right before the selection, and `asked` records each range it is
        // asked for.
        var asked: [NSRange] = []
        func deletes(_ count: Int, typed: String, _ selection: (range: NSRange, textLength: Int)?,
                     before: String? = nil) -> Int {
            asked = []
            return TextSnippetSupport.triggerDeleteCount(count, typed: typed, focusedSelection: selection) {
                asked.append($0)
                return before
            }
        }
        suite.expect(deletes(6, typed: "gitgra", (NSRange(location: 6, length: 2), 8), before: "gitgra") == 7
               && asked == [NSRange(location: 0, length: 6)],
               "an inline completion after the trigger takes one more backspace")
        suite.expect(deletes(6, typed: "gitgra", (NSRange(location: 16, length: 2), 18), before: "gitgra") == 7
               && asked == [NSRange(location: 10, length: 6)],
               "the completion counts with text typed before the trigger")
        suite.expect(deletes(6, typed: "gitgra", (NSRange(location: 6, length: 2), 8), before: "GitGra") == 7,
               "the text before the completion matches the typed trigger in any case")
        suite.expect(deletes(6, typed: "gitgra", (NSRange(location: 6, length: 2), 8), before: "search") == 6,
               "a selection after other text than the typed trigger is not its completion")
        suite.expect(deletes(6, typed: "gitgra", (NSRange(location: 6, length: 2), 8)) == 6,
               "a field that does not give the text before its selection, or not in time, keeps the count")
        suite.expect(deletes(6, typed: "gitgra", nil) == 6 && asked.isEmpty,
               "a field with nothing selected, or that does not say, keeps the count")
        suite.expect(deletes(6, typed: "gitgra", (NSRange(location: 6, length: 0), 6), before: "gitgra") == 6
               && asked.isEmpty,
               "a bare caret is not a selection")
        suite.expect(deletes(4, typed: "gitg", (NSRange(location: 6, length: 4), 31), before: "gitg") == 4
               && asked.isEmpty,
               "a selection short of the end, like a terminal's scrollback, is not where the backspaces land")
        suite.expect(deletes(6, typed: "gitgra", (NSRange(location: 0, length: 8), 8), before: "gitgra") == 6
               && asked.isEmpty,
               "a selection over the trigger itself is not a completion of it")
        // An emoji is one character but two UTF-16 units, the units
        // Accessibility gives the selection in.
        suite.expect(deletes(2, typed: ";👍", (NSRange(location: 3, length: 2), 5), before: ";👍") == 3
               && asked == [NSRange(location: 0, length: 3)],
               "the trigger is measured in UTF-16 units before its completion")
        suite.expect(deletes(2, typed: ";👍", (NSRange(location: 2, length: 2), 4), before: ";👍") == 2
               && asked.isEmpty,
               "a selection that starts inside the trigger's UTF-16 units is not a completion of it")
        suite.expect(deletes(0, typed: "", (NSRange(location: 6, length: 2), 8), before: "") == 0
               && asked.isEmpty,
               "an insertion with no trigger to clear never deletes")
        suite.expect(deletes(6, typed: "", (NSRange(location: 0, length: 8), 8), before: "") == 6
               && asked.isEmpty,
               "backspaces without the typed trigger never take a selection for its completion")
        // The text that check measures, as the buffer typed it.
        suite.expect(TextSnippetSupport.typedTrigger("gitgra", buffer: "xgitgra", swallowed: "a") == "gitgr",
               "an immediate trigger's backspaces clear it without the key that completed it")
        suite.expect(TextSnippetSupport.typedTrigger(";test", buffer: "x;test") == ";test",
               "an after-delimiter trigger's backspaces clear all of it")
        suite.expect(TextSnippetSupport.typedTrigger("GitGra", buffer: "gitgra", swallowed: "a") == "gitgr",
               "a trigger that ignores case comes back as typed, not as stored")
        suite.expect(Array(TextSnippetSupport.typedTrigger("cafe\u{301}", buffer: "caf\u{e9}").utf16)
                == Array("caf\u{e9}".utf16),
               "a trigger stored decomposed is measured in the UTF-16 units it was typed in")
        // What each typing path hands the expansion, decided together.
        let graph = TextSnippet(name: "Graph", trigger: "gitgrav", replacement: "git log --graph",
                                expansion: .immediate, enabled: true)
        let immediate = TextSnippetSupport.expansionMatch(buffer: "xgitgrav", expansion: .immediate,
                                                          snippets: [graph], swallowed: "v")
        suite.expect(immediate?.snippet == graph && immediate?.deleteCount == 6
                && immediate?.typedTrigger == "gitgra",
               "an immediate trigger clears, and is checked as, what reached the field before its last key")
        let delimited = TextSnippetSupport.expansionMatch(buffer: "x ;email", expansion: .afterDelimiter,
                                                          snippets: [email], swallowed: "")
        suite.expect(delimited?.snippet == email && delimited?.deleteCount == 6
                && delimited?.typedTrigger == ";email",
               "an after-delimiter trigger clears, and is checked as, all of it")
        suite.expect(TextSnippetSupport.expansionMatch(buffer: "x ;emai", expansion: .afterDelimiter,
                                                       snippets: [email], swallowed: "") == nil,
               "a half-typed trigger hands nothing to expand")
        // The service hands each typing path its own swallowed key: none
        // after a delimiter, the key that completed an immediate trigger.
        let snippetServiceCode = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/Snippets/TextSnippetService.swift",
            encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: " ")
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        suite.expect(snippetServiceCode.contains(
                "expansion: .afterDelimiter, snippets: delimiterSnippets, swallowed: \"\")")
                && snippetServiceCode.contains(
                "expansion: .immediate, snippets: immediateSnippets, swallowed: typed)"),
               "each typing path hands the match that sets its backspaces the key it swallowed")

        // Custom date patterns after a colon (issue #348)
        let enUS = Locale(identifier: "en_US")
        suite.expect(TextSnippetSupport.expand("{{date:yyyy-MM-dd}}", date: fixedDate, clipboard: nil,
                                         locale: enUS).hasPrefix("2025-07-0"),
               "a pattern after the colon formats the date")
        suite.expect(TextSnippetSupport.expand("{{time:HH:mm}}", date: fixedDate, clipboard: nil,
                                         locale: enUS)
                .range(of: "^[0-9]{2}:[0-9]{2}$", options: .regularExpression) != nil,
               "colons inside the pattern belong to the pattern")
        suite.expect(TextSnippetSupport.expand("{{datetime:yyyy}}", date: fixedDate, clipboard: nil,
                                         locale: enUS) == "2025",
               "every date variable takes a pattern")
        suite.expect(TextSnippetSupport.expand("{{date:MMMM}}", date: fixedDate, clipboard: nil,
                                         locale: Locale(identifier: "pt_BR")).lowercased() == "julho",
               "month and weekday names follow the locale")
        suite.expect(TextSnippetSupport.expand("on {{date}} ({{date:yyyy}})", date: fixedDate,
                                         clipboard: nil, locale: enUS).contains("(2025)"),
               "plain and formatted variables coexist")
        suite.expect(TextSnippetSupport.expand("{{date:}}", date: fixedDate, clipboard: nil) == "{{date:}}",
               "an empty pattern stays visible like any typo")
        suite.expect(TextSnippetSupport.expand("{{foo:yyyy}}", date: fixedDate, clipboard: nil)
                == "{{foo:yyyy}}",
               "unknown tags with a colon stay visible")
        suite.expect(TextSnippetSupport.expand("{{date:yyyy", date: fixedDate, clipboard: nil)
                == "{{date:yyyy",
               "an unclosed tag passes through untouched")
        suite.expect(TextSnippetSupport.expand("clip: {{clipboard}}", date: fixedDate,
                                         clipboard: "{{date:yyyy}}") == "clip: {{date:yyyy}}",
               "pasted clipboard text is never re-expanded")

        // Timezone-qualified date variables
        var tzTestCalendar = Calendar(identifier: .gregorian)
        tzTestCalendar.timeZone = TimeZone(identifier: "UTC")!
        let zonedDate = tzTestCalendar.date(from: DateComponents(year: 2025, month: 7, day: 1,
                                                                 hour: 12, minute: 30, second: 15))!
        suite.expect(TextSnippetSupport.expand("{{datetime-tz(UTC):yyyy-MM-dd'T'HH:mm:ss}}",
                                         date: zonedDate, clipboard: nil, locale: enUS)
                == "2025-07-01T12:30:15",
               "a UTC-tagged datetime token formats in UTC regardless of the device's zone")
        suite.expect(TextSnippetSupport.expand("{{date-tz(UTC):yyyy-MM-dd}}",
                                         date: zonedDate, clipboard: nil, locale: enUS) == "2025-07-01",
               "a UTC-tagged date token formats in UTC")
        suite.expect(TextSnippetSupport.expand("{{time-tz(UTC):HH:mm:ss}}",
                                         date: zonedDate, clipboard: nil, locale: enUS) == "12:30:15",
               "a UTC-tagged time token formats in UTC")
        suite.expect(TextSnippetSupport.expand("{{datetime-tz(Asia/Tokyo):yyyy-MM-dd HH:mm}}",
                                         date: zonedDate, clipboard: nil, locale: enUS)
                == "2025-07-01 21:30",
               "a token tagged with a specific zone shifts the clock by that zone's offset")
        // Asserted against a fixed non-UTC zone rather than the device's:
        // CI runners are UTC, where a leak and no leak look identical.
        suite.expect(TextSnippetSupport.expand("{{time-tz(Asia/Tokyo):HH:mm}} then {{time-tz(UTC):HH:mm}}",
                                         date: zonedDate, clipboard: nil, locale: enUS)
                == "21:30 then 12:30",
               "a time zone on one token does not leak into a later token with its own")
        // The likelier leak: one shared DateFormatter has to be reset back
        // to the device zone for a plain token following a zoned one.
        // Compared against the plain token's own output so it holds on
        // CI's UTC runners as well as a machine in any other zone.
        suite.expect(TextSnippetSupport.expand("{{time-tz(Asia/Tokyo):HH:mm}}|{{time:HH:mm}}",
                                         date: zonedDate, clipboard: nil, locale: enUS)
                == "21:30|" + TextSnippetSupport.expand("{{time:HH:mm}}", date: zonedDate,
                                                        clipboard: nil, locale: enUS),
               "a zoned token does not leak into a later plain one")
        suite.expect(TextSnippetSupport.expand("{{datetime-tz(Not/ARealZone):yyyy-MM-dd HH:mm}}",
                                         date: zonedDate, clipboard: nil, locale: enUS)
                == "{{datetime-tz(Not/ARealZone):yyyy-MM-dd HH:mm}}",
               "an unrecognized time zone stays a literal tag instead of quietly using the device zone")
        suite.expect(TextSnippetSupport.expand("{{datetime-tz(America/New York):yyyy-MM-dd HH:mm}}",
                                         date: zonedDate, clipboard: nil, locale: enUS)
                == "{{datetime-tz(America/New York):yyyy-MM-dd HH:mm}}",
               "a space where the identifier needs an underscore is visibly wrong, not silently local")

        // Date variable builder logic
        suite.expect(TextSnippetSupport.resolvedDatePattern(kind: .date, style: .iso8601,
                                                       customPattern: "", locale: enUS) == "yyyy-MM-dd",
               "ISO 8601 date style resolves to the fixed ISO date pattern")
        suite.expect(TextSnippetSupport.resolvedDatePattern(kind: .time, style: .iso8601,
                                                       customPattern: "", locale: enUS) == "HH:mm:ssXXX",
               "ISO 8601 time style resolves to the fixed ISO time pattern with an offset token")
        suite.expect(TextSnippetSupport.resolvedDatePattern(kind: .datetime, style: .iso8601,
                                                       customPattern: "", locale: enUS)
                == "yyyy-MM-dd'T'HH:mm:ssXXX",
               "ISO 8601 datetime style resolves to the fixed ISO datetime pattern")
        suite.expect(TextSnippetSupport.resolvedDatePattern(kind: .date, style: .custom,
                                                       customPattern: "dd/MM/yyyy", locale: enUS)
                == "dd/MM/yyyy",
               "custom style passes the raw pattern through untouched")
        suite.expect(!TextSnippetSupport.resolvedDatePattern(kind: .date, style: .medium,
                                                        customPattern: "", locale: enUS).isEmpty,
               "a system style resolves to some non-empty pattern (exact text is OS/locale dependent)")

        suite.expect(TextSnippetSupport.dateVariableText(kind: .date, style: .iso8601, customPattern: "",
                                                    timeZoneIdentifier: nil, locale: enUS)
                == "{{date:yyyy-MM-dd}}",
               "building a token with no timezone omits the -tz(...) suffix")
        suite.expect(TextSnippetSupport.dateVariableText(kind: .datetime, style: .iso8601, customPattern: "",
                                                    timeZoneIdentifier: "UTC", locale: enUS)
                == "{{datetime-tz(UTC):yyyy-MM-dd'T'HH:mm:ssXXX}}",
               "building a token with a timezone adds the -tz(...) suffix")
        suite.expect(TextSnippetSupport.dateVariableText(kind: .time, style: .custom, customPattern: "HH:mm",
                                                    timeZoneIdentifier: "Asia/Tokyo", locale: enUS)
                == "{{time-tz(Asia/Tokyo):HH:mm}}",
               "a custom pattern with a timezone builds the same tagged token shape")

        suite.expect(TextSnippetSupport.dateVariablePreview(kind: .datetime, style: .iso8601, customPattern: "",
                                                       timeZoneIdentifier: "UTC", date: zonedDate,
                                                       locale: enUS) == "2025-07-01T12:30:15Z",
               "the preview matches what expansion would produce for the same settings")
        suite.expect(TextSnippetSupport.dateVariablePreview(kind: .date, style: .custom, customPattern: "",
                                                       timeZoneIdentifier: nil, date: zonedDate,
                                                       locale: enUS).isEmpty,
               "an empty custom pattern previews as empty rather than crashing on an empty date format")

        // Date variable token detection
        let tokenSample = "Hi {{date:MMM d}} and {{datetime-tz(UTC):yyyy}} end"
        let insideDate = tokenSample.index(tokenSample.startIndex, offsetBy: 6)
        let detectedDate = TextSnippetSupport.dateToken(in: tokenSample, at: insideDate)
        suite.expect(detectedDate?.kind == .date && detectedDate?.pattern == "MMM d"
                && detectedDate?.timeZoneIdentifier == nil,
               "the cursor inside a plain date token detects its kind and pattern")

        let insideZoned = tokenSample.range(of: "UTC")!.lowerBound
        let detectedZoned = TextSnippetSupport.dateToken(in: tokenSample, at: insideZoned)
        suite.expect(detectedZoned?.kind == .datetime && detectedZoned?.pattern == "yyyy"
                && detectedZoned?.timeZoneIdentifier == "UTC",
               "the cursor inside a timezone-qualified token detects its kind, pattern and zone")

        suite.expect(TextSnippetSupport.dateToken(in: tokenSample, at: tokenSample.startIndex) == nil,
               "a cursor outside any tag detects nothing")

        // The detected range is what the editor later splices over, and it
        // reaches that splice as offsets so it cannot be read against a
        // string it was not measured from.
        suite.expect(detectedDate.map {
            String(tokenSample[TextSnippetSupport.selectionRange(in: tokenSample, offsets: $0.offsets)])
        } == "{{date:MMM d}}",
               "a detected token's offsets span exactly the token, braces included")
        suite.expect(detectedZoned.map {
            String(tokenSample[TextSnippetSupport.selectionRange(in: tokenSample, offsets: $0.offsets)])
        } == "{{datetime-tz(UTC):yyyy}}",
               "a timezone-qualified token's offsets span the whole tag")

        // The editor keeps the selection as offsets recorded when the
        // selection last moved, so an edit that shortened the text since
        // leaves them past the end. They must clamp, never trap.
        let selectionText = "abcdef"
        suite.expect(TextSnippetSupport.selectionRange(in: selectionText, offsets: 2..<4)
                == selectionText.index(selectionText.startIndex, offsetBy: 2)
                    ..< selectionText.index(selectionText.startIndex, offsetBy: 4),
               "an in-range selection maps to exactly those characters")
        suite.expect(TextSnippetSupport.selectionRange(in: selectionText, offsets: nil)
                == selectionText.endIndex..<selectionText.endIndex,
               "no tracked selection puts the caret at the end")
        suite.expect(TextSnippetSupport.selectionRange(in: "ab", offsets: 5..<9)
                == "ab".endIndex..<"ab".endIndex,
               "offsets left over from longer text clamp to the end instead of trapping")
        suite.expect(TextSnippetSupport.selectionRange(in: "abcd", offsets: 2..<99)
                == "abcd".index("abcd".startIndex, offsetBy: 2)..<"abcd".endIndex,
               "a selection running past the end clamps only its upper bound")
        suite.expect(TextSnippetSupport.selectionRange(in: "", offsets: 3..<7)
                == "".startIndex..<"".startIndex,
               "empty text clamps every offset to the start")
        suite.expect(TextSnippetSupport.selectionRange(in: "e\u{301}fg", offsets: 1..<2)
                == "e\u{301}fg".index("e\u{301}fg".startIndex, offsetBy: 1)
                    ..< "e\u{301}fg".index("e\u{301}fg".startIndex, offsetBy: 2),
               "offsets count characters, so a combining mark stays with its base")

        let unknownTagText = "see {{clipboard}} here"
        let insideUnknown = unknownTagText.index(unknownTagText.startIndex, offsetBy: 6)
        suite.expect(TextSnippetSupport.dateToken(in: unknownTagText, at: insideUnknown) == nil,
               "a cursor inside a non-date tag like clipboard detects nothing")

        let unclosedText = "start {{date:yyyy no close"
        let insideUnclosed = unclosedText.index(unclosedText.startIndex, offsetBy: 10)
        suite.expect(TextSnippetSupport.dateToken(in: unclosedText, at: insideUnclosed) == nil,
               "a cursor inside an unclosed tag detects nothing")

        suite.expect(TextSnippetSupport.dateToken(in: "", at: "".startIndex) == nil,
               "empty text detects nothing")

        let afterFirstTag = tokenSample.range(of: "{{date:MMM d}}")!.upperBound
        suite.expect(TextSnippetSupport.dateToken(in: tokenSample, at: afterFirstTag) == nil,
               "a cursor immediately after a token's closing braces is not inside that token")
        let beforeFirstTag = tokenSample.range(of: "{{date:MMM d}}")!.lowerBound
        suite.expect(TextSnippetSupport.dateToken(in: tokenSample, at: beforeFirstTag) == nil,
               "a cursor immediately before a token's opening braces is not inside that token")

        // Date variable builder support (timezone search and style matching)
        suite.expect(TextSnippetSupport.matchingDateStyle(pattern: "yyyy-MM-dd", kind: .date, locale: enUS) == .iso8601,
               "the ISO 8601 date pattern is recognized as that style")
        suite.expect(TextSnippetSupport.matchingDateStyle(pattern: "not a real pattern", kind: .date, locale: enUS) == .custom,
               "an unrecognized pattern falls back to Custom")

        suite.expect(TextSnippetSupport.matchingTimeZoneIdentifiers(for: "").isEmpty,
               "an empty query matches nothing")
        // Asserted as containment, not equality: the set of identifiers
        // comes from the OS timezone database, so a future release adding
        // another "New York" zone must not fail this.
        suite.expect(TextSnippetSupport.matchingTimeZoneIdentifiers(for: "new york").contains("America/New_York"),
               "a city name with a space matches the underscored identifier")
        // A broad query matches well over a hundred zones. The obvious
        // answer has to be reachable, and near the top: an alphabetical
        // list capped for the picker used to drop it entirely.
        let americaMatches = TextSnippetSupport.matchingTimeZoneIdentifiers(for: "america")
        suite.expect(americaMatches.contains("America/New_York"),
               "a broad region query still lists the major city zones")
        // "york" and the full identifier both narrow to a single match, so
        // neither can observe the ordering. "st" matches dozens, most of
        // which merely contain the letters, so only ranking puts a city
        // beginning with them at the head.
        suite.expect(TextSnippetSupport.matchingTimeZoneIdentifiers(for: "st").first?
                .split(separator: "/").last?.lowercased().hasPrefix("st") == true,
               "a city starting with the query outranks zones that merely contain it")
        suite.expect(TextSnippetSupport.matchingTimeZoneIdentifiers(for: "america/new_york").first
                == "America/New_York",
               "an exactly typed identifier resolves to itself")
        suite.expect(TextSnippetSupport.matchingTimeZoneIdentifiers(for: "xyz-nonsense").isEmpty,
               "a query matching nothing returns an empty list")

        suite.expect(TextSnippetSupport.resolvedTimeZoneIdentifier(for: "America/New_York") == "America/New_York",
               "a full identifier resolves to itself")
        suite.expect(TextSnippetSupport.resolvedTimeZoneIdentifier(for: "america/new york") == "America/New_York",
               "the full identifier resolves case- and separator-insensitively")
        suite.expect(TextSnippetSupport.resolvedTimeZoneIdentifier(for: "new york", matches: ["America/New_York"])
                == "America/New_York",
               "a city name that narrows the suggestion list to exactly one result resolves to it")
        suite.expect(TextSnippetSupport.resolvedTimeZoneIdentifier(
                for: "new", matches: ["America/New_York", "Europe/Newtown"]) == nil,
               "a query still matching several identifiers stays unresolved")
        suite.expect(TextSnippetSupport.resolvedTimeZoneIdentifier(for: "pst") == "America/Los_Angeles",
               "a common abbreviation resolves to its canonical identifier")
        suite.expect(TextSnippetSupport.resolvedTimeZoneIdentifier(for: "utc") == "UTC",
               "UTC resolves even though it is not itself in TimeZone.knownTimeZoneIdentifiers")
        suite.expect(TextSnippetSupport.resolvedTimeZoneIdentifier(for: "budapest")?.hasSuffix("Budapest") == true,
               "a query with no exact match but exactly one substring match resolves to it")
        suite.expect(TextSnippetSupport.resolvedTimeZoneIdentifier(for: "america") == nil,
               "a query matching many identifiers with no exact hit stays unresolved")
        suite.expect(TextSnippetSupport.resolvedTimeZoneIdentifier(for: "xyz-nonsense") == nil,
               "a query matching nothing is unresolved")

        // A built token round-trips back through detection unchanged: this is
        // exactly the path the Insert/Edit button depends on.
        for kind in TextSnippetSupport.DateVariableKind.allCases {
            for timeZoneIdentifier in [nil, "UTC", "Asia/Tokyo"] as [String?] {
                let built = TextSnippetSupport.dateVariableText(kind: kind, style: .iso8601, customPattern: "",
                                                                 timeZoneIdentifier: timeZoneIdentifier, locale: enUS)
                let midpoint = built.index(built.startIndex, offsetBy: built.count / 2)
                let detected = TextSnippetSupport.dateToken(in: built, at: midpoint)
                suite.expect(detected?.kind == kind && detected?.timeZoneIdentifier == timeZoneIdentifier,
                       "a built \(kind.rawValue) token with timezone \(timeZoneIdentifier ?? "nil") round-trips through dateToken unchanged")
            }
        }

        // Per-snippet capitalization option (issue #304)
        let caseless = TextSnippet(name: "Caseless", trigger: ";email", replacement: "me@x.com",
                                   expansion: .afterDelimiter, enabled: true, ignoresCase: true)
        suite.expect(TextSnippetSupport.match(buffer: "x ;EMAIL", expansion: .afterDelimiter,
                                        snippets: [caseless]) == caseless
                && TextSnippetSupport.match(buffer: "x ;EmAiL", expansion: .afterDelimiter,
                                            snippets: [caseless]) == caseless,
               "a snippet that ignores capitalization fires on any casing")
        suite.expect(TextSnippetSupport.match(buffer: "x ;EMAIL", expansion: .afterDelimiter,
                                        snippets: [email]) == nil,
               "exact snippets still require the configured casing")
        suite.expect(TextSnippetSupport.match(buffer: ";EMAI", expansion: .afterDelimiter,
                                        snippets: [caseless]) == nil,
               "a half-typed trigger stays quiet regardless of casing")
        suite.expect(!TextSnippetSupport.completes(";e", trigger: ";email", ignoresCase: true),
               "a buffer shorter than the trigger never completes it")

        let storedSnippets = [email, dateSnippet, caseless]
        suite.expect(TextSnippetSupport.decode(TextSnippetSupport.encode(storedSnippets)) == storedSnippets,
               "snippets round-trip through persistence")
        suite.expect(TextSnippetSupport.decode(nil).isEmpty, "no stored data means no snippets")
        let legacySnippetJSON = """
        [{"id":"1B6E2F0A-1111-4222-8333-444455556666","name":"Old","trigger":";old",\
        "replacement":"x","expansion":"afterDelimiter","enabled":true}]
        """
        let legacySnippets = TextSnippetSupport.decode(legacySnippetJSON.data(using: .utf8))
        suite.expect(legacySnippets.count == 1 && legacySnippets.first?.ignoresCase == false,
               "snippets saved before the capitalization option decode and keep matching exactly")
        suite.expect(legacySnippets.first?.folder == "" && legacySnippets.first?.showsInLibrary == true,
               "snippets saved before the library have no folder and stay visible in it")

        // MARK: Snippet library (issue #340)

        let workMail = TextSnippet(name: "Work mail", trigger: ";wmail", replacement: "work@x.com",
                                   expansion: .afterDelimiter, enabled: true, folder: "Work")
        let workSig = TextSnippet(name: "Signature", trigger: ";sig", replacement: "Best, V",
                                  expansion: .afterDelimiter, enabled: true, folder: "Work")
        let homeNote = TextSnippet(name: "Address", trigger: ";addr", replacement: "Elm St 1",
                                   expansion: .afterDelimiter, enabled: true, folder: "Home")
        let loose = TextSnippet(name: "Loose", trigger: ";loose", replacement: "loose text",
                                expansion: .afterDelimiter, enabled: true)
        let hidden = TextSnippet(name: "Hidden", trigger: ";hide", replacement: "hidden",
                                 expansion: .afterDelimiter, enabled: true, showsInLibrary: false)
        let disabled = TextSnippet(name: "Off", trigger: ";off", replacement: "off",
                                   expansion: .afterDelimiter, enabled: false)
        let libraryPool = [loose, workMail, hidden, homeNote, disabled, workSig]

        let allSections = TextSnippetSupport.librarySections(libraryPool, query: "")
        suite.expect(allSections.map(\.folder) == ["Home", "Work", ""],
               "library folders come alphabetically with loose snippets closing the list")
        suite.expect(allSections.last?.snippets == [loose],
               "disabled and hidden snippets never reach the library")
        suite.expect(allSections[1].snippets == [workSig, workMail],
               "snippets inside a folder come alphabetically, not in creation order")
        suite.expect(TextSnippetSupport.libraryRows(allSections).map(\.name)
                == ["Address", "Signature", "Work mail", "Loose"],
               "the flat row list walks the sections in reading order")

        // MARK: Snippet display order (issue #3291)

        let zebra = TextSnippet(name: "Zebra", trigger: ";z", replacement: "z",
                                expansion: .afterDelimiter, enabled: true)
        let lowerApple = TextSnippet(name: "apple", trigger: ";a", replacement: "a",
                                     expansion: .afterDelimiter, enabled: true)
        let unnamed = TextSnippet(name: "", trigger: ";mango", replacement: "m",
                                  expansion: .afterDelimiter, enabled: true)
        let item10 = TextSnippet(name: "Item 10", trigger: ";i10", replacement: "10",
                                 expansion: .afterDelimiter, enabled: true)
        let item2 = TextSnippet(name: "Item 2", trigger: ";i2", replacement: "2",
                                expansion: .afterDelimiter, enabled: true)
        let firstTwin = TextSnippet(name: "Twin", trigger: ";t1", replacement: "1",
                                    expansion: .afterDelimiter, enabled: true)
        let secondTwin = TextSnippet(name: "Twin", trigger: ";t2", replacement: "2",
                                     expansion: .afterDelimiter, enabled: true)
        let displayed = TextSnippetSupport.sortedForDisplay(
            [zebra, secondTwin, unnamed, item10, lowerApple, firstTwin, item2])
        suite.expect(displayed.map(\.trigger) == [";mango", ";a", ";i2", ";i10", ";t2", ";t1", ";z"],
               "snippet lists sort by shown title ignoring case, numbers in numeric order, the trigger standing in for a missing name")
        suite.expect(displayed.firstIndex(of: secondTwin)! < displayed.firstIndex(of: firstTwin)!,
               "snippets with the same title keep their stored order")
        suite.expect(TextSnippetSupport.sortedForDisplay([]).isEmpty,
               "an empty snippet list stays empty")

        suite.expect(TextSnippetSupport.librarySections(libraryPool, query: "WORK").flatMap(\.snippets).count == 2,
               "searching matches the folder name regardless of casing")
        suite.expect(TextSnippetSupport.librarySections(libraryPool, query: ";addr").flatMap(\.snippets) == [homeNote],
               "searching matches the trigger")
        suite.expect(TextSnippetSupport.librarySections(libraryPool, query: "loose text").flatMap(\.snippets) == [loose],
               "searching matches the snippet text")
        suite.expect(TextSnippetSupport.librarySections(libraryPool, query: "signat").flatMap(\.snippets) == [workSig],
               "searching matches the name")
        suite.expect(TextSnippetSupport.librarySections(libraryPool, query: "zzz").isEmpty,
               "a search with no matches yields no sections")
        suite.expect(TextSnippetSupport.librarySections(libraryPool, query: "  ").map(\.folder) == ["Home", "Work", ""],
               "a whitespace-only search counts as empty")

        suite.expect(TextSnippetSupport.folderSuggestions(libraryPool) == ["Home", "Work"],
               "folder suggestions are distinct and alphabetical")
        suite.expect(TextSnippetSupport.sanitizedFolder("  Work \n") == "Work",
               "folder names lose surrounding whitespace")
        suite.expect(TextSnippetSupport.sanitizedFolder("   ") == "",
               "a whitespace-only folder means no folder")

        suite.expect(GlobalShortcutRole.snippetLibrary.storageKey == DefaultsKey.snippetLibraryShortcut
                && GlobalShortcutRole.snippetLibrary.defaultShortcut == .snippetLibraryDefault
                && GlobalShortcutRole.snippetLibrary.requiredEnableKeys == [DefaultsKey.snippetLibraryEnabled]
                && GlobalShortcutRole.snippetLibrary.feature == .textSnippets,
               "the library shortcut role is wired to its own keys and the snippets feature")
        let roleDefaults = GlobalShortcutRole.allCases.map(\.defaultShortcut)
        suite.expect(Set(roleDefaults).count == roleDefaults.count,
               "no two shortcut roles ship the same default combination")

        // MARK: Radial menu (issue #220)

        suite.expect(RadialMenuGeometry.angle(dx: 0, dyUp: 1) == 0
                && abs(RadialMenuGeometry.angle(dx: 1, dyUp: 0) - .pi / 2) < 0.0001
                && abs(RadialMenuGeometry.angle(dx: 0, dyUp: -1) - .pi) < 0.0001
                && abs(RadialMenuGeometry.angle(dx: -1, dyUp: 0) - 3 * .pi / 2) < 0.0001,
               "wheel angles run clockwise from 12 o'clock")
        suite.expect(RadialMenuGeometry.index(forAngle: 0, itemCount: 4) == 0
                && RadialMenuGeometry.index(forAngle: .pi / 2, itemCount: 4) == 1
                && RadialMenuGeometry.index(forAngle: .pi, itemCount: 4) == 2
                && RadialMenuGeometry.index(forAngle: 3 * .pi / 2, itemCount: 4) == 3,
               "each slice claims the arc around its own center")
        suite.expect(RadialMenuGeometry.index(forAngle: 2 * .pi - 0.01, itemCount: 12) == 0
                && RadialMenuGeometry.index(forAngle: 2 * .pi - 0.3, itemCount: 12) == 11,
               "the top slice claims both sides of 12 o'clock and its left neighbor starts past it")
        suite.expect(RadialMenuGeometry.index(forAngle: 1, itemCount: 0) == nil,
               "an empty wheel highlights nothing")
        suite.expect(RadialMenuGeometry.highlightedIndex(dx: 10, dyUp: 0, deadZoneRadius: 40, itemCount: 4) == nil
                && RadialMenuGeometry.highlightedIndex(dx: 50, dyUp: 0, deadZoneRadius: 40, itemCount: 4) == 1,
               "the hub dead zone highlights nothing and past it the pointer picks a slice")
        let topUnit = RadialMenuGeometry.unitPosition(index: 0, itemCount: 6)
        let rightUnit = RadialMenuGeometry.unitPosition(index: 1, itemCount: 4)
        suite.expect(abs(topUnit.dx) < 0.0001 && abs(topUnit.dyUp - 1) < 0.0001
                && abs(rightUnit.dx - 1) < 0.0001 && abs(rightUnit.dyUp) < 0.0001,
               "slice centers land on the unit circle from the top clockwise")

        let starter = RadialMenuSupport.starterItems
        suite.expect(starter.count == 6 && RadialMenuSupport.sanitized(starter) == starter,
               "the starter wheel is already clean")
        suite.expect(starter.allSatisfy { !$0.effectiveSymbolName.isEmpty },
               "every starter slice has a symbol to draw")
        suite.expect(RadialMenuSupport.symbolNames.count >= 80
                && Set(RadialMenuSupport.symbolNames).count == RadialMenuSupport.symbolNames.count
                && RadialMenuSupport.symbolNames.contains("speaker.wave.2.fill")
                && RadialMenuSupport.symbolNames.contains("square.and.arrow.up"),
               "the radial editor offers a broad, duplicate-free built-in symbol catalog")
        suite.expect(RadialMenuSupport.decode(nil) == starter,
               "a fresh install decodes to the starter wheel")
        suite.expect(RadialMenuSupport.decode(RadialMenuSupport.encode([])) == [],
               "an emptied wheel stays empty instead of reseeding")

        let sampleWheel = [
            RadialMenuItem(kind: .app, name: "  Editor  ", payload: "/Applications/Editor.app"),
            RadialMenuItem(kind: .url, payload: "example.com/page"),
            RadialMenuItem(kind: .shortcut, payload: "control+option+command:49"),
            RadialMenuItem(kind: .submenu, name: "More", children: [
                RadialMenuItem(kind: .media, payload: "playPause"),
                RadialMenuItem(kind: .submenu, children: [RadialMenuItem(kind: .media, payload: "nextTrack")]),
            ]),
        ]
        let cleaned = RadialMenuSupport.sanitized(sampleWheel)
        suite.expect(cleaned.count == 4 && cleaned[0].name == "Editor"
                && cleaned[1].payload == "https://example.com/page",
               "sanitizing trims names and completes bare links")
        suite.expect(cleaned[3].children.count == 1 && cleaned[3].children[0].kind == .media,
               "submenus keep their actions but never nest another submenu")
        suite.expect(RadialMenuSupport.decode(RadialMenuSupport.encode(cleaned)) == cleaned,
               "radial menu items round-trip through persistence")
        let fullSubmenu = [RadialMenuItem(kind: .submenu, name: "Pack", children: (0 ..< 5).map {
            RadialMenuItem(kind: .url, payload: "example.com/\($0)")
        })]
        suite.expect(RadialMenuSupport.decode(RadialMenuSupport.encode(fullSubmenu)).first?.children.count == 5,
               "a submenu keeps every action through persistence, not just two")
        suite.expect(RadialMenuSupport.sanitized([
            RadialMenuItem(kind: .app, payload: ""),
            RadialMenuItem(kind: .url, payload: "not a link"),
            RadialMenuItem(kind: .shortcut, payload: "garbage"),
            RadialMenuItem(kind: .tool, payload: "unknownTool"),
            RadialMenuItem(kind: .windowLayout, payload: "unknownLayout"),
            RadialMenuItem(kind: .media, payload: "unknownKey"),
        ]).isEmpty,
               "slices that cannot run are dropped instead of rendering dead")
        suite.expect(RadialMenuSupport.sanitized((0 ..< 20).map {
            RadialMenuItem(kind: .url, payload: "example.com/\($0)")
        }).count == RadialMenuSupport.maxItemsPerWheel,
               "a wheel never holds more than 12 slices")
        let lossyJSON = """
        [{"kind":"media","payload":"playPause"},{"kind":"teleport","payload":"x"}]
        """
        suite.expect(RadialMenuSupport.decode(Data(lossyJSON.utf8)).count == 1,
               "unknown kinds from newer versions drop just that slice")

        suite.expect(RadialMenuSupport.normalizedURL("https://a.example/x") == "https://a.example/x"
                && RadialMenuSupport.normalizedURL("mailto:someone@example.com") == "mailto:someone@example.com"
                && RadialMenuSupport.normalizedURL("   ") == nil
                && RadialMenuSupport.normalizedURL("two words") == nil,
               "link normalization keeps schemes and rejects non-links")
        suite.expect(RadialMenuSupport.normalizedURL("tel:5551234") == "tel:5551234"
                && RadialMenuSupport.normalizedURL("example.com:8080/x") == "https://example.com:8080/x"
                && RadialMenuSupport.normalizedURL("localhost:3000") == "https://localhost:3000",
               "digit-after-colon means a port only when the prefix looks like a host")
        suite.expect(RadialMenuSupport.needsAccessibility([starter[3]]) == false
                && RadialMenuSupport.needsAccessibility(starter)
                && RadialMenuSupport.needsAccessibility([
                    RadialMenuItem(kind: .windowLayout, payload: WindowLayoutAction.leftThird.rawValue),
                ])
                && RadialMenuSupport.needsAccessibility([
                    RadialMenuItem(kind: .submenu, children: [RadialMenuItem(kind: .shortcut, payload: "command:8")]),
                ]),
               "keyboard and window actions need Accessibility, submenus included")
        let nowPlayingItem = RadialMenuItem(kind: .media, payload: RadialMenuMediaKey.nowPlaying.rawValue)
        suite.expect(!RadialMenuSupport.needsAccessibility([nowPlayingItem])
                && RadialMenuSupport.containsNowPlaying([nowPlayingItem])
                && RadialMenuSupport.containsNowPlaying([
                    RadialMenuItem(kind: .submenu, children: [nowPlayingItem]),
                ]),
               "Now Playing is found inside wheels without claiming a key-posting permission")
        let radialLayout = RadialMenuItem(kind: .windowLayout,
                                          payload: WindowLayoutAction.leftThird.rawValue)
        suite.expect(RadialMenuSupport.sanitized([radialLayout]) == [radialLayout]
                && radialLayout.windowLayoutAction == .leftThird
                && radialLayout.effectiveSymbolName == WindowLayoutAction.leftThird.symbolName
                && WindowLayoutAction.allCases.allSatisfy { !$0.symbolName.isEmpty }
                && RadialMenuSupport.usesWindowLayout([
                    RadialMenuItem(kind: .submenu, children: [radialLayout]),
                ]),
               "window-layout slices keep a valid placement and its automatic icon")
        suite.expect(RadialMenuMediaKey.playPause.auxKeyType == 16
                && RadialMenuMediaKey.previousTrack.auxKeyType == 20
                && RadialMenuMediaKey.nextTrack.auxKeyType == 19
                && RadialMenuMediaKey.nowPlaying.auxKeyType == nil,
               "media slices post the aux codes of the physical keys")
        let nowPlayingInfo: [String: Any] = [
            RadialNowPlayingSupport.titleKey: " Midnight City ",
            RadialNowPlayingSupport.artistKey: "M83",
            RadialNowPlayingSupport.albumKey: "Hurry Up, We're Dreaming",
            RadialNowPlayingSupport.artworkDataKey: Data([1, 2, 3]),
            RadialNowPlayingSupport.playbackRateKey: 1.0,
        ]
        suite.expect(RadialNowPlayingSupport.playbackIsActive(remoteIsPlaying: nil, info: nowPlayingInfo)
                && RadialNowPlayingSupport.playbackIsActive(remoteIsPlaying: true, info: [:])
                && !RadialNowPlayingSupport.playbackIsActive(remoteIsPlaying: false, info: nowPlayingInfo),
               "Now Playing accepts the remote state or a positive playback rate")
        // Safari reports its WebKit GPU helper, whose icon is blank (#3590).
        // Pids as measured: Safari 1479, its GPU helper 1490, and another
        // app's GPU helper 27306 under the same identifier.
        let regularApps: Set<pid_t> = [1479, 900]
        let owners: [pid_t: pid_t] = [1490: 1479, 27306: 900]
        func player(_ bundleMatch: pid_t?, _ reading: pid_t?) -> pid_t? {
            RadialNowPlayingSupport.playerPID(bundleMatch: bundleMatch, readingPID: reading,
                                              isRegularApp: { regularApps.contains($0) },
                                              regularOwner: { owners[$0] })
        }
        suite.expect(player(900, 900) == 900 && player(nil, 1479) == 1479,
               "a regular player is shown as itself")
        suite.expect(player(1490, 1490) == 1479,
               "a WebKit helper is shown as the app it plays for")
        suite.expect(player(27306, 1490) == 1479,
               "the reading's own helper decides the app when another app's helper shares its identifier")
        suite.expect(player(1490, nil) == 1490 && player(27306, nil) == 27306,
               "a shared helper stays unresolved when the reading has no pid")
        suite.expect(player(900, nil) == 900 && player(27306, 1479) == 1479,
               "a regular player still resolves by its bundle or its reading's pid")
        suite.expect(player(nil, 4242) == 4242 && player(nil, nil) == nil,
               "a helper no app answers for is still shown as itself")
        let nowPlayingSnapshot = RadialNowPlayingSupport.snapshot(
            info: nowPlayingInfo,
            isPlaying: true,
            appBundleIdentifier: " com.apple.Music ",
            appPID: 42)
        suite.expect(nowPlayingSnapshot?.title == "Midnight City"
                && nowPlayingSnapshot?.artist == "M83"
                && nowPlayingSnapshot?.album == "Hurry Up, We're Dreaming"
                && nowPlayingSnapshot?.artworkData == Data([1, 2, 3])
                && nowPlayingSnapshot?.appBundleIdentifier == "com.apple.Music"
                && nowPlayingSnapshot?.appPID == 42
                && nowPlayingSnapshot?.radialLabel == "Midnight City\nM83",
               "Now Playing metadata is sanitized into the radial label and floating card")
        suite.expect(RadialNowPlayingSupport.snapshot(info: nowPlayingInfo,
                                                isPlaying: false,
                                                appBundleIdentifier: "com.apple.Music",
                                                appPID: 42) == nil
                && RadialNowPlayingSupport.snapshot(info: [:],
                                                    isPlaying: true,
                                                    appBundleIdentifier: nil,
                                                    appPID: 0) == nil,
               "paused or ownerless metadata degrades to Nothing Playing")
        let adapterLine = Data("""
            {"kMRMediaRemoteNowPlayingInfoTitle":"Midnight City","kMRMediaRemoteNowPlayingInfoArtist":"M83",\
            "kMRMediaRemoteNowPlayingInfoPlaybackRate":1,"artworkBase64":"AQID","pid":42,\
            "displayID":"com.apple.Music","isPlaying":true}
            """.utf8)
        let adapterReply = RadialNowPlayingSupport.adapterReply(from: adapterLine)
        suite.expect(adapterReply?.info[RadialNowPlayingSupport.titleKey] as? String == "Midnight City"
                && adapterReply?.info[RadialNowPlayingSupport.artistKey] as? String == "M83"
                && adapterReply?.info[RadialNowPlayingSupport.artworkDataKey] as? Data == Data([1, 2, 3])
                && (adapterReply?.info[RadialNowPlayingSupport.playbackRateKey] as? NSNumber)?.doubleValue == 1
                && adapterReply?.pid == 42
                && adapterReply?.displayID == "com.apple.Music"
                && adapterReply?.isPlaying == true,
               "the Now Playing adapter line is read back into the MediaRemote keys the snapshot builder takes")
        let adapterPaused = RadialNowPlayingSupport.adapterReply(
            from: Data(#"{"kMRMediaRemoteNowPlayingInfoTitle":"Midnight City","isPlaying":false}"#.utf8))
        suite.expect(adapterPaused?.pid == 0 && adapterPaused?.displayID == nil && adapterPaused?.isPlaying == false
                && RadialNowPlayingSupport.snapshot(
                    info: adapterPaused?.info ?? [:],
                    isPlaying: RadialNowPlayingSupport.playbackIsActive(remoteIsPlaying: adapterPaused?.isPlaying,
                                                                       info: adapterPaused?.info ?? [:]),
                    appBundleIdentifier: adapterPaused?.displayID,
                    appPID: adapterPaused?.pid ?? 0) == nil,
               "a paused adapter reply degrades to Nothing Playing through the same path as before")
        suite.expect(RadialNowPlayingSupport.adapterReply(from: Data(#"{"error":"MRMediaRemoteGetNowPlayingInfo unavailable"}"#.utf8)) == nil
                && RadialNowPlayingSupport.adapterReply(from: Data("[1,2]".utf8)) == nil
                && RadialNowPlayingSupport.adapterReply(from: Data("perl: cannot load".utf8)) == nil
                && RadialNowPlayingSupport.adapterReply(from: Data(#"{"artworkBase64":"***"}"#.utf8))?
                    .info[RadialNowPlayingSupport.artworkDataKey] == nil,
               "an adapter error, a non-object, shell noise or bad base64 never become a snapshot")
        let adapterAfterWarning = RadialNowPlayingSupport.adapterReply(from: Data("""
            perl: warning: Setting locale failed.
            perl: warning: Falling back to the standard locale ("C").
            {"kMRMediaRemoteNowPlayingInfoTitle":"Midnight City","pid":42,"isPlaying":true}

            """.utf8))
        suite.expect(adapterAfterWarning?.info[RadialNowPlayingSupport.titleKey] as? String == "Midnight City"
                && adapterAfterWarning?.pid == 42 && adapterAfterWarning?.isPlaying == true,
               "a perl warning on the shared stderr pipe ahead of the adapter's JSON line still parses")
        let nowPlayingBuildScript = (try? String(contentsOfFile: "build.sh", encoding: .utf8)) ?? ""
        suite.expect(nowPlayingBuildScript.contains("Sources/NowPlayingAdapter/NowPlayingAdapter.swift")
                && nowPlayingBuildScript.contains("Resources/now-playing.pl")
                && nowPlayingBuildScript.contains("Contents/Frameworks/$NOW_PLAYING_ADAPTER"),
               "build.sh compiles the Now Playing adapter and stages the library and its perl loader")
        let radialQuickToggle = RadialMenuItem(kind: .quickToggle,
                                               payload: RadialMenuQuickToggle.darkMode.rawValue)
        suite.expect(RadialMenuSupport.sanitized([radialQuickToggle]) == [radialQuickToggle]
                && radialQuickToggle.quickToggle == .darkMode
                && RadialMenuQuickToggle.allCases.allSatisfy { !$0.symbolName.isEmpty },
               "quick-toggle slices keep a valid action and automatic icon")
        suite.expect(RadialMenuSupport.sanitized([
            RadialMenuItem(kind: .quickToggle, payload: "unknownAction"),
        ]).isEmpty,
               "unknown quick-toggle slices cannot leave a dead action on the wheel")
        suite.expect(RadialMenuTool.allCases.allSatisfy { !$0.symbolName.isEmpty }
                && RadialMenuTool.screenshot.feature == .screenshot
                && RadialMenuTool.screenRecorder.feature == .screenRecorder
                && RadialMenuTool.clipboardHistory.feature == .clipboardHistory
                && RadialMenuTool.scratchpad.feature == .scratchpad
                && RadialMenuTool.shelf.feature == .shelf
                && RadialMenuTool.cleaner.feature == .cleaner
                && RadialMenuTool.uninstaller.feature == .uninstaller
                && RadialMenuTool.appUpdates.feature == .appUpdates
                && RadialMenuTool.cleaningMode.feature == .cleaningMode
                && RadialMenuTool.keepAwake.feature == .keepAwake,
               "every wheel tool maps to a real feature and symbol")
        let addedWheelTools: [RadialMenuTool] = [.screenRecorder, .cleaner, .uninstaller, .appUpdates]
        suite.expect(addedWheelTools.allSatisfy {
            $0.isRunnable(isFeatureAvailable: { _ in true }, boolFor: { _ in false })
        }, "recording and maintenance tools are selectable when their hub features are available")
        suite.expect(!RadialMenuTool.shelf.isRunnable(isFeatureAvailable: { _ in true },
                                                boolFor: { _ in false })
                && RadialMenuTool.shelf.isRunnable(isFeatureAvailable: { _ in true },
                                                   boolFor: { $0 == DefaultsKey.shelfEnabled })
                && !RadialMenuTool.shelf.isRunnable(isFeatureAvailable: { _ in false },
                                                    boolFor: { _ in true })
                && RadialMenuTool.cleaningMode.isRunnable(isFeatureAvailable: { _ in true },
                                                          boolFor: { _ in false }),
               "Shelf wheel slices follow the Shelf master switch without affecting on-demand tools")

        // MARK: Radial menu profiles

        let allColors = RadialMenuColor.allCases
        suite.expect(allColors.count == 12
                && Set(allColors.map(\.rawValue)).count == 12
                && allColors.allSatisfy { $0.id == $0.rawValue },
               "twelve distinct radial menu accent colors")
        let enStrings = FeatureStrings.radialMenu(.enUS)
        suite.expect(RadialMenuColor.accent.title(enStrings) == "Accent"
                && RadialMenuColor.blue.title(enStrings) == "Blue"
                && RadialMenuColor.purple.title(enStrings) == "Purple"
                && RadialMenuColor.pink.title(enStrings) == "Pink"
                && RadialMenuColor.red.title(enStrings) == "Red"
                && RadialMenuColor.orange.title(enStrings) == "Orange"
                && RadialMenuColor.yellow.title(enStrings) == "Yellow"
                && RadialMenuColor.green.title(enStrings) == "Green"
                && RadialMenuColor.mint.title(enStrings) == "Mint"
                && RadialMenuColor.cyan.title(enStrings) == "Cyan"
                && RadialMenuColor.indigo.title(enStrings) == "Indigo"
                && RadialMenuColor.graphite.title(enStrings) == "Graphite",
               "radial menu color titles localize properly")

        let allPresets = RadialMenuProfilePreset.allCases
        suite.expect(allPresets.count == 6
                && Set(allPresets.map(\.rawValue)).count == 6
                && allPresets.allSatisfy { $0.id == $0.rawValue },
               "six distinct radial profile presets")
        suite.expect(RadialMenuProfilePreset.general.makeItems().count == 6
                && RadialMenuProfilePreset.media.makeItems().count == 4
                && RadialMenuProfilePreset.tools.makeItems().count == 6
                && RadialMenuProfilePreset.windowLayout.makeItems().count == 5
                && RadialMenuProfilePreset.quickToggles.makeItems().count == 5
                && RadialMenuProfilePreset.blank.makeItems().isEmpty,
               "presets generate expected initial item layouts")

        let customProfile = RadialMenuProfile(
            id: UUID(),
            name: " Media Wheel ",
            color: .purple,
            shortcut: "control+command:49",
            mouseButton: RadialMenuMouseTrigger.back.rawValue,
            items: RadialMenuProfilePreset.media.makeItems()
        )
        suite.expect(customProfile.displayName(enStrings) == " Media Wheel ",
               "profile custom name is displayed")
        let blankNamedProfile = RadialMenuProfile(name: "", color: .accent)
        suite.expect(blankNamedProfile.displayName(enStrings) == enStrings.presetGeneral,
               "blank profile name falls back to General preset title")

        let encodedProfilesData = RadialMenuSupport.encodeProfiles([customProfile])
        let decodedProfiles = RadialMenuSupport.decodeProfiles(encodedProfilesData)
        suite.expect(decodedProfiles.count == 1
                && decodedProfiles[0].id == customProfile.id
                && decodedProfiles[0].name == "Media Wheel"
                && decodedProfiles[0].color == .purple
                && decodedProfiles[0].shortcut == "control+command:49"
                && decodedProfiles[0].mouseButton == RadialMenuMouseTrigger.back.rawValue
                && decodedProfiles[0].items.count == 4,
               "profile encodes and decodes accurately with trimmed name")

        let renamedPresetProfile = RadialMenuProfilePreset.media.createProfile(name: "Renamed")
        let presetRoundTrip = RadialMenuSupport.decodeProfiles(
            RadialMenuSupport.encodeProfiles([renamedPresetProfile]))
        suite.expect(renamedPresetProfile.preset == RadialMenuProfilePreset.media.rawValue
                && presetRoundTrip.first?.preset == RadialMenuProfilePreset.media.rawValue,
               "a wheel keeps the starter set it came from, whatever it is renamed to")
        let profileWithoutPreset = Data("""
        [{"id":"\(UUID().uuidString)","name":"Old Wheel","color":"accent",\
        "shortcut":"","mouseButton":"off","items":[]}]
        """.utf8)
        suite.expect(RadialMenuSupport.decodeProfiles(profileWithoutPreset).first?.preset == nil,
               "a wheel saved before the starter set was recorded decodes without one")

        let dupID = UUID()
        let dups = [
            RadialMenuProfile(id: dupID, name: "First"),
            RadialMenuProfile(id: dupID, name: "Duplicate"),
            RadialMenuProfile(id: UUID(), name: "  Trim Me  ", shortcut: "invalidShortcutFormat"),
        ]
        let sanitizedDups = RadialMenuSupport.sanitizedProfiles(dups)
        suite.expect(sanitizedDups.count == 2
                && sanitizedDups[0].name == "First"
                && sanitizedDups[1].name == "Trim Me"
                && sanitizedDups[1].shortcut.isEmpty,
               "sanitized profiles deduplicate IDs, trim names, and drop invalid shortcuts")

        let emptySanitized = RadialMenuSupport.sanitizedProfiles([])
        suite.expect(emptySanitized.count == 1
                && emptySanitized[0].color == .accent
                && !emptySanitized[0].shortcut.isEmpty
                && emptySanitized[0].items.count == 6,
               "sanitizing empty profile list provides one default starter profile")

        let appOnlyProfile = RadialMenuProfile(
            mouseButton: RadialMenuMouseTrigger.off.rawValue,
            items: [RadialMenuItem(kind: .app, payload: "/Applications/Safari.app")]
        )
        suite.expect(!RadialMenuSupport.needsAccessibility([appOnlyProfile]),
               "app-only profile without mouse button does not need Accessibility")
        let mouseProfile = RadialMenuProfile(
            mouseButton: RadialMenuMouseTrigger.forward.rawValue,
            items: [RadialMenuItem(kind: .app, payload: "/Applications/Safari.app")]
        )
        suite.expect(RadialMenuSupport.needsAccessibility([mouseProfile]),
               "profile with mouse trigger needs Accessibility")
        let shortcutProfile = RadialMenuProfile(
            mouseButton: RadialMenuMouseTrigger.off.rawValue,
            items: [RadialMenuItem(kind: .shortcut, payload: "command:8")]
        )
        suite.expect(RadialMenuSupport.needsAccessibility([shortcutProfile]),
               "profile with keyboard shortcut slice needs Accessibility")

        let profileTestDefaults = UserDefaults(suiteName: "com.vorssaint.tests.radialProfiles")!
        profileTestDefaults.removePersistentDomain(forName: "com.vorssaint.tests.radialProfiles")
        profileTestDefaults.set(true, forKey: AppFeature.radialMenu.availabilityKey)
        profileTestDefaults.set(true, forKey: DefaultsKey.radialMenuEnabled)

        let profileA = RadialMenuProfile(
            name: "Work",
            mouseButton: RadialMenuMouseTrigger.back.rawValue
        )
        let profileB = RadialMenuProfile(
            name: "Fun",
            mouseButton: RadialMenuMouseTrigger.button(4).rawValue
        )
        profileTestDefaults.set(RadialMenuSupport.encodeProfiles([profileA, profileB]), forKey: DefaultsKey.radialMenuProfiles)

        suite.expect(RadialMenuSupport.claimsMouseButton(MouseButtonShortcutSupport.backButtonNumber, defaults: profileTestDefaults),
               "claims button 3 from profile A")
        suite.expect(RadialMenuSupport.claimsMouseButton(4, defaults: profileTestDefaults),
               "claims button 4 from profile B")
        suite.expect(!RadialMenuSupport.claimsMouseButton(5, defaults: profileTestDefaults),
               "does not claim unclaimed button 5")

        profileTestDefaults.set(false, forKey: DefaultsKey.radialMenuEnabled)
        suite.expect(!RadialMenuSupport.claimsMouseButton(MouseButtonShortcutSupport.backButtonNumber, defaults: profileTestDefaults),
               "disabled radial menu never claims mouse buttons")

        // A wheel answers to the combination saved in its own profile, and the
        // role key it migrated from only seeds the first one. Both sides of a
        // collision check have to read the profiles.
        profileTestDefaults.removeObject(forKey: DefaultsKey.radialMenuProfiles)
        suite.expect(RadialMenuSupport.profileShortcuts(defaults: profileTestDefaults) == [.radialMenuDefault],
               "before a profile is saved the wheel answers to the shortcut it migrates from")
        let wheelShortcut = GlobalShortcut(keyCode: Int64(kVK_ANSI_W), modifiers: [.control, .option])
        let workWheel = RadialMenuProfile(name: "Work", shortcut: wheelShortcut.storageValue)
        let spareWheel = RadialMenuProfile(name: "Spare")
        profileTestDefaults.set(RadialMenuSupport.encodeProfiles([workWheel, spareWheel]),
                                forKey: DefaultsKey.radialMenuProfiles)
        let wheelShortcuts = { RadialMenuSupport.profileShortcuts(defaults: profileTestDefaults) }
        suite.expect(wheelShortcuts() == [wheelShortcut],
               "saved wheels answer to their own shortcuts and a wheel without one claims nothing")
        func roleConflict(_ shortcut: GlobalShortcut, radialMenuOn: Bool = true) -> GlobalShortcutRole? {
            GlobalShortcutRole.conflict(for: shortcut, excluding: .keepAwake,
                                        isOn: { radialMenuOn || $0 != DefaultsKey.radialMenuEnabled },
                                        isAvailable: { _ in true },
                                        radialMenuShortcuts: wheelShortcuts)
        }
        suite.expect(roleConflict(wheelShortcut) == .radialMenu,
               "another shortcut row refuses a combination a wheel opens on")
        suite.expect(roleConflict(.radialMenuDefault) == nil,
               "the migration seed stops reserving a combination no wheel uses")
        suite.expect(roleConflict(wheelShortcut, radialMenuOn: false) == nil,
               "a switched-off radial menu reserves none of its wheels")
        suite.expect(RadialMenuSupport.profile(using: wheelShortcut, in: [workWheel, spareWheel],
                                               excluding: spareWheel.id) == workWheel
                && RadialMenuSupport.profile(using: wheelShortcut, in: [workWheel, spareWheel],
                                             excluding: workWheel.id) == nil,
               "a wheel's shortcut is refused on the other wheels and kept on its own")

        // The Keyboard Shortcuts page lists these same combinations for the
        // radial menu. Its old recorder wrote the role key, which only counts
        // until a wheel is saved.
        let seedShortcut = GlobalShortcut(keyCode: Int64(kVK_ANSI_R), modifiers: [.control, .command])
        profileTestDefaults.set(seedShortcut.storageValue, forKey: DefaultsKey.radialMenuShortcut)
        suite.expect(wheelShortcuts() == [wheelShortcut],
               "a role key changed after the wheels were saved leaves their shortcuts as they are")
        profileTestDefaults.removeObject(forKey: DefaultsKey.radialMenuProfiles)
        suite.expect(wheelShortcuts() == [seedShortcut],
               "until a wheel is saved the role key is the shortcut the page lists")
        let shortcutsPageCode = ((try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/ShortcutsSettings.swift",
            encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        let featureRowsCode = shortcutsPageCode
            .components(separatedBy: "private func featureRows(").dropFirst().first?
            .components(separatedBy: "\n    }\n").first ?? ""
        let radialRowCode = shortcutsPageCode
            .components(separatedBy: "private struct RadialMenuShortcutsRow").dropFirst().first?
            .components(separatedBy: "\n}\n").first ?? ""
        let radialRowComesFirst = featureRowsCode.range(of: "if feature == .radialMenu {").flatMap { radial in
            featureRowsCode.range(of: "roleRow(").map { radial.lowerBound < $0.lowerBound }
        } ?? false
        suite.expect(radialRowComesFirst
                && radialRowCode.contains("RadialMenuSupport.profileShortcuts()")
                && radialRowCode.contains(".manageButton")
                && !radialRowCode.contains("ShortcutRecorderButton"),
               "the Keyboard Shortcuts page shows the wheels' shortcuts and links to their page instead of recording the role key")
        profileTestDefaults.removePersistentDomain(forName: "com.vorssaint.tests.radialProfiles")

        let testImage = NSImage(size: NSSize(width: 16, height: 16))
        testImage.lockFocus()
        NSColor.red.set()
        NSRect(x: 0, y: 0, width: 16, height: 16).fill()
        testImage.unlockFocus()
        let samplePNG = RadialMenuFaviconFetcher.scaledPNGData(from: testImage, targetSize: 32)
        suite.expect(samplePNG != nil && (samplePNG?.count ?? 0) > 0, "scaledPNGData produces valid PNG")
        suite.expect(samplePNG.map { RadialMenuFaviconFetcher.sourceDimensionsAreSafe($0) } == true
               && !RadialMenuFaviconFetcher.sourceDimensionsAreSafe(Data("not an image".utf8)),
               "favicon decoding accepts bounded images and rejects invalid payloads")

        // The event taps read the cheap answer on every side-button event, so
        // it has to agree with the full decode, custom icons and all.
        let iconProfile = RadialMenuProfile(
            name: "Icons",
            mouseButton: RadialMenuMouseTrigger.button(6).rawValue,
            items: [RadialMenuItem(kind: .app,
                                   payload: "/Applications/Safari.app",
                                   customIconData: samplePNG)]
        )
        let iconProfilesData = RadialMenuSupport.encodeProfiles([iconProfile, profileA])
        let fullyDecodedButtons = RadialMenuSupport.decodeProfiles(iconProfilesData)
            .compactMap { RadialMenuMouseTrigger.sanitized($0.mouseButton).buttonNumber }
        suite.expect(fullyDecodedButtons == [6, MouseButtonShortcutSupport.backButtonNumber]
                && RadialMenuSupport.claimedMouseButtons(iconProfilesData) == fullyDecodedButtons,
               "claimed mouse buttons read without the items match the full profile decode")

        let legacyButtonDefaults = UserDefaults(suiteName: "com.vorssaint.tests.radialLegacyButton")!
        legacyButtonDefaults.removePersistentDomain(forName: "com.vorssaint.tests.radialLegacyButton")
        legacyButtonDefaults.set(RadialMenuMouseTrigger.forward.rawValue,
                                 forKey: DefaultsKey.radialMenuMouseButton)
        suite.expect(RadialMenuSupport.claimedMouseButtons(nil, defaults: legacyButtonDefaults)
                == [MouseButtonShortcutSupport.forwardButtonNumber]
                && RadialMenuSupport.claimedMouseButtons(Data("not profiles".utf8),
                                                         defaults: legacyButtonDefaults)
                == [MouseButtonShortcutSupport.forwardButtonNumber],
               "claimed mouse buttons fall back to the legacy button key like the full decode")
        legacyButtonDefaults.removePersistentDomain(forName: "com.vorssaint.tests.radialLegacyButton")

        var reorderItems = [
            RadialMenuItem(kind: .app, name: "A"),
            RadialMenuItem(kind: .app, name: "B"),
            RadialMenuItem(kind: .app, name: "C"),
        ]
        let itemToMove = reorderItems[0]
        let targetItem = reorderItems[2]
        if let from = reorderItems.firstIndex(where: { $0.id == itemToMove.id }),
           let to = reorderItems.firstIndex(where: { $0.id == targetItem.id }) {
            reorderItems.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
        suite.expect(reorderItems.map(\.name) == ["B", "C", "A"],
               "radial items can be reordered correctly by drag target")

        var swapItems = [
            RadialMenuItem(kind: .app, name: "A"),
            RadialMenuItem(kind: .app, name: "B"),
            RadialMenuItem(kind: .app, name: "C"),
            RadialMenuItem(kind: .app, name: "D"),
        ]
        let firstToSwap = swapItems[0]
        let secondToSwap = swapItems[2]
        if let from = swapItems.firstIndex(where: { $0.id == firstToSwap.id }),
           let to = swapItems.firstIndex(where: { $0.id == secondToSwap.id }) {
            swapItems.swapAt(from, to)
        }
        suite.expect(swapItems.map(\.name) == ["C", "B", "A", "D"],
               "radial items can be swapped directly without displacing intermediate items")

        // The cheap read and the full decode can disagree on a corrupt blob,
        // so only one of them may decide whether the click is passed on: once
        // the button is claimed, nothing past that point hands an event back,
        // or the down and the up split.
        let radialServiceCode = ((try? String(
            contentsOfFile: "Sources/Vorssaint/Services/RadialMenu/RadialMenuService.swift",
            encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        let radialClaimedClick = radialServiceCode
            .components(separatedBy: "if type == .otherMouseDown {")
            .dropFirst().first?
            .components(separatedBy: "private func hotkeyPressed").first ?? ""
        suite.expect(!radialClaimedClick.isEmpty && !radialClaimedClick.contains("passUnretained"),
               "a claimed side button keeps both halves of its click whatever the full decode says")
        suite.expect(RadialMenuSupport.sessionMoveMask.contains(.mouseMoved)
                && RadialMenuSupport.sessionMoveMask.contains(.leftMouseDragged)
                && RadialMenuSupport.sessionMoveMask.contains(.otherMouseDragged),
               "radial menu highlighting follows plain moves and held left or extra mouse buttons")

        // The tap is the only thing that ends a button-held wheel, so handing
        // it back on resign has to end the session too; a wheel left open
        // across the switch would come back in hold phase with no release
        // coming for it.
        let radialSessionResign = radialServiceCode
            .components(separatedBy: "SessionActivity.shared.onChange")
            .dropFirst().first?
            .components(separatedBy: "var sessionActive").first ?? ""
        suite.expect(radialSessionResign.contains("endSession()"),
               "the radial menu ends its session when the mouse tap is handed back on resign")
        suite.expect(RadialMenuFaviconFetcher.faviconURL(
            for: "https://example.com:8443/path?q=1#part")?.absoluteString
                == "https://example.com:8443/favicon.ico"
               && RadialMenuFaviconFetcher.faviconURL(for: "not a url") == nil,
               "favicon download stays on the website origin and preserves its port")

        let itemWithFavicon = RadialMenuItem(kind: .url, name: "Site", payload: "https://example.com", customIconData: samplePNG)
        let encodedFaviconData = RadialMenuSupport.encode([itemWithFavicon])
        let decodedFaviconItem = RadialMenuSupport.decode(encodedFaviconData).first
        suite.expect(decodedFaviconItem?.customIconData == samplePNG,
               "customIconData survives encode and decode")

        let oversizedData = Data(repeating: 0xFF, count: 70_000)
        let itemWithOversizedIcon = RadialMenuItem(kind: .url, name: "Site", payload: "https://example.com", customIconData: oversizedData)
        let sanitizedOversized = RadialMenuSupport.sanitized([itemWithOversizedIcon]).first
        suite.expect(sanitizedOversized?.customIconData == nil,
               "sanitized drops oversized customIconData")

        let invalidImageData = Data([0x00, 0x01, 0x02, 0x03])
        let itemWithInvalidIcon = RadialMenuItem(kind: .url, name: "Site", payload: "https://example.com", customIconData: invalidImageData)
        let sanitizedInvalid = RadialMenuSupport.sanitized([itemWithInvalidIcon]).first
        suite.expect(sanitizedInvalid?.customIconData == nil,
               "sanitized drops corrupted customIconData that cannot form an NSImage")

        // MARK: Dock click with AX-blind apps (issue #200)

        suite.expect(DockClickSupport.effectiveHasUnminimized(unminimizedCount: 2,
                                                        minimizedCount: 0,
                                                        windowServerSeesWindows: false),
               "AX-visible windows count as always")
        suite.expect(DockClickSupport.effectiveHasUnminimized(unminimizedCount: 0,
                                                        minimizedCount: 0,
                                                        windowServerSeesWindows: true),
               "an AX-blind app with on-screen windows still minimizes")
        suite.expect(!DockClickSupport.effectiveHasUnminimized(unminimizedCount: 0,
                                                         minimizedCount: 3,
                                                         windowServerSeesWindows: true),
               "minimized-only apps keep the restore path")
        suite.expect(!DockClickSupport.effectiveHasUnminimized(unminimizedCount: 0,
                                                         minimizedCount: 0,
                                                         windowServerSeesWindows: false),
               "a truly windowless app passes the click through")
        suite.expect(!DockClickSupport.isDragMovement(from: CGPoint(x: 100, y: 100),
                                                to: CGPoint(x: 103, y: 103)),
               "click jitter stays a click")
        suite.expect(!DockClickSupport.isDragMovement(from: CGPoint(x: 100, y: 100),
                                                to: CGPoint(x: 106, y: 100)),
               "movement at the slop boundary still counts as a click")
        suite.expect(DockClickSupport.isDragMovement(from: CGPoint(x: 100, y: 100),
                                               to: CGPoint(x: 105, y: 105)),
               "a real drag crosses the slop and hands the press to the Dock")
        suite.expect(DockClickSupport.isDragMovement(from: CGPoint(x: 100, y: 100),
                                               to: CGPoint(x: 100, y: 93)),
               "vertical pulls count as drags too")

        // MARK: Dock click restore order (issue #357)

        // The AX array order is deliberately unhelpful in these cases: the
        // captured WindowServer stacking is what has to decide the outcome.
        suite.expect(DockClickSupport.restoreSequence(ids: [10, 20], frontToBack: [10, 20]) == [1, 0],
               "the window that was frontmost is restored last so it lands on top")
        suite.expect(DockClickSupport.restoreSequence(ids: [10, 20], frontToBack: [20, 10]) == [0, 1],
               "the batch follows the captured stacking, not the order it arrived in")
        suite.expect(DockClickSupport.restoreSequence(ids: [10, 20, 30], frontToBack: [20, 30, 10]) == [0, 2, 1],
               "a three window batch rebuilds the captured stacking bottom up")
        suite.expect(DockClickSupport.restoreSequence(ids: [10, 20, 10, 20], frontToBack: [10, 20]) == [1, 0],
               "the same window captured twice is restored once, in its captured slot")
        suite.expect(DockClickSupport.restoreSequence(ids: [10, 40], frontToBack: [10, 20]) == [1, 0],
               "a window missing from the capture counts as rearmost and restores first")
        suite.expect(DockClickSupport.restoreSequence(ids: [10], frontToBack: [10]) == [0],
               "a single window restores as itself")
        suite.expect(DockClickSupport.restoreSequence(ids: [], frontToBack: []).isEmpty,
               "an empty batch stays empty")
        suite.expect(DockClickSupport.restoreSequence(ids: [10, 20, 30],
                                                frontToBack: [],
                                                preferredFront: 20) == [0, 2, 1],
               "with no capture the app's main window is moved to the end")
        suite.expect(DockClickSupport.restoreSequence(ids: [10, 20], frontToBack: [], preferredFront: nil) == [0, 1],
               "with nothing to go on the batch keeps the order it arrived in")
        suite.expect(DockClickSupport.restoreSequence(ids: [nil, nil], frontToBack: []) == [0, 1],
               "unresolvable windows are never deduped away")

        // MARK: Dock tiles for apps that run as several processes

        func pid(of tile: String, in pairings: [DockTilePairing<String>]) -> pid_t? {
            pairings.first { $0.tile == tile }?.pid
        }
        // Listed newest first on purpose: the workspace's own order is what used
        // to decide this, and it must not.
        let twoInstances = [DockAppInstance(pid: 9123, launchTime: 200),
                            DockAppInstance(pid: 8566, launchTime: 100)]
        let firstLook = DockClickSupport.pairTiles(["left", "right"], instances: twoInstances, previous: [])
        suite.expect(pid(of: "left", in: firstLook) == 8566,
                     "on a first look the first tile means the oldest instance, not the first one listed")
        suite.expect(pid(of: "right", in: firstLook) == 9123,
                     "on a first look the second tile means the next instance by launch time")
        suite.expect(DockClickSupport.pairTiles(["only"], instances: [DockAppInstance(pid: 42, launchTime: 1)],
                                                previous: []) == [DockTilePairing(tile: "only", pid: 42, launchTime: 1)],
                     "an ordinary single process app pairs its one tile with itself")
        suite.expect(DockClickSupport.pairTiles(["left"], instances: [], previous: []).isEmpty,
                     "a tile whose app is not running pairs with nothing")

        // A dragged tile comes back as a new element; the one that stayed put
        // keeps its element. The Dock keeps both bound to their processes.
        let afterDrag = DockClickSupport.pairTiles(["dragged", "left"], instances: twoInstances,
                                                   previous: firstLook)
        suite.expect(pid(of: "left", in: afterDrag) == 8566,
                     "a tile that stayed put keeps its process after another tile moves past it")
        suite.expect(pid(of: "dragged", in: afterDrag) == 9123,
                     "a dragged tile, back as a new element, keeps the process whose tile went away")

        let afterQuit = DockClickSupport.pairTiles(["left", "right"],
                                                   instances: [DockAppInstance(pid: 8566, launchTime: 100),
                                                               DockAppInstance(pid: 7001, launchTime: 300)],
                                                   previous: firstLook)
        suite.expect(pid(of: "left", in: afterQuit) == 8566 && pid(of: "right", in: afterQuit) == 7001,
                     "a tile whose process quit goes to the instance that has no tile yet")
        suite.expect(pid(of: "right", in: DockClickSupport.pairTiles(
                        ["left", "right"], instances: [DockAppInstance(pid: 8566, launchTime: 100)],
                        previous: firstLook)) == nil,
                     "a tile with no instance left to take stays unpaired, so the click goes to the Dock")

        // The system hands a pid to a new process once the old one is gone. A
        // remembered pairing only holds for the process it was made with.
        let reusedPID = DockClickSupport.pairTiles(
            ["pinned", "extra"],
            instances: [DockAppInstance(pid: 300, launchTime: 500),
                        DockAppInstance(pid: 100, launchTime: 900)],
            previous: [DockTilePairing(tile: "pinned", pid: 100, launchTime: 100)])
        suite.expect(pid(of: "pinned", in: reusedPID) == 300 && pid(of: "extra", in: reusedPID) == 100,
                     "a tile paired with a process that quit does not pass to a new one reusing its pid")

        // A partial read cannot tell a missed tile from one that went away.
        let partialRead = DockClickSupport.pairTiles(["left", "new"], instances: twoInstances + [
            DockAppInstance(pid: 7001, launchTime: 300)], previous: firstLook, complete: false)
        suite.expect(pid(of: "left", in: partialRead) == 8566,
                     "a partial read keeps a pairing that still holds")
        suite.expect(pid(of: "new", in: partialRead) == nil,
                     "a partial read pairs no new tile, so it cannot take the process of a tile it missed")

        // While an instance launches or quits, its tile and its process come
        // and go at different moments, and an order taken then would be
        // remembered wrong.
        let threeInstances = [DockAppInstance(pid: 30, launchTime: 300),
                              DockAppInstance(pid: 10, launchTime: 100),
                              DockAppInstance(pid: 20, launchTime: 200)]
        let twoTiles = DockClickSupport.pairTiles(["left", "right"], instances: threeInstances, previous: [])
        suite.expect(pid(of: "left", in: twoTiles) == nil && pid(of: "right", in: twoTiles) == nil,
                     "an instance whose tile has not appeared yet stops tiles pairing by order")
        let quitting = DockClickSupport.pairTiles(["a", "b", "c"],
                                                  instances: [DockAppInstance(pid: 20, launchTime: 200),
                                                              DockAppInstance(pid: 30, launchTime: 300)],
                                                  previous: [])
        suite.expect(quitting.isEmpty,
                     "a tile still showing an instance that just quit stops tiles pairing by order")
        let keptWhileQuitting = DockClickSupport.pairTiles(["left", "right", "late"], instances: twoInstances,
                                                           previous: firstLook)
        suite.expect(pid(of: "left", in: keptWhileQuitting) == 8566 && pid(of: "late", in: keptWhileQuitting) == nil,
                     "pairings that still hold keep working while the counts differ")
        suite.expect(!DockClickSupport.canPairByOrder(tileCount: 3, instanceCount: 2, complete: true)
                        && !DockClickSupport.canPairByOrder(tileCount: 2, instanceCount: 2, complete: false)
                        && DockClickSupport.canPairByOrder(tileCount: 2, instanceCount: 2, complete: true),
                     "only a whole read with as many running tiles as instances is remembered")

        suite.expect(pid(of: "middle", in: DockClickSupport.pairTiles(
                        ["left", "middle", "right"],
                        instances: [DockAppInstance(pid: 300, launchTime: 100),
                                    DockAppInstance(pid: 100, launchTime: 100),
                                    DockAppInstance(pid: 200, launchTime: 100)],
                        previous: [])) == 200,
                     "instances sharing a launch time keep a stable order by pid")
        suite.expect(pid(of: "left", in: DockClickSupport.pairTiles(
                        ["left", "right"],
                        instances: [DockAppInstance(pid: 700, launchTime: 50),
                                    DockAppInstance(pid: 600, launchTime: nil)],
                        previous: [])) == 600,
                     "an instance with no launch time sorts oldest and keeps the first tile")
        suite.expect(pid(of: "right", in: DockClickSupport.pairTiles(
                        ["left", "right"],
                        instances: [DockAppInstance(pid: 700, launchTime: nil),
                                    DockAppInstance(pid: 600, launchTime: nil)],
                        previous: [])) == 700,
                     "with no launch times at all pid order stands in for launch order")

        // An instance started by running its executable directly has no
        // launch date; its process start time keeps it in its real place.
        let openedEarlier = DockClickSupport.launchTime(
            processStartMicroseconds: nil, launchDate: Date(timeIntervalSince1970: 1_700_000_000))
        let startedDirectlyLater = DockClickSupport.launchTime(
            processStartMicroseconds: 1_700_000_060_000_000, launchDate: nil)
        suite.expect(pid(of: "left", in: DockClickSupport.pairTiles(
                        ["left", "right"],
                        instances: [DockAppInstance(pid: 2, launchTime: startedDirectlyLater),
                                    DockAppInstance(pid: 1, launchTime: openedEarlier)],
                        previous: [])) == 1,
                     "a newer instance started without Launch Services does not take the first tile")
        suite.expect(DockClickSupport.launchTime(
                        processStartMicroseconds: 1_700_000_000_500_000,
                        launchDate: Date(timeIntervalSince1970: 1_800_000_000))
                        == Date(timeIntervalSince1970: 1_700_000_000.5).timeIntervalSinceReferenceDate,
                     "the process start time wins over the launch date and keeps its microseconds")
        suite.expect(DockClickSupport.launchTime(processStartMicroseconds: nil, launchDate: nil) == nil,
                     "an instance with neither time stays unknown")

        // A tile kept in the Dock after its instance quit stays next to the
        // tile of the instance left, reading not running.
        var otherTilesRead = false
        let runningTile = DockClickSupport.soleInstanceIsBehindTile(
            tileReadsRunning: true, anotherTileReadsRunning: { otherTilesRead = true; return true })
        suite.expect(runningTile && !otherTilesRead,
                     "a tile that reads running stands for the one instance, with no read of the other tiles")
        suite.expect(!DockClickSupport.soleInstanceIsBehindTile(tileReadsRunning: false,
                                                                anotherTileReadsRunning: { true }),
                     "a tile kept after its instance quit leaves the instance left to that instance's tile")
        suite.expect(DockClickSupport.soleInstanceIsBehindTile(tileReadsRunning: false,
                                                               anotherTileReadsRunning: { false }),
                     "a tile that reads not running keeps the one instance while no other tile reads running")

        // MARK: Quick toggles

        suite.expect(QuickTogglesSupport.emptyTrashSource == "tell application \"Finder\" to empty trash",
               "the Trash script asks the Finder and nothing else")
        suite.expect(QuickTogglesSupport.isPermissionError(-1743)
                && QuickTogglesSupport.isPermissionError(-1744),
               "both Apple Event consent errors read as a permission problem")
        suite.expect(!QuickTogglesSupport.isPermissionError(-1728)
                && !QuickTogglesSupport.isPermissionError(nil),
               "other script errors and success never read as a permission problem")
        suite.expect(QuickTogglesSupport.finderFlag(true, default: false)
                && !QuickTogglesSupport.finderFlag(false, default: true),
               "real booleans win over the default")
        suite.expect(QuickTogglesSupport.finderFlag("YES", default: false)
                && QuickTogglesSupport.finderFlag("true", default: false)
                && QuickTogglesSupport.finderFlag("1", default: false),
               "legacy YES, true and 1 strings read as on")
        suite.expect(!QuickTogglesSupport.finderFlag("NO", default: true)
                && !QuickTogglesSupport.finderFlag("false", default: true)
                && !QuickTogglesSupport.finderFlag("0", default: true),
               "legacy NO, false and 0 strings read as off")
        suite.expect(QuickTogglesSupport.finderFlag(NSNumber(value: 1), default: false)
                && !QuickTogglesSupport.finderFlag(NSNumber(value: 0), default: true),
               "numeric preference values read by their truthiness")
        suite.expect(QuickTogglesSupport.finderFlag(nil, default: true)
                && !QuickTogglesSupport.finderFlag(nil, default: false)
                && QuickTogglesSupport.finderFlag("maybe", default: true),
               "absent or unreadable values fall back to the given default")
        suite.expect(QuickTogglesSupport.shouldOfferEject(isInternal: false, isRemovable: true,
                                                    isEjectable: false, isLocal: true,
                                                    isRootFileSystem: false)
                && QuickTogglesSupport.shouldOfferEject(isInternal: false, isRemovable: false,
                                                        isEjectable: true, isLocal: true,
                                                        isRootFileSystem: false),
               "external removable or ejectable local volumes are offered")
        suite.expect(QuickTogglesSupport.shouldOfferEject(isInternal: false, isRemovable: false,
                                                    isEjectable: false, isLocal: true,
                                                    isRootFileSystem: false),
               "an external drive with fixed media is offered, the common desk drive")
        suite.expect(QuickTogglesSupport.shouldOfferEject(isInternal: true, isRemovable: true,
                                                    isEjectable: true, isLocal: true,
                                                    isRootFileSystem: false),
               "media that comes out of an internal reader is offered")
        suite.expect(!QuickTogglesSupport.shouldOfferEject(isInternal: true, isRemovable: false,
                                                     isEjectable: false, isLocal: true,
                                                     isRootFileSystem: false),
               "internal fixed drives are never ejected")
        suite.expect(!QuickTogglesSupport.shouldOfferEject(isInternal: false, isRemovable: true,
                                                     isEjectable: true, isLocal: false,
                                                     isRootFileSystem: false),
               "network volumes are never ejected")
        suite.expect(!QuickTogglesSupport.shouldOfferEject(isInternal: false, isRemovable: true,
                                                     isEjectable: true, isLocal: true,
                                                     isRootFileSystem: true),
               "the volume the Mac booted from is never ejected, even on an external drive")
        suite.expect(!QuickTogglesSupport.shouldOfferEject(isInternal: false, isRemovable: false,
                                                     isEjectable: true, isLocal: true,
                                                     isRootFileSystem: false,
                                                     volumeName: "Time Machine",
                                                     excludedVolumes: ["time machine"]),
               "a volume matching an excluded name case-insensitively is not offered for eject")
        suite.expect(!QuickTogglesSupport.shouldOfferEject(isInternal: false, isRemovable: true,
                                                     isEjectable: true, isLocal: true,
                                                     isRootFileSystem: false,
                                                     volumeName: "SD Card",
                                                     volumeUUID: "1234-5678-ABCD",
                                                     excludedVolumes: ["1234-5678-abcd"]),
               "a volume matching an excluded UUID is not offered for eject")
        suite.expect(QuickTogglesSupport.shouldOfferEject(isInternal: false, isRemovable: true,
                                                    isEjectable: true, isLocal: true,
                                                    isRootFileSystem: false,
                                                    volumeName: "USB Flash",
                                                    excludedVolumes: ["Time Machine"]),
               "a volume not on the exclusion list is offered for eject")
        suite.expect(Defaults.sanitizedDiskExclusionList(["  Backup  ", "backup", "", "  ", "Photos", "PHOTOS"])
                == ["Backup", "Photos"],
               "sanitized disk exclusion list trims and deduplicates case-insensitively")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.diskEjectExcludedVolumes] is [String],
               "disk eject exclusions are registered as an empty string array")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.diskEjectExcludedVolumes),
               "disk eject exclusions travel in backups")

        // MARK: A sleeping clock
        for shareService in ["Sources/Vorssaint/Services/QuickTools/ScreenshotShareService.swift",
                             "Sources/Vorssaint/Services/Recorder/RecordingShareService.swift"] {
            let shareCode = ((try? String(contentsOfFile: shareService, encoding: .utf8)) ?? "")
                .components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            suite.expect(shareCode.contains("NSWorkspace.didWakeNotification"),
                   "\(shareService) recomputes share link expiry on wake, which its sleeping clock missed")
        }

        // The confirmation HUD is a hand-laid AppKit panel, so its width is
        // pinned as source shape. It used to be a fixed 300pt, which clipped
        // the longer translations. Sizing it from a separate
        // NSString measurement of the same text would leave whatever inset
        // the label's cell adds unaccounted for -- the labels have to be the
        // ones asked.
        let quitHUDSource = (try? String(
            contentsOfFile: "Sources/Vorssaint/UI/QuitProtection/QuitProtectionHUD.swift",
            encoding: .utf8)) ?? ""
        suite.expect(quitHUDSource.count > 1_000,
               "the quit protection HUD source is readable (\(quitHUDSource.count) bytes)")
        let quitHUDCode = quitHUDSource
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(quitHUDCode.contains("title.fittingSize.width")
                && quitHUDCode.contains("detail.fittingSize.width"),
               "the confirmation HUD takes its width from the labels that draw the text")
        suite.expect(!quitHUDCode.contains("size(withAttributes:"),
               "the confirmation HUD does not size itself from a separate text measurement")
        let quitHUDShow = quitHUDCode
            .components(separatedBy: "func show(title: String, detail: String").last ?? ""
        let quitHUDShowBody = quitHUDShow.components(separatedBy: "\n    func ").first ?? ""
        if let filled = quitHUDShowBody.range(of: "content.update("),
           let sized = quitHUDShowBody.range(of: "fittingSize(content)"),
           let applied = quitHUDShowBody.range(of: "setContentSize(size)") {
            suite.expect(filled.lowerBound < sized.lowerBound && sized.lowerBound < applied.lowerBound,
                   "the confirmation HUD fills its labels, then measures them, then resizes")
        } else {
            suite.expect(false,
                   "the confirmation HUD's show() fills the labels, measures them and resizes")
        }
        // MARK: A dropped identifier
        suite.expect(QuickTogglesSupport.isExcluded(volumeName: "SD Card",
                                              volumeUUID: "1234-5678-ABCD",
                                              mountPath: "/Volumes/SD Card",
                                              excludedVolumes: ["1234-5678-abcd"])
                && !QuickTogglesSupport.isExcluded(volumeName: "SD Card",
                                                   volumeUUID: nil,
                                                   mountPath: "/Volumes/SD Card",
                                                   excludedVolumes: ["1234-5678-abcd"]),
               "an excluded volume UUID is honoured only when the caller hands the UUID over")
        let diskExclusionsListCode = ((try? String(
            contentsOfFile: "Sources/Vorssaint/UI/Settings/DiskExclusionsList.swift",
            encoding: .utf8)) ?? "").components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
        suite.expect(diskExclusionsListCode.contains(".volumeUUIDStringKey")
                && diskExclusionsListCode.contains("QuickTogglesSupport.isExcluded("),
               "the exclusions picker asks the shared exclusion test, UUID included, not a name-only one")

    }
}
