// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import CryptoKit
import Foundation

/// What Agent Lock keeps to recognize its PIN and the recovery answers:
/// salted SHA-256 digests, never the PIN or the answers themselves.
///
/// No hash makes a four-digit PIN resist offline guessing, so the digests
/// only keep the answers out of plain sight. The PIN guards the overlay from
/// someone at the keyboard; the value stays in this user's preferences and
/// never travels in a settings backup.
struct AgentLockCredentials: Codable, Equatable {
    static let pinLength = 4
    static let questionCount = 5

    let salt: String
    let pinDigest: String
    let answerDigests: [String]

    /// nil unless `isComplete` accepts the PIN and answers. A question left
    /// blank keeps an empty digest, which no answer matches.
    init?(pin: String, answers: [String], salt: String = UUID().uuidString) {
        guard Self.isComplete(pin: pin, answers: answers) else { return nil }
        self.init(salt: salt,
                  pinDigest: Self.digest("pin", pin, salt: salt),
                  answerDigests: answers.indices.map {
                      let answer = Self.normalized(answers[$0])
                      return answer.isEmpty ? "" : Self.digest("answer\($0)", answer, salt: salt)
                  })
    }

    private init(salt: String, pinDigest: String, answerDigests: [String]) {
        self.salt = salt
        self.pinDigest = pinDigest
        self.answerDigests = answerDigests
    }

    /// Four ASCII digits, and at least one answer that still has a letter or
    /// digit once it is normalized: any one answered question can reset the PIN.
    static func isComplete(pin: String, answers: [String]) -> Bool {
        isValidPIN(pin) && answers.count == questionCount
            && answers.contains { !normalized($0).isEmpty }
    }

    /// The questions the lock may ask, in order: the ones with a saved answer.
    var answeredQuestions: [Int] {
        answerDigests.indices.filter { !answerDigests[$0].isEmpty }
    }

    static func isValidPIN(_ pin: String) -> Bool {
        pin.count == pinLength && pin.allSatisfy { ("0"..."9").contains($0) }
    }

    func matchesPIN(_ pin: String) -> Bool {
        Self.digest("pin", pin, salt: salt) == pinDigest
    }

    func matchesAnswer(_ answer: String, question: Int) -> Bool {
        let answer = Self.normalized(answer)
        return !answer.isEmpty && answerDigests.indices.contains(question)
            && Self.digest("answer\(question)", answer, salt: salt) == answerDigests[question]
    }

    /// The same answers with a new PIN, after a recovery answer matched.
    func replacingPIN(_ pin: String) -> AgentLockCredentials? {
        guard Self.isValidPIN(pin) else { return nil }
        return AgentLockCredentials(salt: salt, pinDigest: Self.digest("pin", pin, salt: salt),
                                    answerDigests: answerDigests)
    }

    /// Case, accents, width, spaces and punctuation never decide a match, so
    /// " São Paulo!" and "sao paulo" are the same answer. The lock reads keys
    /// without an input method, which cannot add the accents an answer was
    /// saved with in Settings.
    static func normalized(_ answer: String) -> String {
        let folded = answer.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                    locale: nil)
        return String(String.UnicodeScalarView(folded.unicodeScalars.filter(CharacterSet.alphanumerics.contains)))
    }

    private static func digest(_ purpose: String, _ value: String, salt: String) -> String {
        SHA256.hash(data: Data("\(purpose):\(salt):\(value)".utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

extension AgentLockCredentials {
    /// nil until a PIN and answers are saved on this Mac.
    static func load(from defaults: UserDefaults = .standard) -> AgentLockCredentials? {
        defaults.data(forKey: DefaultsKey.agentLockCredentials)
            .flatMap { try? JSONDecoder().decode(AgentLockCredentials.self, from: $0) }
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: DefaultsKey.agentLockCredentials)
    }
}

/// What the Agent Lock overlay asks for, fed by the keys the lock's tap
/// swallows. Only a matching PIN unlocks, or one matching recovery answer
/// followed by a new PIN typed twice. Kept apart from the tap so every path
/// can be tested without a window.
struct AgentLockEntry: Equatable {
    enum Step: Equatable {
        case pin
        case answer(question: Int)
        case newPIN
        case confirmPIN(String)
    }

    enum Notice: Equatable { case none, wrongPIN, wrongAnswer, mismatch }

    enum Outcome: Equatable {
        case stay
        case unlock
        case unlockWithNewPIN(String)
    }

    /// Every fifth wrong PIN or answer in a row pauses the lock, starting at
    /// half a minute and doubling up to an hour: a typo costs little, while
    /// trying all 10,000 PINs is out of reach.
    static let attemptsBeforePause = 5
    static let firstPause: TimeInterval = 30
    static let longestPause: TimeInterval = 3600
    static let longestAnswer = 64

    /// The questions with a saved answer; only these are asked.
    let questions: [Int]
    private(set) var step = Step.pin
    private(set) var typed = ""
    private(set) var notice = Notice.none
    /// Monotonic time before which keys are ignored.
    private(set) var pausedUntil: TimeInterval = 0
    private var failures = 0
    private var pauses = 0

    init(questions: [Int] = Array(0..<AgentLockCredentials.questionCount)) {
        self.questions = questions
    }

    var wantsDigits: Bool {
        if case .answer = step { return false }
        return true
    }

    /// `keyCode` names the key; `characters` is what it types in the current
    /// layout and is only used for answers. Digits come from the key position,
    /// so the number row enters digits on every layout, AZERTY included.
    mutating func press(keyCode: Int, characters: String, at time: TimeInterval,
                        credentials: AgentLockCredentials) -> Outcome {
        guard time >= pausedUntil else { return .stay }
        switch keyCode {
        case kVK_Delete, kVK_ForwardDelete:
            if !typed.isEmpty { typed.removeLast() }
            return .stay
        case kVK_Escape:
            cancel()
            return .stay
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard case .answer(let question) = step else { return .stay }
            return submitAnswer(question: question, at: time, credentials: credentials)
        default:
            break
        }
        if wantsDigits {
            guard let digit = Self.digits[keyCode] else { return .stay }
            typed.append(digit)
            notice = .none
            return typed.count == AgentLockCredentials.pinLength
                ? completePIN(at: time, credentials: credentials) : .stay
        }
        let text = characters.filter { $0.unicodeScalars.allSatisfy(Self.isTypable) }
        guard !text.isEmpty, typed.count + text.count <= Self.longestAnswer else { return .stay }
        typed += text
        notice = .none
        return .stay
    }

    /// "Forgot PIN?" asks the first answered question.
    mutating func forgotPIN() {
        guard step == .pin, let first = questions.first else { return }
        step = .answer(question: first)
        typed = ""
        notice = .none
    }

    /// Any answered question can reset the PIN, so the user may pick.
    mutating func nextQuestion() {
        guard case .answer(let question) = step,
              let index = questions.firstIndex(of: question) else { return }
        step = .answer(question: questions[(index + 1) % questions.count])
        typed = ""
        notice = .none
    }

    /// Escape or Back. A matched answer is never thrown away: cancelling a
    /// new PIN only starts that PIN over.
    mutating func cancel() {
        switch step {
        case .pin, .newPIN: break
        case .answer: step = .pin
        case .confirmPIN: step = .newPIN
        }
        typed = ""
        notice = .none
    }

    private mutating func completePIN(at time: TimeInterval, credentials: AgentLockCredentials) -> Outcome {
        let pin = typed
        typed = ""
        switch step {
        case .pin:
            if credentials.matchesPIN(pin) { return .unlock }
            fail(.wrongPIN, at: time)
        case .newPIN:
            step = .confirmPIN(pin)
        case .confirmPIN(let first):
            if pin == first { return .unlockWithNewPIN(pin) }
            step = .newPIN
            notice = .mismatch
        case .answer:
            break
        }
        return .stay
    }

    private mutating func submitAnswer(question: Int, at time: TimeInterval,
                                       credentials: AgentLockCredentials) -> Outcome {
        // Return on an empty field is not a guess.
        guard !AgentLockCredentials.normalized(typed).isEmpty else { return .stay }
        let answer = typed
        typed = ""
        guard credentials.matchesAnswer(answer, question: question) else {
            fail(.wrongAnswer, at: time)
            return .stay
        }
        step = .newPIN
        notice = .none
        failures = 0
        return .stay
    }

    private mutating func fail(_ notice: Notice, at time: TimeInterval) {
        self.notice = notice
        failures += 1
        guard failures % Self.attemptsBeforePause == 0 else { return }
        pausedUntil = time + min(Self.firstPause * pow(2, Double(pauses)), Self.longestPause)
        pauses += 1
    }

    private static let digits: [Int: Character] = [
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
        kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Keypad0: "0", kVK_ANSI_Keypad1: "1", kVK_ANSI_Keypad2: "2", kVK_ANSI_Keypad3: "3",
        kVK_ANSI_Keypad4: "4", kVK_ANSI_Keypad5: "5", kVK_ANSI_Keypad6: "6", kVK_ANSI_Keypad7: "7",
        kVK_ANSI_Keypad8: "8", kVK_ANSI_Keypad9: "9",
    ]

    /// Control characters and the private-use codes AppKit gives arrows and
    /// function keys never become part of an answer.
    private static func isTypable(_ scalar: Unicode.Scalar) -> Bool {
        !CharacterSet.controlCharacters.contains(scalar) && !(0xE000...0xF8FF).contains(scalar.value)
    }
}
