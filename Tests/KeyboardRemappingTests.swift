// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import Carbon.HIToolbox

enum KeyboardRemappingTests {
    static func run(_ suite: TestSuite) {
        var press = KeyboardRemappingModifierPress()
        suite.expect(press.modifierChanged(keyCode: 55, held: .command) == nil
                     && press.modifierChanged(keyCode: 55, held: []) == 55,
                     "a modifier pressed and released alone is recorded")
        _ = press.modifierChanged(keyCode: 55, held: .command)
        press.keyPressed()
        suite.expect(press.modifierChanged(keyCode: 55, held: []) == nil,
                     "a modifier used with a key is not recorded as a key of its own")
        _ = press.modifierChanged(keyCode: 56, held: .shift)
        _ = press.modifierChanged(keyCode: 55, held: [.shift, .command])
        suite.expect(press.modifierChanged(keyCode: 55, held: .shift) == nil
                     && press.modifierChanged(keyCode: 56, held: []) == nil,
                     "two modifiers held together record neither")
        suite.expect(KeyboardRemappingTapStatus.afterTapCreation(succeeded: false) == .failed,
                     "failed event-tap creation produces an actionable failure status")
        suite.expect(KeyboardRemappingTapStatus.afterTapCreation(succeeded: true) == .active,
                     "successful event-tap creation produces an active status")
        for kind in KeyboardRemappingActionKind.allCases {
            let initial = KeyboardRemappingOutputAction.forKeyDown(kind, isInitial: true, isRepeat: false)
            suite.expect(initial == (kind == .keySequence ? .sendKeySequence
                : kind == .typeText ? .typeText
                : kind == .openLink ? .openLink
                : kind == .openApp ? .openApp : .consume),
                "initial key-down routes \(kind.rawValue) to its configured action")
        }
        suite.expect(KeyboardRemappingOutputAction.forKeyDown(.keySequence, isInitial: false, isRepeat: true)
                        == .sendKeySequence
                     && KeyboardRemappingOutputAction.forKeyDown(.typeText, isInitial: false, isRepeat: true)
                        == .typeText,
                     "held key repeats resend key sequences and typed text")
        suite.expect(KeyboardRemappingOutputAction.forKeyDown(.openLink, isInitial: false, isRepeat: true)
                        == .consume
                     && KeyboardRemappingOutputAction.forKeyDown(.openApp, isInitial: false, isRepeat: true)
                        == .consume
                     && KeyboardRemappingOutputAction.forKeyDown(.disabled, isInitial: false, isRepeat: true)
                        == .consume,
                     "held key repeats do not repeat one-shot app, link, or disabled actions")
        suite.expect(KeyboardRemappingOutputAction.forKeyDown(.keySequence, isInitial: false, isRepeat: false)
                        == .consume
                     && KeyboardRemappingOutputAction.shouldSuppressKeyUp(hasHeldMapping: true)
                     && !KeyboardRemappingOutputAction.shouldSuppressKeyUp(hasHeldMapping: false),
                     "non-repeat duplicate downs are ignored and only mapped key releases are swallowed")

        let globalRule = KeyboardRemappingRule(
            sourceKeyCode: 0,
            output: [KeyboardRemappingChord(keyCode: 11)]
        )
        let commandRule = KeyboardRemappingRule(
            sourceKeyCode: 0,
            sourceModifierMask: GlobalShortcutModifiers.command.rawValue,
            output: [KeyboardRemappingChord(
                keyCode: 7,
                modifierMask: GlobalShortcutModifiers.command.rawValue
            )]
        )
        let appRule = KeyboardRemappingRule(
            sourceKeyCode: 0,
            output: [KeyboardRemappingChord(keyCode: 8)],
            bundleIdentifier: "com.example.editor"
        )

        suite.expect(globalRule.isValid && commandRule.isValid && appRule.isValid,
                     "complete remapping rules validate")
        suite.expect(KeyboardRemappingConfig.matchingRule(
            keyCode: 0,
            modifiers: [.command],
            bundleIdentifier: "com.example.editor",
            rules: [globalRule, commandRule, appRule]
        ) == appRule,
        "an app-specific wildcard rule takes precedence within its app")
        suite.expect(KeyboardRemappingConfig.matchingRule(
            keyCode: 0,
            modifiers: [.command],
            bundleIdentifier: "com.example.other",
            rules: [globalRule, commandRule]
        ) == commandRule,
        "an exact shortcut takes precedence over a global single-key rule")
        suite.expect(KeyboardRemappingConfig.matchingRule(
            keyCode: 0,
            modifiers: [.shift],
            bundleIdentifier: "com.example.other",
            rules: [globalRule, commandRule]
        ) == globalRule,
        "a modifier-free source key matches while preserving other held modifiers")
        suite.expect(KeyboardRemappingConfig.matchingRule(
            keyCode: 0,
            modifiers: [],
            bundleIdentifier: "com.example.other",
            rules: [appRule]
        ) == nil,
        "app-scoped rules do not match a different frontmost app")

        let preserved = KeyboardRemappingConfig.outputModifiers(
            for: globalRule.output[0],
            matching: globalRule,
            incoming: [.shift]
        )
        suite.expect(preserved == [.shift],
                     "single-key remaps carry input modifiers to their output")
        suite.expect(KeyboardRemappingConfig.outputModifiers(
            for: commandRule.output[0],
            matching: commandRule,
            incoming: [.command]
        ) == [.command],
        "shortcut remaps use the explicitly configured output modifiers")

        let disabledKeyRule = KeyboardRemappingRule(sourceKeyCode: 53)
        suite.expect(disabledKeyRule.isValid && disabledKeyRule.output.isEmpty,
                     "an empty output sequence is a valid key-disable rule")
        suite.expect(KeyboardRemappingRisk.forSourceKeyCode(Int64(kVK_Command)) == .modifier
                     && KeyboardRemappingRisk.forSourceKeyCode(Int64(kVK_Option)) == .modifier
                     && KeyboardRemappingRisk.forSourceKeyCode(Int64(kVK_Shift)) == .modifier
                     && KeyboardRemappingRisk.forSourceKeyCode(Int64(kVK_Control)) == .modifier,
                     "common modifier keys are identified as risky remapping sources")
        suite.expect(KeyboardRemappingRisk.modifierForSourceKeyCode(Int64(kVK_Command)) == .command
                     && KeyboardRemappingRisk.modifierForSourceKeyCode(Int64(kVK_RightShift)) == .shift
                     && KeyboardRemappingRisk.modifierForSourceKeyCode(Int64(kVK_RightOption)) == .option
                     && KeyboardRemappingRisk.modifierForSourceKeyCode(Int64(kVK_RightControl)) == .control,
                     "modifier source keys map to their corresponding event flags")
        suite.expect(KeyboardRemappingRisk.handles(eventType: .flagsChanged, keyCode: Int64(kVK_Command))
                     && !KeyboardRemappingRisk.handles(eventType: .flagsChanged, keyCode: Int64(kVK_ANSI_A))
                     && KeyboardRemappingRisk.handles(eventType: .keyDown, keyCode: Int64(kVK_ANSI_A)),
                     "modifier sources accept flagsChanged events without treating ordinary flag changes as keys")
        suite.expect(KeyboardRemappingRisk.forSourceKeyCode(Int64(kVK_ANSI_Q)) == .letter
                     && KeyboardRemappingRisk.forSourceKeyCode(Int64(kVK_ANSI_A)) == .letter
                     && KeyboardRemappingRisk.forSourceKeyCode(Int64(kVK_ANSI_0)) == .number
                     && KeyboardRemappingRisk.forSourceKeyCode(Int64(kVK_ANSI_1)) == .number
                     && KeyboardRemappingRisk.forSourceKeyCode(53) == nil
                     && KeyboardRemappingRisk.forSourceKeyCode(Int64(kVK_ANSI_Quote)) == nil
                     && KeyboardRemappingRisk.forSourceKeyCode(Int64(kVK_ANSI_LeftBracket)) == nil,
                     "letter and number keys warn while ordinary non-text keys remain unflagged")
        suite.expect(KeyboardRemappingRule(sourceKeyCode: 12).sourceRisk == .letter
                     && KeyboardRemappingRule(sourceKeyCode: 55).sourceRisk == .modifier,
                     "a rule exposes the risk of its captured source key")
        let textRule = KeyboardRemappingRule(sourceKeyCode: 53, actionKind: .typeText, text: "hello")
        let linkRule = KeyboardRemappingRule(sourceKeyCode: 36, actionKind: .openLink, link: "https://example.com")
        let appRuleWithAction = KeyboardRemappingRule(sourceKeyCode: 48, actionKind: .openApp,
                                                      appBundleIdentifier: "com.example.app")
        suite.expect(textRule.isValid && linkRule.isValid && appRuleWithAction.isValid
                     && KeyboardRemappingRule(sourceKeyCode: 53, actionKind: .disabled).isValid,
                     "text, link, app-launch and disabled actions validate")
        suite.expect(!KeyboardRemappingRule(sourceKeyCode: 53, actionKind: .typeText).isValid,
                     "a text action is not active until it has content")
        suite.expect(!KeyboardRemappingRule(sourceKeyCode: 53, actionKind: .openLink,
                                            link: "file:///etc/passwd").isValid
                     && !KeyboardRemappingRule(sourceKeyCode: 53, actionKind: .openApp,
                                               appBundleIdentifier: "invalid/bundle").isValid,
                     "link actions accept only web URLs and app actions require bundle identifiers")
        let draft = KeyboardRemappingRule()
        suite.expect(!draft.isValid && draft.canPersist
                && KeyboardRemappingConfig.decode(KeyboardRemappingConfig.encode([draft]) ?? "") == [draft],
                     "incomplete editor rows persist without becoming active mappings")

        var recordedDraft = KeyboardRemappingRule.draft()
        recordedDraft.sourceKeyCode = Int64(kVK_Return)
        suite.expect(!recordedDraft.isValid && KeyboardRemappingConfig.matchingRule(
            keyCode: Int64(kVK_Return), modifiers: [], bundleIdentifier: nil, rules: [recordedDraft]) == nil,
                     "recording a source key alone does not switch that key off")

        var twin = globalRule
        twin.id = UUID()
        twin.output = [KeyboardRemappingChord(keyCode: 9)]
        suite.expect(KeyboardRemappingConfig.decode(KeyboardRemappingConfig.encode([globalRule, twin]) ?? "")
                        == [globalRule, twin],
                     "a second rule for the same key is kept, not deleted")
        suite.expect(KeyboardRemappingConfig.isShadowed(twin, in: [globalRule, twin])
                     && !KeyboardRemappingConfig.isShadowed(globalRule, in: [globalRule, twin])
                     && KeyboardRemappingConfig.matchingRule(keyCode: 0, modifiers: [], bundleIdentifier: nil,
                                                             rules: [globalRule, twin]) == globalRule,
                     "of two rules for one key the first runs and the second is marked as having no effect")
        var switchedOff = globalRule
        switchedOff.enabled = false
        suite.expect(!KeyboardRemappingConfig.isShadowed(twin, in: [switchedOff, twin])
                     && !KeyboardRemappingConfig.isShadowed(appRule, in: [globalRule, appRule]),
                     "a disabled rule or one for another app leaves a later rule working")

        let longText = String(repeating: "a", count: KeyboardRemappingConfig.maximumTextBytes)
        let tooMuch = (0..<20).map {
            KeyboardRemappingRule(sourceKeyCode: Int64($0), actionKind: .typeText, text: longText)
        }
        suite.expect(KeyboardRemappingConfig.encode(tooMuch) == nil,
                     "rules too large to store are refused instead of being saved as an empty list")
        suite.expect(KeyboardRemappingConfig.encode([globalRule, KeyboardRemappingRule(
            sourceKeyCode: 1, actionKind: .typeText, text: longText + "a")]) == nil,
                     "a rule that cannot be stored is reported, not dropped from the list")

        let encoded = KeyboardRemappingConfig.encode([globalRule, commandRule, appRule]) ?? ""
        suite.expect(KeyboardRemappingConfig.decode(encoded) == [globalRule, commandRule, appRule],
                     "valid rules survive JSON persistence")
        let legacy = #"{"sourceKeyCode":53,"output":[]}"#
        let decodedLegacy = KeyboardRemappingConfig.decode("[\(legacy)]")
        suite.expect(decodedLegacy.count == 1 && decodedLegacy[0].resolvedActionKind == .disabled,
                     "pre-action rules still decode as disabled shortcuts when their output is empty")
        suite.expect(KeyboardRemappingConfig.decode(KeyboardRemappingConfig.encode([textRule, linkRule,
                                                                                     appRuleWithAction]) ?? "")
                        == [textRule, linkRule, appRuleWithAction],
                     "new action types survive JSON persistence")
        suite.expect(KeyboardRemappingConfig.decode("{invalid").isEmpty,
                     "malformed stored JSON safely yields no active rules")
        suite.expect(KeyboardRemappingConfig.decode(String(repeating: "x", count: 70_000)).isEmpty,
                     "oversized stored configuration is rejected")

        var invalidKey = globalRule
        invalidKey.sourceKeyCode = 128
        suite.expect(!invalidKey.isValid,
                     "key codes outside the macOS virtual-key range are rejected")
        var invalidBundle = appRule
        invalidBundle.bundleIdentifier = "com.example/editor"
        suite.expect(!invalidBundle.isValid,
                     "bundle identifiers with path separators are rejected")
    }
}
