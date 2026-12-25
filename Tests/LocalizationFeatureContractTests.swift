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

enum LocalizationFeatureContractTests {
    static func run(_ suite: TestSuite) {
        func expectFormat(_ format: String, _ expected: [String], _ label: String,
                          file: StaticString = #filePath, line: UInt = #line) {
            let actual = TestFormat.parse(format)?.conversions ?? ["invalid format"]
            suite.expect(actual == expected, "\(label): got \(actual), expected \(expected)",
                         file: file, line: line)
        }
        // MARK: Localization format contracts

        let localizedStrings = LocalizationTests.languages
        // Thirty-six feature string sets were held to the no-em-dash rule and
        // the main one never was, so a caption in every language carried a
        // pair of them.
        for (language, strings) in localizedStrings {
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(values.allSatisfy { !$0.contains("\u{2014}") },
                   "no em-dash in visible strings (\(language.rawValue))")
            suite.expect(!strings.switcherMinimizedPlacementLabel.isEmpty
                   && !strings.switcherTreatHiddenAppsLikeMinimized.isEmpty,
                   "the minimized-window picker and separate hidden-app choice are labeled "
                   + "(\(language.rawValue))")
            suite.expect(!strings.homebrewGroupDependencies.isEmpty,
                   "the installed-package grouping choice is labeled (\(language.rawValue))")
            suite.expect(strings.micMuteCaption.contains("Siri"),
                   "Mic Mute explains the Siri coverage limit (\(language.rawValue))")
        }
        suite.expect(Strings.enUS.micMutedHUD == "Mic Mute on"
                && Strings.enUS.micUnmutedHUD == "Mic Mute off",
               "microphone notices report the feature state without certifying silence")
        // Quotation marks are part of looking native and each language has its
        // own. Checked against what the system itself ships on this Mac: French,
        // Russian and Ukrainian use the angled pair. German, Slovak and Czech
        // open low and close high. The other languages here use the curly
        // pair. Spanish, Italian, Portuguese and Turkish had picked up the
        // angled pair, which reads as a translation from somewhere else.
        // A label that says work is under way ends with the ellipsis character,
        // the way the system's own do, not with three periods. Earlier catalogs
        // differed on this, so it was not an intentional language choice.
        for (language, strings) in localizedStrings {
            let working = [strings.homebrewOperationPreparing, strings.homebrewOperationDownloading,
                           strings.homebrewOperationInstalling, strings.homebrewOperationUninstalling,
                           strings.homebrewOperationUpgrading, strings.homebrewOperationFinalizing,
                           strings.homebrewOperationRefreshing]
            suite.expect(working.allSatisfy { !$0.contains("...") && $0.contains("…") },
                   "work in progress ends with the ellipsis character in \(language.rawValue)")
        }
        for (language, strings) in localizedStrings {
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            let anglesUsed = values.contains { $0.contains("«") || $0.contains("»") }
            suite.expect(anglesUsed == (language == .fr || language == .ru || language == .uk),
                   "only French, Russian and Ukrainian quote with angled marks (\(language.rawValue))")
            let lowOpenUsed = values.contains { $0.contains("„") }
            suite.expect(lowOpenUsed == (language == .de || language == .sk || language == .cs),
                   "only German, Slovak and Czech open a quote with the low mark (\(language.rawValue))")
        }
        for (language, strings) in localizedStrings {
            let prefix = "localization \(language.rawValue)"
            suite.expect(!strings.smoothScrollStepLabel.isEmpty
                   && !strings.smoothScrollResponseLabel.isEmpty
                   && !strings.smoothScrollCoastLabel.isEmpty
                   && !strings.smoothScrollStepLabel.contains("—")
                   && !strings.smoothScrollResponseLabel.contains("—")
                   && !strings.smoothScrollCoastLabel.contains("—"),
                   "\(prefix) smooth scrolling controls are present without em dash")
            expectFormat(strings.secureInputHeldFormat, ["@"], "\(prefix) secure input holder format")
            expectFormat(strings.secureInputRevealFormat, ["@"], "\(prefix) secure input reveal format")
            suite.expect(!strings.secureInputTitle.isEmpty
                   && !strings.secureInputUnattributed.isEmpty
                   && !strings.secureInputUnidentified.isEmpty,
                   "\(prefix) secure input copy is translated")
            // The switcher's captions explain a macOS switcher on ⌘Tab, not
            // typing, so each names the shortcut it is about.
            expectFormat(strings.secureInputSwitcherHeldFormat, ["@"],
                         "\(prefix) switcher secure input holder format")
            suite.expect([strings.secureInputSwitcherHeldFormat, strings.secureInputSwitcherUnattributed,
                          strings.secureInputSwitcherUnidentified].allSatisfy { $0.contains("⌘Tab") },
                   "\(prefix) switcher secure input copy names ⌘Tab")
            // macOS records the app that was active when secure input turned
            // on, never the one holding it, so the switcher page gives the
            // typing pages' advice for the same state and offers that app in
            // the same words.
            let advice = { (text: String) -> String in
                text.components(separatedBy: CharacterSet(charactersIn: ".。"))
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .last { !$0.isEmpty } ?? ""
            }
            suite.expect(!advice(strings.secureInputHeldFormat).isEmpty
                   && !advice(strings.secureInputUnattributed).isEmpty
                   && strings.secureInputSwitcherHeldFormat.contains(advice(strings.secureInputHeldFormat))
                   && strings.secureInputSwitcherUnattributed.contains(advice(strings.secureInputUnattributed)),
                   "\(prefix) switcher secure input captions give the typing captions' advice")
            if language == .enUS {
                let attribution = strings.secureInputHeldFormat.components(separatedBy: ", so ").first ?? ""
                suite.expect(attribution.contains("was the active app")
                       && strings.secureInputSwitcherHeldFormat.hasPrefix(attribution),
                       "the switcher page offers the recorded app as a lead, never as the holder")
            }
            suite.expect(strings.quickToolsTab == strings.launcherName,
                   "\(prefix) Quick panel keeps the same name in Settings")
            expectFormat(strings.cutMovedPluralFormat, ["d"], "\(prefix) cut plural format")
            expectFormat(strings.uninstallerSelectedFormat, ["d", "d"], "\(prefix) uninstaller selected format")
            expectFormat(strings.uninstallerFreedFormat, ["@"], "\(prefix) uninstaller freed format")
            for format in [strings.uninstallerRefusedSystemFormat, strings.uninstallerRefusedSharedFormat,
                           strings.uninstallerRefusedNestedFormat, strings.uninstallerRefusedSelfFormat,
                           strings.uninstallerRefusedLinkFormat, strings.uninstallerRefusedUnidentifiedFormat] {
                expectFormat(format, ["@"], "\(prefix) uninstaller refusal format")
            }
            expectFormat(strings.uninstallerRefusedNotApp, [], "\(prefix) uninstaller not-an-app note")
            expectFormat(strings.uninstallerPickerHiddenNote, [], "\(prefix) uninstaller unlisted apps note")
            expectFormat(strings.shelfSelectedFormat, ["d"], "\(prefix) shelf selection format")
            suite.expect(!strings.shelfClearOnClose.isEmpty
                   && !strings.shelfClearOnCloseCaption.isEmpty
                   && !strings.shelfClearOnClose.contains("—")
                   && !strings.shelfClearOnCloseCaption.contains("—"),
                   "\(prefix) shelf clear-on-close labels are present without em dash")
            expectFormat(strings.powerAdapterMaxFormat, ["@"], "\(prefix) adapter max format")
            expectFormat(strings.mixerInputErrorFormat, ["@"], "\(prefix) mixer input error format")
            suite.expect(!strings.mixerSoundEffectsOutputTitle.isEmpty
                   && !strings.mixerSoundEffectsOutputTooltip.isEmpty
                   && !strings.mixerSoundEffectsOutputTitle.contains("—")
                   && !strings.mixerSoundEffectsOutputTooltip.contains("—"),
                   "\(prefix) system sound output labels are present without em dash")
            suite.expect(!strings.keepAwakeRightClickToggle.isEmpty
                   && !strings.keepAwakeRightClickToggleCaption.isEmpty
                   && !strings.keepAwakeRightClickToggle.contains("—")
                   && !strings.keepAwakeRightClickToggleCaption.contains("—"),
                   "\(prefix) right-click Keep Awake labels are present without em dash")
            expectFormat(strings.homebrewConfirmInstallBodyFormat, ["@"], "\(prefix) Homebrew install format")
            expectFormat(strings.homebrewConfirmUninstallBodyFormat, ["@"], "\(prefix) Homebrew uninstall format")
            expectFormat(strings.homebrewConfirmUpgradeBodyFormat, ["@"], "\(prefix) Homebrew upgrade format")
            suite.expect(!strings.homebrewUpgradeAll.isEmpty, "\(prefix) Homebrew update all title is present")
            suite.expect(!strings.homebrewUpdateHomebrew.isEmpty, "\(prefix) Homebrew update Homebrew title is present")
            expectFormat(strings.switcherIconRowMode, ["@"], "\(prefix) App Switcher icon-row title format")
            suite.expect(!strings.switcherIconRowModeCaption.isEmpty, "\(prefix) App Switcher icon-row caption is present")
            suite.expect(!strings.switcherSimpleModeCaption.isEmpty, "\(prefix) App Switcher simple-mode caption is present")
            suite.expect(!strings.switcherCurrentSpaceOnly.isEmpty
                   && !strings.switcherCurrentSpaceOnly.contains("—"),
                   "\(prefix) App Switcher current-desktop title is present without em dash")
            suite.expect(!strings.switcherCurrentSpaceOnlyCaption.isEmpty
                   && !strings.switcherCurrentSpaceOnlyCaption.contains("—"),
                   "\(prefix) App Switcher current-desktop caption is present without em dash")
            suite.expect(!strings.switcherCurrentDisplayOnly.isEmpty
                   && !strings.switcherCurrentDisplayOnly.contains("—"),
                   "\(prefix) App Switcher current-display title is present without em dash")
            suite.expect(!strings.switcherCurrentDisplayOnlyCaption.isEmpty
                   && !strings.switcherCurrentDisplayOnlyCaption.contains("—"),
                   "\(prefix) App Switcher current-display caption is present without em dash")
            suite.expect([strings.switcherScreenPlacementLabel,
                    strings.switcherScreenPlacementPointer,
                    strings.switcherScreenPlacementMenuBar,
                    strings.switcherScreenPlacementActiveWindow,
                    strings.switcherScreenPlacementCaption]
                   .allSatisfy { !$0.isEmpty && !$0.contains("—") },
                   "\(prefix) App Switcher screen placement labels are present without em dash")
            suite.expect(!strings.switcherOtherDesktop.isEmpty
                   && !strings.switcherOtherDesktop.contains("—"),
                   "\(prefix) App Switcher other-desktop label is present without em dash")
            suite.expect(!strings.switcherSearchPin.isEmpty
                   && !strings.switcherSearchPinCaption.isEmpty
                   && !strings.switcherSearchPin.contains("—")
                   && !strings.switcherSearchPinCaption.contains("—"),
                   "\(prefix) App Switcher pinned-search labels are present without em dash")
            suite.expect(!strings.switcherShowShortcutHints.isEmpty
                   && !strings.switcherShowShortcutHintsCaption.isEmpty
                   && !strings.switcherShowShortcutHints.contains("—")
                   && !strings.switcherShowShortcutHintsCaption.contains("—"),
                   "\(prefix) App Switcher shortcut-hint labels are present without em dash")
            suite.expect(!strings.switcherAppearanceDelay.isEmpty
                   && !strings.switcherAppearanceDelayCaption.isEmpty
                   && !strings.switcherAppearanceDelay.contains("—")
                   && !strings.switcherAppearanceDelayCaption.contains("—"),
                   "\(prefix) App Switcher appearance-delay labels are present without em dash")
            suite.expect(!strings.switcherMaxColumns.isEmpty
                   && !strings.switcherMaxColumnsCaption.isEmpty
                   && !strings.switcherMaxColumnsAuto.isEmpty
                   && !strings.switcherMaxColumns.contains("—")
                   && !strings.switcherMaxColumnsCaption.contains("—"),
                   "\(prefix) App Switcher max-columns labels are present without em dash")
            suite.expect(!strings.switcherWindowlessApps.isEmpty
                   && !strings.switcherWindowlessApps.contains("—"),
                   "\(prefix) App Switcher windowless apps title is present without em dash")
            suite.expect(!strings.switcherWindowlessAppsCaption.isEmpty
                   && !strings.switcherWindowlessAppsCaption.contains("—"),
                   "\(prefix) App Switcher windowless apps caption is present without em dash")
            suite.expect(!strings.dockClickHide.isEmpty
                   && !strings.dockClickHideCaption.isEmpty
                   && !strings.dockClickHide.contains("—")
                   && !strings.dockClickHideCaption.contains("—"),
                   "\(prefix) Dock hide labels are present without em dash")
            suite.expect(!strings.switcherWindowlessAppsOff.isEmpty
                   && !strings.switcherWindowlessAppsFinder.isEmpty
                   && !strings.switcherWindowlessAppsAll.isEmpty
                   && !strings.switcherWindowlessAppsOff.contains("—")
                   && !strings.switcherWindowlessAppsFinder.contains("—")
                   && !strings.switcherWindowlessAppsAll.contains("—"),
                   "\(prefix) App Switcher windowless apps choices are all present without em dash")
            expectFormat(strings.switcherWindowlessAppsLockedFormat, ["@"],
                         "\(prefix) App Switcher windowless apps locked reason names the shortcut takeover")
            suite.expect(!strings.diskAvailable.isEmpty
                   && !strings.diskPurgeable.isEmpty
                   && !strings.diskAvailable.contains("—")
                   && !strings.diskPurgeable.contains("—"),
                   "\(prefix) disk available and purgeable labels are present without em dash")
            suite.expect(!strings.switcherNoOpenWindow.isEmpty
                   && !strings.switcherNoOpenWindow.contains("—"),
                   "\(prefix) App Switcher no-open-window tile label is present without em dash")
            suite.expect(!strings.dockPreviewBackgroundOpacity.isEmpty
                   && !strings.dockPreviewBackgroundOpacity.contains("—"),
                   "\(prefix) Dock Preview background title is present without em dash")
            suite.expect(!strings.dockPreviewBackgroundOpacityCaption.isEmpty
                   && !strings.dockPreviewBackgroundOpacityCaption.contains("—"),
                   "\(prefix) Dock Preview background caption is present without em dash")
            suite.expect(!strings.dockPreviewBackgroundOpacityGlassCaption.isEmpty
                   && !strings.dockPreviewBackgroundOpacityGlassCaption.contains("—")
                   && strings.dockPreviewBackgroundOpacityGlassCaption != strings.dockPreviewBackgroundOpacityCaption,
                   "\(prefix) Dock Preview background explains why Liquid Glass turns it off")
            let previewApps = FeatureStrings.windowPreviewExclusions(language)
            suite.expect(!previewApps.dockAppScopeCaption.isEmpty
                   && previewApps.dockAppScopeCaption != previewApps.caption,
                   "\(prefix) Dock icon filtering and pausing thumbnail capture have distinct explanations")
            suite.expect(!strings.dockPreviewCurrentSpaceOnlyCaption.isEmpty
                   && !strings.dockPreviewCurrentSpaceOnlyCaption.contains("—")
                   && strings.dockPreviewCurrentSpaceOnlyCaption != strings.switcherCurrentSpaceOnlyCaption,
                   "\(prefix) Dock Preview explains its own desktop scope")
            suite.expect(!strings.dockPreviewOpenDelay.isEmpty
                   && !strings.dockPreviewOpenDelay.contains("—"),
                   "\(prefix) Dock Preview open delay title is present without em dash")
            suite.expect(!strings.dockPreviewOpenDelayCaption.isEmpty
                   && !strings.dockPreviewOpenDelayCaption.contains("—"),
                   "\(prefix) Dock Preview open delay caption is present without em dash")
            suite.expect(!strings.minimalWindowPreviews.isEmpty && !strings.minimalWindowPreviewsCaption.isEmpty
                   && !strings.minimalWindowPreviews.contains("—") && !strings.minimalWindowPreviewsCaption.contains("—"),
                   "\(prefix) minimal previews have a localized title and explanation")
            suite.expect(!strings.dockPreviewQuitAppOnClose.isEmpty
                   && !strings.dockPreviewQuitAppOnClose.contains("—")
                   && !strings.dockPreviewQuitAppOnCloseCaption.isEmpty
                   && !strings.dockPreviewQuitAppOnCloseCaption.contains("—"),
                   "\(prefix) Dock Preview quit-on-close labels are present without em dash")
            suite.expect(!strings.switcherShortcutHintApps.isEmpty, "\(prefix) App Switcher app shortcut hint is present")
            suite.expect(!strings.switcherShortcutHintWindows.isEmpty, "\(prefix) App Switcher window shortcut hint is present")
            suite.expect(GlobalShortcutRole.switcher.title(strings) != strings.switcherSection,
                   "\(prefix) the cross-app switcher shortcut is named for apps, not after the window switcher")
            suite.expect(!strings.networkApps.isEmpty, "\(prefix) network app usage title is present")
            suite.expect(!strings.networkAppsIdle.isEmpty, "\(prefix) network app idle text is present")
            suite.expect(!strings.monitorOpenActivityMonitor.isEmpty
                   && !strings.monitorOpenActivityMonitor.contains("—"),
                   "\(prefix) Activity Monitor action is present without em dash")
            suite.expect(!strings.memoryCompressed.isEmpty
                   && !strings.memoryCompressed.contains("—")
                   && !strings.memoryCachedFiles.isEmpty
                   && !strings.memoryCachedFiles.contains("—"),
                   "\(prefix) memory compressed and cached labels are present without em dash")
            suite.expect(!strings.launchAtLoginNeedsApplications.isEmpty
                   && !strings.launchAtLoginNeedsApplications.contains("—"),
                   "\(prefix) launch at login location note is present without em dash")
            // Shortcut recording: the waiting cap, the two hints under the row
            // and the honest message for a combination that never arrived (#308).
            let shortcutCaptureStrings = [strings.shortcutPressKeys, strings.shortcutEscapeHint,
                                          strings.shortcutDeleteHint, strings.shortcutNotCaptured,
                                          strings.shortcutRecording, strings.shortcutInvalid]
            suite.expect(shortcutCaptureStrings.allSatisfy { !$0.isEmpty && !$0.contains("—") },
                   "\(prefix) shortcut recording strings are present without em dash")
            suite.expect(!ShortcutRecordingCaption.text(strings, canClear: false).isEmpty
                   && !ShortcutRecordingCaption.text(strings, canClear: false)
                       .contains(strings.shortcutDeleteHint),
                   "\(prefix) a field that cannot clear never promises that Delete clears")
            suite.expect(ShortcutRecordingCaption.text(strings, canClear: true)
                       .contains(strings.shortcutDeleteHint),
                   "\(prefix) a field that can clear says so")
            suite.expect(strings.shortcutPressKeys.count <= 16,
                   "\(prefix) the waiting cap stays short enough for the field")
            let ocrStrings = [strings.ocrRemoveLineBreaksToggle, strings.ocrRemoveLineBreaksCaption,
                              strings.ocrShowCopyConfirmationToggle,
                              strings.ocrQRToggle, strings.ocrQRCaption, strings.ocrQRCopied,
                              strings.qrResultTitle, strings.qrResultCopy, strings.qrResultOpen,
                              strings.qrScanName, strings.qrScanCaption, strings.qrScanNone,
                              strings.copiedToClipboard]
            suite.expect(ocrStrings.allSatisfy { !$0.isEmpty && !$0.contains("—") },
                   "\(prefix) screen OCR strings are present without em dash")
            let cleaningStrings = [strings.cleaningKeepScreenVisibleToggle, strings.cleaningKeepScreenVisibleCaption,
                                   strings.cleaningStartNow, strings.cleaningOverlayTitle,
                                   strings.cleaningOverlaySubtitle, strings.cleaningOverlayUnlock,
                                   strings.cleaningOverlayMouseHint, strings.cleaningPanelCaption]
            suite.expect(cleaningStrings.allSatisfy { !$0.isEmpty && !$0.contains("—") },
                   "\(prefix) cleaning mode strings are present without em dash")
            let highlightsStrings = [strings.highlightsTitle, strings.highlightsTitleClipboardRedesign,
                                     strings.highlightsCaptionDockPreview,
                                     strings.highlightsCaptionScreenshot,
                                     strings.highlightsCaptionSnippetLibrary,
                                     strings.highlightsCaptionCapturePalette,
                                     strings.highlightsCaptionClipboardRedesign,
                                     strings.highlightsConfigure,
                                     strings.highlightsTry, strings.highlightsSeeAll,
                                     strings.reviewIntro, strings.reviewHighlights]
            suite.expect(highlightsStrings.allSatisfy { !$0.isEmpty && !$0.contains("—") },
                   "\(prefix) update highlights strings are present without em dash")
            let officialHomebrewIntroStrings = [
                strings.homebrewOfficialIntroTitle,
                strings.homebrewOfficialIntroMessage,
                strings.homebrewOfficialIntroInstallLabel,
                strings.homebrewOfficialIntroMigrationTitle,
                strings.homebrewOfficialIntroMigrationMessage,
                strings.homebrewOfficialIntroCopyButton,
                strings.supportIntroDoneButton,
            ]
            suite.expect(officialHomebrewIntroStrings.allSatisfy { !$0.isEmpty },
                   "\(prefix) official Homebrew intro is complete")
            let supportCommunityStrings = [
                strings.donateHeading,
                strings.donateMessage,
                strings.donateButton,
                strings.supportIntroTitle,
                strings.supportIntroMessage,
                strings.supportIntroStarButton,
                strings.supportIntroStarMessage,
                strings.supportIntroCoffeeButton,
                strings.discordIntroTitle,
                strings.discordIntroMessage,
                strings.discordIntroJoinButton,
                strings.communityIntroTitle,
                strings.communityIntroMessage,
                strings.communityIntroFollowButton,
            ]
            suite.expect(supportCommunityStrings.allSatisfy { !$0.isEmpty && !$0.contains("—") },
                   "\(prefix) support and community strings are complete without em dash")
            suite.expect(strings.donateButton.contains("Buy Me a Coffee")
                   && strings.supportIntroCoffeeButton.contains("Buy Me a Coffee"),
                   "\(prefix) financial support points only to Buy Me a Coffee")
            suite.expect(strings.supportIntroStarMessage.localizedCaseInsensitiveContains("GitHub")
                   && strings.discordIntroJoinButton.localizedCaseInsensitiveContains("Discord"),
                   "\(prefix) non-financial support and community actions name their destinations")
            suite.expect(strings.discordIntroMessage.count <= 320,
                   "\(prefix) Discord introduction stays concise")
            suite.expect(!strings.communityIntroMessage.isEmpty
                   && strings.communityIntroMessage.contains("X"),
                   "\(prefix) community intro invites users to follow previews on X")
            let retiredWeeklyPhrases = [
                "uma vez por semana", "once a week", "haftada bir", "раз в неделю",
                "una vez por semana", "einmal pro Woche", "une fois par semaine",
                "una volta a settimana", "週1回", "매주 한 번", "每周更新一次", "每週更新一次",
            ]
            suite.expect(retiredWeeklyPhrases.allSatisfy {
                !strings.communityIntroMessage.localizedCaseInsensitiveContains($0)
            }, "\(prefix) community intro no longer promises weekly updates")
            suite.expect(!strings.communityIntroMessage.contains("—")
                   && strings.communityIntroMessage.count <= 320,
                   "\(prefix) community intro stays concise and has no em dash")
            if language == .enUS {
                suite.expect(strings.discordIntroMessage.contains("new")
                       && strings.discordIntroMessage.contains("still being built"),
                       "English Discord introduction says the community is new and in development")
            } else if language == .ptBR {
                suite.expect(strings.discordIntroMessage.contains("nova")
                       && strings.discordIntroMessage.contains("em desenvolvimento"),
                       "Portuguese Discord introduction says the community is new and in development")
            }
            suite.expect(!strings.updateShowcaseTitle.isEmpty, "\(prefix) update showcase title is present")
            suite.expect(!strings.updateShowcaseMessage.isEmpty, "\(prefix) update showcase message is present")
            suite.expect(!strings.updateShowcaseUnavailable.isEmpty, "\(prefix) update showcase fallback is present")
            suite.expect(!strings.updateShowcaseRestart.isEmpty, "\(prefix) update showcase restart control is present")
            suite.expect(!strings.homebrewConfirmUpgradeAllTitle.isEmpty, "\(prefix) Homebrew update all confirmation title is present")
            suite.expect(!strings.homebrewConfirmUpgradeAllBody.isEmpty, "\(prefix) Homebrew update all confirmation body is present")
            suite.expect(!strings.homebrewConfirmUpdateHomebrewTitle.isEmpty, "\(prefix) Homebrew update Homebrew confirmation title is present")
            suite.expect(!strings.homebrewConfirmUpdateHomebrewBody.isEmpty, "\(prefix) Homebrew update Homebrew confirmation body is present")
            expectFormat(strings.homebrewPopularityFormat, ["@", "@"], "\(prefix) Homebrew popularity format")
            expectFormat(strings.homebrewOperationInstallFormat, ["@"], "\(prefix) Homebrew operation install format")
            expectFormat(strings.homebrewOperationUninstallFormat, ["@"], "\(prefix) Homebrew operation uninstall format")
            expectFormat(strings.homebrewOperationUpgradeFormat, ["@"], "\(prefix) Homebrew operation upgrade format")
            suite.expect(!strings.homebrewOperationUpgradeAll.isEmpty, "\(prefix) Homebrew operation update all is present")
            suite.expect(!strings.homebrewOperationUpdateHomebrew.isEmpty, "\(prefix) Homebrew operation update Homebrew is present")
            expectFormat(strings.homebrewOperationInstalledFormat, ["@"], "\(prefix) Homebrew operation installed format")
            expectFormat(strings.homebrewOperationUninstalledFormat, ["@"], "\(prefix) Homebrew operation uninstalled format")
            expectFormat(strings.homebrewOperationUpgradedFormat, ["@"], "\(prefix) Homebrew operation upgraded format")
            suite.expect(!strings.homebrewOperationUpgradedAll.isEmpty, "\(prefix) Homebrew operation updated all is present")
            suite.expect(!strings.homebrewOperationUpdatedHomebrew.isEmpty, "\(prefix) Homebrew operation updated Homebrew is present")
            expectFormat(strings.homebrewOperationFailedFormat, ["@"], "\(prefix) Homebrew operation failed format")
            expectFormat(strings.homebrewOperationElapsedFormat, ["@"], "\(prefix) Homebrew operation elapsed format")

            let rendered = [
                String(format: strings.cutMovedPluralFormat, 2),
                String(format: strings.uninstallerSelectedFormat, 1, 3),
                String(format: strings.uninstallerFreedFormat, "1 MB"),
                String(format: strings.shelfSelectedFormat, 2),
                String(format: strings.powerAdapterMaxFormat, "30 W"),
                String(format: strings.mixerInputErrorFormat, "OSStatus -1"),
                String(format: strings.homebrewConfirmInstallBodyFormat, "jq"),
                String(format: strings.homebrewConfirmUninstallBodyFormat, "jq"),
                String(format: strings.homebrewPopularityFormat, "1,234", "30"),
                String(format: strings.homebrewOperationInstallFormat, "jq"),
                String(format: strings.homebrewOperationUninstallFormat, "jq"),
                String(format: strings.homebrewOperationInstalledFormat, "jq"),
                String(format: strings.homebrewOperationUninstalledFormat, "jq"),
                String(format: strings.homebrewOperationFailedFormat, "jq"),
                String(format: strings.homebrewOperationElapsedFormat, "10s"),
            ]
            for value in rendered {
                suite.expect(!value.isEmpty && !value.contains("%"), "\(prefix) renders format strings")
            }
        }
        let infoPlist = NSDictionary(contentsOfFile: "Resources/Info.plist") as? [String: Any]
        let bundleLocalizations = infoPlist?["CFBundleLocalizations"] as? [String] ?? []
        func infoStrings(_ root: String, _ code: String) -> [String: String] {
            guard let data = FileManager.default.contents(atPath: "\(root)/\(code).lproj/InfoPlist.strings"),
                  let table = try? PropertyListSerialization.propertyList(from: data, format: nil)
            else { return [:] }
            return table as? [String: String] ?? [:]
        }
        let usageKeys = Set((infoPlist ?? [:]).keys.filter { $0.hasSuffix("UsageDescription") })
        for language in AppLanguage.allCases {
            let code = language == .enUS ? "en" : language.rawValue
            suite.expect(bundleLocalizations.contains(code), "Info.plist declares \(code) as a bundle localization")
            let finderName = "Vorssaint · " + FeatureStrings.finderNewFile(language).title
            suite.expect(infoStrings("Resources/FinderNewFileExtension", code) == ["CFBundleDisplayName": finderName],
                         "the \(code) extension name agrees with the Finder menu")
            let prompts = language == .enUS
                ? (infoPlist ?? [:]).compactMapValues { $0 as? String }
                : infoStrings("Resources", code)
            let systemAudio = prompts["NSAudioCaptureUsageDescription"] ?? ""
            suite.expect(systemAudio.contains("Dynamic Island") && systemAudio.contains("AirPlay"),
                         "\(code) names the music bars and AirPlay in the system audio prompt")
            guard language != .enUS else { continue }
            suite.expect(!prompts.isEmpty && Set(prompts.keys) == usageKeys && prompts.allSatisfy { key, value in
                !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && value != (infoPlist?[key] as? String)
            }, "\(code) translates every permission prompt without overriding other bundle metadata")
        }
        for key in ["NSAudioCaptureUsageDescription", "NSMicrophoneUsageDescription"] {
            let prompt = infoPlist?[key] as? String ?? ""
            suite.expect(prompt.contains("audio-only") && prompt.contains("share"),
                         "the English \(key) covers audio-only recording and sharing")
        }
        let organizerFolderPromptKeys = [
            "NSDesktopFolderUsageDescription", "NSDocumentsFolderUsageDescription",
            "NSNetworkVolumesUsageDescription", "NSRemovableVolumesUsageDescription",
        ]
        suite.expect(organizerFolderPromptKeys.allSatisfy {
                   !(infoPlist?[$0] as? String ?? "").isEmpty
               },
               "the organizer declares every supported custom destination permission")
        let localizedInfoPlists = (try? FileManager.default.contentsOfDirectory(
            atPath: "Resources"))?.filter { $0.hasSuffix(".lproj") } ?? []
        // What the bundle says it speaks and what it ships have to be the same
        // list: a language declared without its folder makes the system offer
        // the app in it and then show every permission prompt in English.
        let shippedFolders = Set(localizedInfoPlists.map {
            $0.replacingOccurrences(of: ".lproj", with: "")
        })
        let declared = Set(bundleLocalizations).subtracting(["en"])
        suite.expect(declared == shippedFolders,
               "the bundle ships a folder for every language it claims "
               + "(claimed only: \(declared.subtracting(shippedFolders).sorted()), "
               + "shipped only: \(shippedFolders.subtracting(declared).sorted()))")
        suite.expect(bundleLocalizations.count == AppLanguage.allCases.count,
               "the bundle speaks exactly the languages the app does")
        // The fan helper's launchd plist ships with the release identifier in
        // three places, and the Developer build rewrites each one so the two
        // apps can run side by side. A fourth mention added without a matching
        // rewrite would leave the Developer build asking launchd for a service
        // that is registered under the other name, and fan control would just
        // never answer.
        let helperTemplate = (try? String(
            contentsOfFile: "Resources/com.vorssaint.utils.fan-control.plist",
            encoding: .utf8)) ?? ""
        suite.expect(!helperTemplate.isEmpty, "the helper template reads back")
        let releaseHelperID = "com.vorssaint.utils.fan-control"
        let mentions = helperTemplate.components(separatedBy: releaseHelperID).count - 1
        suite.expect(mentions == 3,
               "the helper template names the release service exactly where the build rewrites it (\(mentions))")
        let buildText = (try? String(contentsOfFile: "build.sh", encoding: .utf8)) ?? ""
        for key in ["Set :Label $FAN_HELPER_ID",
                    "Set :BundleProgram Contents/Library/LaunchServices/$FAN_HELPER_ID",
                    "Delete :MachServices:" + releaseHelperID,
                    "Add :MachServices:$FAN_HELPER_ID"] {
            suite.expect(buildText.contains(key), "the Developer build rewrites \(key)")
        }
        // Every shortcut the app ships with is written to disk as a string and
        // read back on the next launch. One that does not survive the trip
        // would leave that feature with no shortcut at all, on a fresh install,
        // with nothing to show for it.
        let defaultShortcuts: [(String, GlobalShortcut)] = [
            ("cameraPreviewDefault", GlobalShortcut.cameraPreviewDefault),
            ("clipboardDefault", GlobalShortcut.clipboardDefault),
            ("colorPickerDefault", GlobalShortcut.colorPickerDefault),
            ("commandBarDefault", GlobalShortcut.commandBarDefault),
            ("finderRenameDefault", GlobalShortcut.finderRenameDefault),
            ("keepAwakeDefault", GlobalShortcut.keepAwakeDefault),
            ("micMuteDefault", GlobalShortcut.micMuteDefault),
            ("notchDefault", GlobalShortcut.notchDefault),
            ("pastePlainDefault", GlobalShortcut.pastePlainDefault),
            ("pointerNextDisplayDefault", GlobalShortcut.pointerNextDisplayDefault),
            ("quickLauncherDefault", GlobalShortcut.quickLauncherDefault),
            ("radialMenuDefault", GlobalShortcut.radialMenuDefault),
            ("scratchpadDefault", GlobalShortcut.scratchpadDefault),
            ("screenOCRDefault", GlobalShortcut.screenOCRDefault),
            ("screenRecorderDefault", GlobalShortcut.screenRecorderDefault),
            ("screenshotClipboardDefault", GlobalShortcut.screenshotClipboardDefault),
            ("screenshotDefault", GlobalShortcut.screenshotDefault),
            ("screenshotFullScreenDefault", GlobalShortcut.screenshotFullScreenDefault),
            ("screenshotLastCaptureDefault", GlobalShortcut.screenshotLastCaptureDefault),
            ("shelfDefault", GlobalShortcut.shelfDefault),
            ("snippetLibraryDefault", GlobalShortcut.snippetLibraryDefault),
            ("soundOutputSwitcherDefault", GlobalShortcut.soundOutputSwitcherDefault),
            ("switcherDefault", GlobalShortcut.switcherDefault),
            ("switcherWindowDefault", GlobalShortcut.switcherWindowDefault),
            ("windowDirectionalDefault", GlobalShortcut.windowDirectionalDefault),
            ("windowLayoutBottomDefault", GlobalShortcut.windowLayoutBottomDefault),
            ("windowLayoutBottomLeftDefault", GlobalShortcut.windowLayoutBottomLeftDefault),
            ("windowLayoutBottomRightDefault", GlobalShortcut.windowLayoutBottomRightDefault),
            ("windowLayoutCenterDefault", GlobalShortcut.windowLayoutCenterDefault),
            ("windowLayoutCenterThirdDefault", GlobalShortcut.windowLayoutCenterThirdDefault),
            ("windowLayoutLeftDefault", GlobalShortcut.windowLayoutLeftDefault),
            ("windowLayoutLeftThirdDefault", GlobalShortcut.windowLayoutLeftThirdDefault),
            ("windowLayoutLeftTwoThirdsDefault", GlobalShortcut.windowLayoutLeftTwoThirdsDefault),
            ("windowLayoutMaximizeDefault", GlobalShortcut.windowLayoutMaximizeDefault),
            ("windowLayoutNextDisplayDefault", GlobalShortcut.windowLayoutNextDisplayDefault),
            ("windowLayoutRestoreDefault", GlobalShortcut.windowLayoutRestoreDefault),
            ("windowLayoutRightDefault", GlobalShortcut.windowLayoutRightDefault),
            ("windowLayoutRightThirdDefault", GlobalShortcut.windowLayoutRightThirdDefault),
            ("windowLayoutRightTwoThirdsDefault", GlobalShortcut.windowLayoutRightTwoThirdsDefault),
            ("windowLayoutTopDefault", GlobalShortcut.windowLayoutTopDefault),
            ("windowLayoutTopLeftDefault", GlobalShortcut.windowLayoutTopLeftDefault),
            ("windowLayoutTopRightDefault", GlobalShortcut.windowLayoutTopRightDefault),
        ]
        suite.expect(defaultShortcuts.count == 42, "every default shortcut is in the round trip")
        var brokenShortcuts: [String] = []
        for (name, shortcut) in defaultShortcuts {
            guard let restored = GlobalShortcut(storageValue: shortcut.storageValue),
                  restored.storageValue == shortcut.storageValue else {
                brokenShortcuts.append(name)
                continue
            }
        }
        suite.expect(brokenShortcuts.isEmpty,
               "a default shortcut survives being written and read back (\(brokenShortcuts.joined(separator: ", ")))")
        // A restored backup is filtered by valueLooksRight, so a setting whose
        // own registered default fails that filter would be dropped on import
        // and come back at its factory value with nothing said. The app's own
        // defaults are the one set guaranteed to be valid, so they are the
        // honest fixture for it.
        var rejectedByOwnFilter: [String] = []
        for key in SettingsBackupSupport.exportKeys().sorted() {
            guard let value = Defaults.registeredDefaults[key] else { continue }
            if !SettingsBackupSupport.valueLooksRight(key, value) {
                rejectedByOwnFilter.append(key)
            }
        }
        suite.expect(rejectedByOwnFilter.isEmpty,
               "a restored backup keeps every setting the app itself ships (\(rejectedByOwnFilter.prefix(6).joined(separator: ", ")))")
        for (language, strings) in localizedStrings {
            let brightness = FeatureStrings.brightness(language)
            let resolutionStrings = [brightness.resolutionLabel, brightness.hiDPIBadge, brightness.hertzUnit,
                                     brightness.showAllResolutions, brightness.showAllResolutionsCaption,
                                     brightness.modeConfirmTitle, brightness.modeConfirmKeep,
                                     brightness.modeConfirmRevert, brightness.modeConfirmRevertFailed]
            suite.expect(resolutionStrings.allSatisfy { !$0.isEmpty && !$0.contains("—") },
                   "display resolution strings are present in \(language.rawValue)")
            let countdown = brightness.modeConfirmCountdown(15)
            suite.expect(countdown.contains("15") && !countdown.contains("%"),
                   "the resolution prompt counts down in \(language.rawValue)")
            suite.expect(brightness.modeConfirmRevertFailed.contains(brightness.modeConfirmRevert),
                   "a failed revert names the button to press again in \(language.rawValue)")
            let scaling = FeatureStrings.displayScaling(language)
            let blocked = scaling.replaceBlocked("/Library/Displays/file")
            suite.expect(blocked.contains("/Library/Displays/file") && !blocked.contains("%")
                         && [scaling.uninstallFailed, scaling.cannotExtend]
                             .allSatisfy { !$0.isEmpty && !$0.contains("—") },
                   "the flexible scaling notes are complete in \(language.rawValue)")
            suite.expect(scaling.installedNote.contains(brightness.resolutionLabel)
                         && scaling.installedNote.contains(brightness.pageTitle),
                   "the note after an install names the resolution menu as it is labelled in \(language.rawValue)")
            // The pane as macOS titles it, which is not always our own title.
            let panes: [AppLanguage: String] = [
                .enUS: "Displays", .ptBR: "Telas", .tr: "Ekranlar", .ru: "Дисплеи", .es: "Pantallas", .sk: "Displeje",
                .de: "Displays", .fr: "Moniteurs", .it: "Schermi", .ja: "ディスプレイ", .ko: "디스플레이",
                .zhHans: "显示器", .zhTW: "顯示器", .zhHK: "顯示器", .uk: "Дисплеї", .nl: "Beeldschermen",
                .ca: "Pantalles", .cs: "Monitory"]
            suite.expect(scaling.installedNote.components(separatedBy: " › ").last?
                            .hasPrefix(panes[language] ?? "missing") == true,
                   "the note after an install names the System Settings pane as macOS does in \(language.rawValue)")
            let keywords = SettingsSearchSupport.brightnessKeywords(language: language)
            let energyPageItem = SettingsSearchItem(
                id: .page(.energy), destination: FeatureSettingsDestination(.energy),
                title: strings.tabEnergy, icon: "bolt.fill",
                terms: [SettingsSearchTerms(keywords, feature: .brightness)])
            let groups = SettingsSearchSupport.groupedMatchingItems(
                query: brightness.resolutionLabel, items: [energyPageItem], isAvailable: { _ in true })
            let matchesEnergyDisplays = groups.contains { group in
                group.id == .energy && group.suggestions.contains { $0.item.feature == .brightness }
            }
            suite.expect(matchesEnergyDisplays,
                   "searching for display resolution in \(language.rawValue) routes to Displays in Energy settings")
        }

    }
}
