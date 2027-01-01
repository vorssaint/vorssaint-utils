// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum VoiceTypingTests {
static func run(_ suite: TestSuite) {
    doubleTap(suite)
    parsing(suite)
    matching(suite)
    replacements(suite)
    history(suite)
    keys(suite)
    scratching(suite)
    pasting(suite)
    scratchMemory(suite)
}

private static func scratching(_ suite: TestSuite) {
    let actions = { (u: String) in VoiceTypingSupport.actions(for: u) }
    suite.expect(actions("scratch that") == [.scratch] && actions("Scratch that.") == [.scratch]
                 && actions("um, scratch that") == [.scratch], "scratch that alone is a command")
    suite.expect(actions("I said scratch that idea") == [.type("I said scratch that idea")], "scratch that inside a sentence is text")
    suite.expect(VoiceTypingSupport.actions(for: "scratch that", commands: false) == [.type("scratch that")],
                 "with voice commands off, scratch that is typed")
    let last = TypedUtterance(text: "Running late", appPID: 42)
    suite.expect(VoiceTypingSupport.scratchDeleteCount(last: last, frontmostPID: 42) == 13, "deletes the text and its trailing space")
    suite.expect(VoiceTypingSupport.scratchDeleteCount(last: last, frontmostPID: 7) == nil, "another app in front: nothing to scratch")
    suite.expect(VoiceTypingSupport.scratchDeleteCount(last: nil, frontmostPID: 42) == nil, "nothing typed yet: nothing to scratch")
    suite.expect(VoiceTypingSupport.scratchDeleteCount(last: TypedUtterance(text: "café 👍", appPID: 1), frontmostPID: 1) == 7,
                 "counts characters as the Delete key sees them")
}

private static func scratchMemory(_ suite: TestSuite) {
    let said = TypedUtterance(text: "Running late", appPID: 42)
    var memory = ScratchMemory()
    memory.inserting(said)
    suite.expect(memory.takeDeleteCount(frontmostPID: 42) == nil, "text still being inserted is not scratchable")
    memory.landed()
    suite.expect(memory.takeDeleteCount(frontmostPID: 42) == 13, "text that landed is scratchable")
    suite.expect(memory.takeDeleteCount(frontmostPID: 42) == nil, "a second scratch finds nothing")

    var failed = ScratchMemory()
    failed.inserting(said)
    failed.failed()
    failed.landed()
    suite.expect(failed.takeDeleteCount(frontmostPID: 42) == nil, "a failed insert is never scratchable")

    var typedByHand = ScratchMemory()
    typedByHand.inserting(said)
    typedByHand.landed()
    typedByHand.userInput(duringOurInsert: false)
    suite.expect(typedByHand.takeDeleteCount(frontmostPID: 42) == nil, "a key or click of the person's own forgets the last utterance")

    var ownKeys = ScratchMemory()
    ownKeys.inserting(said)
    ownKeys.userInput(duringOurInsert: true)
    ownKeys.landed()
    suite.expect(ownKeys.takeDeleteCount(frontmostPID: 42) == 13, "Voice Typing's own keystrokes do not count as the person's input")

    var forgotten = ScratchMemory()
    forgotten.inserting(said)
    forgotten.landed()
    forgotten.forget()
    suite.expect(forgotten.takeDeleteCount(frontmostPID: 42) == nil, "forget clears it, as after send it")
}

private static func pasting(_ suite: TestSuite) {
    let short = String(repeating: "a", count: 80), long = String(repeating: "a", count: 81)
    suite.expect(!VoiceTypingSupport.pastes(short, pasteSetting: false), "80 characters are typed")
    suite.expect(VoiceTypingSupport.pastes(long, pasteSetting: false), "81 characters are pasted")
    suite.expect(VoiceTypingSupport.pastes("hi", pasteSetting: true), "the Pasting setting always pastes")
}

private static func doubleTap(_ suite: TestSuite) {
    let ms: UInt64 = 1_000_000
    func detector() -> CommandDoubleTapDetector { CommandDoubleTapDetector(intervalMilliseconds: 400) }
    func tap(_ d: inout CommandDoubleTapDetector, _ down: UInt64, _ up: UInt64, other: Bool = false) -> Bool {
        _ = d.flagsChanged(commandDown: true, otherModifiersDown: other, timestamp: down * ms)
        return d.flagsChanged(commandDown: false, otherModifiersDown: false, timestamp: up * ms)
    }

    var d = detector()
    suite.expect(!tap(&d, 0, 50) && tap(&d, 200, 250), "two quick taps toggle")

    d = detector()
    suite.expect(!tap(&d, 0, 50) && !tap(&d, 600, 650), "taps further apart than the interval do not toggle")

    d = detector()
    _ = d.flagsChanged(commandDown: true, otherModifiersDown: false, timestamp: 0)
    d.keyPressed()
    _ = d.flagsChanged(commandDown: false, otherModifiersDown: false, timestamp: 50 * ms)
    suite.expect(!tap(&d, 200, 250), "⌘ plus a key is a shortcut, not a tap")

    d = detector()
    suite.expect(!tap(&d, 0, 50, other: true) && !tap(&d, 200, 250), "⌘⇧ is not a tap")

    d = detector()
    suite.expect(!tap(&d, 0, 900) && !tap(&d, 1000, 1050), "a long hold is not a tap and does not start a pair")

    d = detector()
    let first = tap(&d, 0, 50), second = tap(&d, 200, 250), third = tap(&d, 400, 450)
    suite.expect(!first && second && !third, "a toggle resets the pair")

    d = detector()
    _ = d.flagsChanged(commandDown: true, otherModifiersDown: false, timestamp: 0)
    _ = d.flagsChanged(commandDown: true, otherModifiersDown: true, timestamp: 20 * ms)
    _ = d.flagsChanged(commandDown: true, otherModifiersDown: false, timestamp: 30 * ms)
    _ = d.flagsChanged(commandDown: false, otherModifiersDown: false, timestamp: 50 * ms)
    suite.expect(!tap(&d, 200, 250), "a modifier pressed and released during a ⌘ press still spoils the tap")

    // ⌘Tab and ⌘Space never reach an app's key monitor; the hardware key state still records them.
    suite.expect(CommandDoubleTapDetector.keyWentDownDuringPress(secondsSinceLastKeyDown: 0.1, secondsSincePress: 0.2),
                 "a key swallowed by a system shortcut during the ⌘ press is seen")
    suite.expect(!CommandDoubleTapDetector.keyWentDownDuringPress(secondsSinceLastKeyDown: 5, secondsSincePress: 0.2),
                 "an earlier key press does not spoil a clean ⌘ tap")
}

private static func parsing(_ suite: TestSuite) {
    let clean = VoiceTypingSupport.clean
    let actions = { (utterance: String) in VoiceTypingSupport.actions(for: utterance) }
    suite.expect(clean("um so uh fix the tests") == "So fix the tests", "filler words are removed and the first letter capitalised")
    suite.expect(clean("") == "", "empty transcript stays empty")
    suite.expect(clean("umbrella") == "Umbrella", "a filler word is only removed as a whole word")
    suite.expect(!clean("line one\nline two").contains("\n"), "typed text never contains a newline")

    suite.expect(actions("send it") == [.pressReturn], "send it alone presses Return")
    suite.expect(actions("Send it.") == [.pressReturn], "case and trailing punctuation are ignored")
    suite.expect(actions("fix the tests send it") == [.type("fix the tests send it")], "send it inside a longer utterance is text")
    suite.expect(actions("I want to send it") == [.type("I want to send it")]
                 && actions("tomorrow") == [.type("tomorrow")], "paused speech never presses Return")
    suite.expect(actions("I want to send it tomorrow") == [.type("I want to send it tomorrow")], "send it mid-sentence is text")
    suite.expect(actions("new line") == [.newLine], "new line alone is Shift+Return")
    suite.expect(actions("stop listening") == [.stopListening], "stop listening alone stops")
    suite.expect(actions("stop listening please") == [.type("stop listening please")], "stop listening inside a sentence is text")
    suite.expect(actions("open Brave") == [.openApp("Brave")], "open opens an app")
    suite.expect(actions("switch to slack") == [.openApp("slack")], "switch to opens an app")
    suite.expect(actions("please open the file") == [.type("please open the file")], "open only counts as the first word")
    suite.expect(actions("open the door to my office and the hallway") == [.type("open the door to my office and the hallway")],
                 "a long sentence that starts with open is text")
    // Your dictation, 2026-11-18: this opened an app instead of being typed.
    suite.expect(actions("Open the GitHub pull request and check why the API tests are failing")
                 == [.type("Open the GitHub pull request and check why the API tests are failing")],
                 "dictating about opening something is not a command")
    suite.expect(actions("open Google Chrome") == [.openApp("Google Chrome")]
                 && actions("switch to Visual Studio Code") == [.openApp("Visual Studio Code")],
                 "an app name of up to three words is still a command")
    suite.expect(actions("um so fix it") == [.type("um so fix it")], "text is typed exactly as recognized")
    suite.expect(VoiceTypingSupport.actions(for: "send it", commands: false) == [.type("send it")]
                 && VoiceTypingSupport.actions(for: "open Safari", commands: false) == [.type("open Safari")],
                 "with voice commands off, every phrase is typed")

    suite.expect(actions("Send it.") == [.pressReturn] && actions("Open Safari.") == [.openApp("Safari")]
                 && actions("New line!") == [.newLine] && actions("Um, send it.") == [.pressReturn],
                 "recognizer punctuation and fillers never hide a command")
    suite.expect(!VoiceTypingSupport.exact("line one\nline two").contains("\n")
                 && VoiceTypingSupport.exact("  a   b ") == "a b", "typed text never contains a newline")
}

private static func matching(_ suite: TestSuite) {
    func app(_ name: String, _ used: TimeInterval? = nil) -> InstalledApp {
        InstalledApp(name: name, url: URL(fileURLWithPath: "/Applications/\(name).app"),
                     lastUsed: used.map { Date(timeIntervalSince1970: $0) })
    }
    let apps = ["Brave Browser", "Slack", "Visual Studio Code", "Google Chrome", "Google Chrome Canary"].map { app($0) }
    func match(_ spoken: String) -> String? { AppNameMatcher.bestMatch(for: spoken, in: apps)?.name }
    suite.expect(match("brave") == "Brave Browser", "brave matches Brave Browser")
    suite.expect(match("Slack") == "Slack", "Slack matches Slack")
    suite.expect(match("VS Code") == "Visual Studio Code", "VS Code matches by initials")
    suite.expect(match("chrome") == "Google Chrome", "chrome picks the closer name")
    suite.expect(match("chrome canary") == "Google Chrome Canary", "chrome canary picks Canary")
    suite.expect(match("the door to my office") == nil, "a sentence matches no app")
    let tied = [app("Notes", 10), app("Notes", 20)]
    suite.expect(AppNameMatcher.bestMatch(for: "notes", in: tied)?.lastUsed == Date(timeIntervalSince1970: 20),
                 "equal scores pick the most recently used")
}





private static func replacements(_ suite: TestSuite) {
    let fixes = [VoiceReplacement(heard: "cure index", type: "Kubernetes"),
                 VoiceReplacement(heard: "rahul", type: "Rahul"),
                 VoiceReplacement(heard: "", type: "ignored")]
    func fix(_ text: String) -> String { VoiceTypingSupport.applying(fixes, to: text) }
    suite.expect(fix("test the cure index deployment") == "test the Kubernetes deployment",
                 "a heard phrase becomes the word the person wants")
    suite.expect(fix("Test the Cure Index deployment.") == "Test the Kubernetes deployment.",
                 "matching ignores capital letters and keeps punctuation")
    suite.expect(fix("send it to rahul") == "send it to Rahul", "a single word is fixed too")
    suite.expect(fix("the rahulpur office") == "the rahulpur office", "only whole words are replaced")
    suite.expect(fix("nothing to fix") == "nothing to fix", "text without a match is unchanged")
    let stored = VoiceReplacement.encode(fixes)
    suite.expect(VoiceReplacement.decode(stored) == fixes && VoiceReplacement.decode("not json") == [],
                 "the list survives saving, and a damaged value reads as empty")
}

private static func history(_ suite: TestSuite) {
    var list = VoiceHistory()
    for i in 1...4 { list.add("message \(i)", at: Date(timeIntervalSince1970: Double(i)), limit: 3) }
    suite.expect(list.entries.map(\.text) == ["message 4", "message 3", "message 2"],
                 "newest first, and only the last few are kept")
    list.add("   ", at: Date(), limit: 3)
    suite.expect(list.entries.count == 3 && list.entries.first?.text == "message 4", "empty text is not kept")
    let stored = list.encoded()
    suite.expect(VoiceHistory(stored: stored) == list && VoiceHistory(stored: Data("x".utf8)).entries.isEmpty,
                 "history survives saving, and a damaged file reads as empty")
}

private static func keys(_ suite: TestSuite) {
    // Device flag bits macOS sets for the right-hand modifiers.
    let rightOption: UInt = 0x40, rightCommand: UInt = 0x10, leftOption: UInt = 0x20
    let option = NSEvent.ModifierFlags.option.rawValue, command = NSEvent.ModifierFlags.command.rawValue
    suite.expect(VoiceHoldKey.rightOption.isDown(rawFlags: option | rightOption)
                 && !VoiceHoldKey.rightOption.isDown(rawFlags: option | leftOption),
                 "only the right Option key counts, the left one keeps its normal job")
    suite.expect(VoiceHoldKey.rightCommand.isDown(rawFlags: command | rightCommand)
                 && VoiceHoldKey.fn.isDown(rawFlags: NSEvent.ModifierFlags.function.rawValue)
                 && !VoiceHoldKey.off.isDown(rawFlags: UInt.max), "Fn and right Command are seen; off never is")
    suite.expect(VoiceHoldKey.stored("bogus") == .off && VoiceToggleKey.stored(nil) == .command
                 && VoiceToggleKey.stored("option") == .option, "unknown stored keys read as the defaults")
    let flags: NSEvent.ModifierFlags = [.option, .shift]
    suite.expect(VoiceToggleKey.option.split(flags) == (true, true) && VoiceToggleKey.command.split(flags) == (false, true)
                 && VoiceToggleKey.option.split([.option]) == (true, false),
                 "the toggle key is told apart from the other modifiers held with it")
}
}
