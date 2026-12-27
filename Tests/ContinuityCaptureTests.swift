// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Carbon.HIToolbox
import Foundation

enum ContinuityCaptureTests {
    static func run(_ suite: TestSuite) {
        let shortcut = GlobalShortcut.continuityCaptureDefault
        suite.expect(shortcut == GlobalShortcut(keyCode: Int64(kVK_ANSI_I),
                                                modifiers: [.control, .option, .shift, .command]),
                     "Continuity Capture uses a dedicated shifted default")
        suite.expect(shortcut != .notchDefault
                     && GlobalShortcutRole.continuityCapture.defaultShortcut == shortcut,
                     "the iPhone shortcut no longer collides with Dynamic Island")
        suite.expect(Set(GlobalShortcutRole.allCases.map(\.defaultShortcut)).count
                        == GlobalShortcutRole.allCases.count,
                     "every global shortcut role keeps a unique default combination")

        var storedDefaults: [String: String] = [:]
        for role in GlobalShortcutRole.allCases {
            storedDefaults[role.storageKey] = role.defaultShortcut.storageValue
        }
        suite.expect(GlobalShortcutRole.conflict(for: shortcut,
                                                 excluding: .continuityCapture,
                                                 isOn: { _ in true },
                                                 isAvailable: { _ in true },
                                                 includeInactive: true,
                                                 radialMenuShortcuts: { [] },
                                                 storedValue: { storedDefaults[$0] }) == nil,
                     "enabling Continuity Capture beside every other role has no duplicate shortcut")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.continuityCaptureShortcut] as? String
                        == shortcut.storageValue
                     && Defaults.registeredDefaults[DefaultsKey.continuityCaptureShortcutEnabled]
                        as? Bool == false
                     && Defaults.registeredDefaults[DefaultsKey.continuityCaptureAutoPasteEnabled]
                        as? Bool == true,
                     "the repaired shortcut and capture preferences are registered defaults")

        let continuitySourcePath = "Sources/Vorssaint/Services/QuickTools/ContinuityCaptureService.swift"
        let continuitySource = (try? String(contentsOfFile: continuitySourcePath, encoding: .utf8)) ?? ""
        func literalHotkeyIDs(in source: String) -> [Int] {
            let pattern = #"QuickToolHotkey\(id:\s*(\d+)\)"#
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            let range = NSRange(source.startIndex..., in: source)
            return regex.matches(in: source, range: range).compactMap {
                Range($0.range(at: 1), in: source).flatMap { Int(source[$0]) }
            }
        }
        let ownHotkeyIDs = literalHotkeyIDs(in: continuitySource)
        var otherHotkeyIDs: Set<Int> = []
        if let enumerator = FileManager.default.enumerator(atPath: "Sources/Vorssaint") {
            for case let relativePath as String in enumerator where relativePath.hasSuffix(".swift") {
                let fullPath = "Sources/Vorssaint/" + relativePath
                guard fullPath != continuitySourcePath,
                      let source = try? String(contentsOfFile: fullPath, encoding: .utf8)
                else { continue }
                otherHotkeyIDs.formUnion(literalHotkeyIDs(in: source))
            }
        }
        suite.expect(ownHotkeyIDs.count == 1
                        && ownHotkeyIDs.allSatisfy { !otherHotkeyIDs.contains($0) },
                     "Continuity Capture keeps its Carbon hotkey id distinct from every other service")

        let ownPID: pid_t = 100
        let externalPID: pid_t = 200
        let activeExternal = ContinuityCaptureTarget(processIdentifier: externalPID,
                                                     isTerminated: false)
        suite.expect(ContinuityCapturePolicy.isEligibleTarget(activeExternal,
                                                              ownProcessIdentifier: ownPID)
                        && !ContinuityCapturePolicy.isEligibleTarget(
                            ContinuityCaptureTarget(processIdentifier: ownPID,
                                                    isTerminated: false),
                            ownProcessIdentifier: ownPID
                        )
                        && !ContinuityCapturePolicy.isEligibleTarget(
                            ContinuityCaptureTarget(processIdentifier: externalPID,
                                                    isTerminated: true),
                            ownProcessIdentifier: ownPID
                        )
                        && !ContinuityCapturePolicy.isEligibleTarget(nil,
                                                                     ownProcessIdentifier: ownPID),
                     "only a running external application is an eligible paste destination")

        suite.expect(ContinuityCapturePolicy.canAutoPaste(expectedChangeCount: 41,
                                                          currentChangeCount: 41,
                                                          target: activeExternal,
                                                          frontmostProcessIdentifier: externalPID),
                     "the bound generation and frontmost target allow auto-paste")
        suite.expect(!ContinuityCapturePolicy.canAutoPaste(expectedChangeCount: 41,
                                                           currentChangeCount: 42,
                                                           target: activeExternal,
                                                           frontmostProcessIdentifier: externalPID)
                     && !ContinuityCapturePolicy.canAutoPaste(expectedChangeCount: 41,
                                                              currentChangeCount: 41,
                                                              target: activeExternal,
                                                              frontmostProcessIdentifier: ownPID)
                     && !ContinuityCapturePolicy.canAutoPaste(expectedChangeCount: 41,
                                                              currentChangeCount: 41,
                                                              target: activeExternal,
                                                              frontmostProcessIdentifier: nil)
                     && !ContinuityCapturePolicy.canAutoPaste(
                        expectedChangeCount: 41,
                        currentChangeCount: 41,
                        target: ContinuityCaptureTarget(processIdentifier: externalPID,
                                                        isTerminated: true),
                        frontmostProcessIdentifier: externalPID
                     ),
                     "a newer clipboard, focus change or terminated target cancels auto-paste")

        var events: [String] = []
        var generation = 7
        let failedReceipt = ContinuityCaptureClipboardWriter.store(
            clear: { events.append("clear"); generation += 1 },
            write: { events.append("write"); generation += 1; return false },
            markSource: { events.append("source"); generation += 1 },
            changeCount: { events.append("count"); return generation }
        )
        suite.expect(failedReceipt == nil && events == ["clear", "write"],
                     "a failed image write yields no receipt, source mark or success generation")

        events = []
        generation = 7
        let receipt = ContinuityCaptureClipboardWriter.store(
            clear: { events.append("clear"); generation += 1 },
            write: { events.append("write"); generation += 1; return true },
            markSource: { events.append("source"); generation += 1 },
            changeCount: { events.append("count"); return generation }
        )
        suite.expect(receipt == 10 && events == ["clear", "write", "source", "count"],
                     "a successful image write returns the generation after its source mark")
    }
}
