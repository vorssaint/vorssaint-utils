// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

/// The way a language agrees a noun with the number in front of it.
enum CountAgreement {
    /// One form for exactly one, another for every other count.
    case oneAndMany
    /// Russian and Ukrainian: the number's last digits decide. 21 takes the
    /// first form and 22 the middle one, while 11 through 14 fall back to the last.
    case byLastDigits
    /// Slovak: the whole number decides. Only one itself takes the first form
    /// and only two through four the middle one, so 21 and 22 read
    /// "21 súborov" and "22 súborov" the same way 25 does.
    case byWholeNumber
}

/// Languages the interface can use. The first launch defaults to the system
/// language; the onboarding and Settings let the user override it at any time.
enum AppLanguage: String, CaseIterable, Identifiable {
    case enUS = "en-US"
    case ptBR = "pt-BR"
    case tr = "tr"
    case ru = "ru"
    case es = "es"
    case sk = "sk"
    case de = "de"
    case fr = "fr"
    case it = "it"
    case ja = "ja"
    case ko = "ko"
    case uk = "uk"
    case zhHans = "zh-Hans"
    case zhTW = "zh-TW"
    case zhHK = "zh-HK"

    var id: String { rawValue }

    /// How this language agrees a counted noun with the number in front of
    /// it. Three of the fifteen put a distinct form between one and many, and
    /// they disagree on which numbers take it, so the count itself is not
    /// enough to pick a form without knowing the language's rule.
    var countAgreement: CountAgreement {
        switch self {
        case .ru, .uk: return .byLastDigits
        case .sk: return .byWholeNumber
        default: return .oneAndMany
        }
    }

    /// The language's own name, shown in its own script, the way macOS lists them.
    var displayName: String {
        switch self {
        case .enUS: return "English (US)"
        case .ptBR: return "Português (Brasil)"
        case .tr: return "Türkçe"
        case .ru: return "Русский"
        case .es: return "Español"
        case .sk: return "Slovenčina"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .it: return "Italiano"
        case .ja: return "日本語"
        case .ko: return "한국어"
        case .zhHans: return "简体中文"
        case .zhHK: return "繁體中文（香港）"
        case .zhTW: return "繁體中文（台灣）"
        case .uk: return "Українська"
        }
    }

    /// Dates and times in this language, arranged the way System Settings
    /// asks: region, 12- or 24-hour clock and first day of the week. A locale
    /// made from the language alone would bring that language's own clock.
    func formattingLocale(system: Locale = .autoupdatingCurrent) -> Locale {
        var components = Locale.Components(identifier: rawValue)
        components.region = system.region
        components.hourCycle = system.hourCycle
        components.firstDayOfWeek = system.firstDayOfWeek
        return Locale(components: components)
    }

    static var systemDefault: AppLanguage {
        let preferred = Locale.preferredLanguages.first ?? "en"
        let p = preferred.lowercased()

        if p.hasPrefix("zh-hk") || p.hasPrefix("zh-hant-hk") {
            return .zhHK
        }

        if p.hasPrefix("zh-tw") || p.hasPrefix("zh-hant-tw") || p.hasPrefix("zh-hant") {
            return .zhTW
        }

        let matches: [(String, AppLanguage)] = [
            ("pt", .ptBR), ("tr", .tr), ("ru", .ru), ("es", .es), ("sk", .sk), ("de", .de),
            ("fr", .fr), ("it", .it), ("ja", .ja), ("ko", .ko), ("uk", .uk), ("zh", .zhHans),
        ]
        for (prefix, language) in matches where preferred.hasPrefix(prefix) { return language }
        return .enUS
    }
}

/// Source of every user-facing string. Views observe this object so the whole
/// interface re-renders immediately when the language changes.
final class L10n: ObservableObject {
    static let shared = L10n()

    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: DefaultsKey.language) }
    }

    var s: Strings { Strings.localized(language) }

    private init() {
        if let raw = UserDefaults.standard.string(forKey: DefaultsKey.language),
           let saved = AppLanguage(rawValue: raw) {
            language = saved
        } else {
            language = .systemDefault
        }
    }
}

extension Strings {
    /// The catalog for a language other than the current one, as the
    /// feature string tables offer theirs.
    static func localized(_ language: AppLanguage) -> Strings {
        switch language {
        case .enUS: return .enUS
        case .ptBR: return .ptBR
        case .tr: return .tr
        case .ru: return .ru
        case .es: return .es
        case .sk: return .sk
        case .de: return .de
        case .fr: return .fr
        case .it: return .it
        case .ja: return .ja
        case .ko: return .ko
        case .zhHans: return .zhHans
        case .zhHK: return .zhHK
        case .zhTW: return .zhTW
        case .uk: return .uk
        }
    }
}

/// Flat, compiler-checked catalog of UI strings. Adding a field here forces
/// both translations to be provided.
final class Strings: Sendable {
    // MARK: Menu bar & context menu
    let statusIdleTooltip: String
    let statusActiveUntil: String      // + time
    let statusActiveIndefinite: String
    let menuEnableAwake: String
    let menuDisableAwake: String
    let menuActivateFor: String
    let menuSettings: String
    let menuAbout: String
    let menuQuit: String
    // Standard application menu bar (App / Edit / Window) shown while one of the
    // app's own windows is focused. Without it, an accessory app has no main menu
    // and the standard shortcuts (Cmd+H/M/W/Q, Cmd+C/V/X/A) do nothing.
    let menuHide: String
    let menuHideOthers: String
    let menuShowAll: String
    let menuEdit: String
    let menuUndo: String
    let menuRedo: String
    /// Named actions an icon-only control borrows so it can say what it
    /// does. No feature owns these, because half a dozen already share them.
    let actionClear: String
    let actionRemove: String
    let actionBack: String
    let actionSearch: String
    let actionMute: String
    let actionUnmute: String
    let actionPlay: String
    let actionPause: String
    let menuCut: String
    let menuCopy: String
    let menuPaste: String
    let menuSelectAll: String
    let menuWindow: String
    let menuMinimize: String
    let menuZoom: String
    let menuClose: String

    // MARK: Durations
    let minutes15: String
    let minutes30: String
    let hour1: String
    let hours2: String
    let hours4: String
    let hours8: String
    let indefinitely: String
    let indefinite: String

    // MARK: Panel — header & footer
    let panelSettings: String
    let panelQuit: String
    let panelHotkeyHint: String

    // MARK: Panel — keep awake card
    let keepAwakeTitle: String
    let keepAwakeEndsIn: String        // + remaining
    let keepAwakeUntilDisabled: String
    let keepAwakeNormalRules: String
    let keepAwakeUntilLabel: String
    let keepAwakeUntilStart: String
    let keepAwakeOptions: String
    let keepAwakeMouseJiggle: String
    let keepAwakeMouseJiggleCaption: String
    let keepAwakeMouseJiggleInterval: String
    let keepAwakeActiveIconLabel: String
    let keepAwakeActiveIconVorssaint: String
    let keepAwakeActiveIconCoffee: String
    let keepAwakeActiveIconEye: String
    let keepAwakeActiveIconMoon: String
    let keepAwakeActiveIconLight: String
    let keepAwakeIconTintLabel: String
    let keepAwakeIconTintOrange: String
    let keepAwakeIconTintGreen: String
    let keepAwakeIconTintBlue: String
    let keepAwakeIconTintPurple: String
    let keepAwakeIconTintPink: String
    let keepAwakeIconTintNone: String
    let durationLabel: String
    let clamshellTitle: String
    let clamshellOnCaption: String
    let clamshellNeedsSession: String
    let clamshellReady: String
    let clamshellNeedsPassword: String

    // MARK: Panel — system monitor
    let systemSection: String
    let temperatures: String
    let cpuLabel: String
    let gpuLabel: String
    let batteryLabel: String
    let usageSection: String
    let memorySection: String
    let memoryPressure: String
    let memorySwapUsed: String
    let memoryCompressed: String
    let memoryCachedFiles: String
    let pressureNormal: String
    let pressureWarning: String
    let pressureCritical: String
    let monitorUnavailable: String
    let energyAppsTitle: String
    let energyAppsIdle: String

    // MARK: Notifications
    let notifySessionEndedTitle: String
    let notifySessionEndedBody: String
    let notifyBatteryTitle: String
    let notifyBatteryBody: String

    // MARK: Administrator prompts (shown by macOS password dialogs)
    let adminPromptClamshellOn: String
    let adminPromptClamshellOff: String
    let adminPromptRecover: String
    let adminPromptUpdate: String
    let adminPromptSudoersInstall: String
    let adminPromptSudoersRemove: String

    // MARK: Settings — window & tabs
    let settingsTitle: String
    let tabGeneral: String
    let tabEnergy: String
    let tabMouse: String
    let tabSwitcher: String
    let tabAdvanced: String
    let tabAbout: String
    let tabReleaseNotes: String
    let releaseNotesOnUpdateToggle: String
    let minimalWindowPreviews: String
    let minimalWindowPreviewsCaption: String
    let previewSizeLabel: String
    let previewSizeNormal: String
    let previewSizeLarge: String
    let previewSizeXLarge: String
    let settingsGroupFeatures: String

    // MARK: Settings — advanced
    let advancedResetSection: String
    let advancedResetDescription: String
    let advancedClearButton: String
    let advancedCleared: String
    let advancedClearFailed: String
    let advancedClearConfirmTitle: String
    let advancedClearConfirmBody: String
    let advancedUninstallSection: String
    let advancedUninstallDescription: String
    let advancedUninstallButton: String
    let advancedUninstallConfirmTitle: String
    let advancedUninstallConfirmBody: String
    let advancedUninstallFailedTitle: String
    let advancedUninstallFailedBody: String

    // MARK: Settings — general
    let launchAtLogin: String
    let languageLabel: String
    let menuBarSection: String
    let showCountdown: String
    let globalHotkeySection: String
    let hotkeyToggle: String
    let hotkeyCaption: String

    // MARK: Settings — energy
    let sessionSection: String
    let defaultDurationLabel: String
    let keepAwakeAutoStart: String
    let keepAwakeAutoStartCaption: String
    let batteryProtectionSection: String
    let batteryDisableBelow: String
    let batteryNever: String
    let batteryProtectionCaption: String
    let clamshellSection: String
    let configuring: String
    let sudoersFailed: String
    let clamshellExplanation: String
    let dimScreenOnLidCloseTitle: String
    let dimScreenOnLidCloseCaption: String

    // MARK: Settings — mouse
    let scrollSection: String
    let invertMouseScroll: String
    let invertMouseScrollCaption: String
    let scrollTrackpadNote: String
    let scrollActiveNow: String
    let mouseNavigationActiveNow: String
    let smoothScrollName: String
    let smoothScrollCaption: String
    let smoothScrollStepLabel: String
    let mouseNavigationSection: String
    let mouseNavigationEnable: String
    let mouseNavigationCaption: String
    let middleClickSection: String
    let middleClickEnable: String
    let middleClickEnableCaption: String
    let middleClickDragConflict: String
    let middleClickNoTrackpad: String
    let middleClickTapPicker: String
    let middleClickTapOff: String
    let middleClickTapThreeFingers: String
    let middleClickTapFourFingers: String
    let middleClickTapCaption: String
    let quickToolsTab: String
    let quickToolShortcutToggle: String
    let ocrName: String
    let ocrCaption: String
    let ocrCopied: String
    let copiedToClipboard: String
    let ocrNoText: String
    let qrScanName: String
    let qrScanCaption: String
    let qrScanNone: String
    let colorPickerName: String
    let colorPickerCaption: String
    let colorPickerFormatLabel: String
    let colorPickerBareHexToggle: String
    let colorPickerPickNow: String
    let micMuteName: String
    let micUnmuteName: String
    let micMuteCaption: String
    let micMuteFollowCallAppsToggle: String
    let micMuteFollowCallAppsCaption: String
    let micMutedHUD: String
    let micUnmutedHUD: String
    let micMutePartialHUD: String
    let micUnmutePartialHUD: String
    let micRestoreExhaustedHUD: String
    let micManualRestore: String
    let micManualRestoreChecked: String
    let micMuteMenuBarToggle: String
    let micMuteMenuBarCaption: String
    let pastePlainName: String
    let pastePlainCaption: String
    let launcherName: String
    let launcherCaption: String
    let launcherOpenNow: String
    let launcherEditHint: String
    let launcherEmptyState: String
    let launcherAddSection: String
    let launcherKeysHint: String

    // MARK: Settings — switcher
    let switcherSection: String
    let switcherEnable: String
    let switcherEnableCaption: String
    let switcherUsageHint: String
    let switcherNoWindows: String
    let switcherIconRowMode: String
    let switcherIconRowModeCaption: String
    let switcherSimpleModeCaption: String
    let switcherShortcutHintApps: String
    let switcherShortcutHintWindows: String
    let switcherWindowShortcutCaption: String
    let switcherTakeOverSystemShortcuts: String
    let switcherTakeOverSystemShortcutsCaption: String
    let switcherAppearanceDelay: String
    let switcherAppearanceDelayCaption: String
    let switcherMaxColumns: String
    let switcherMaxColumnsCaption: String
    let switcherMaxColumnsAuto: String
    let switcherInstantSelection: String
    let switcherInstantSelectionCaption: String
    let switcherIgnoreHoverSelection: String
    let switcherIgnoreHoverSelectionCaption: String
    let switcherMergeTabs: String
    let switcherMergeTabsCaption: String
    let switcherWindowlessApps: String
    let switcherWindowlessAppsCaption: String
    let switcherWindowlessAppsOff: String
    let switcherWindowlessAppsFinder: String
    let switcherWindowlessAppsAll: String
    let switcherWindowlessAppsLockedFormat: String
    let switcherNoOpenWindow: String
    let switcherOtherDesktop: String
    let dockPreviewName: String
    let dockPreviewEnable: String
    let dockPreviewEnableCaption: String
    let dockPreviewCurrentSpaceOnlyCaption: String
    let dockPreviewBackgroundOpacity: String
    let dockPreviewBackgroundOpacityCaption: String
    let dockPreviewBackgroundOpacityGlassCaption: String
    let dockPreviewOpenDelay: String
    let dockPreviewOpenDelayCaption: String
    let dockPreviewQuitAppOnClose: String
    let dockPreviewQuitAppOnCloseCaption: String
    let dockPreviewKeepDockVisible: String
    let dockPreviewKeepDockVisibleCaption: String
    let dockPreviewOrderByCreation: String
    let dockPreviewOrderByCreationCaption: String
    let dockClickMinimize: String
    let dockClickMinimizeCaption: String
    let dockClickCycleWindows: String
    let dockClickCycleWindowsCaption: String
    let dockPreviewActiveNow: String
    let dockPreviewDockUnavailable: String
    let dockPreviewAutohideBeta: String
    let dockPreviewOpenWindow: String
    let dockPreviewCloseWindow: String
    let dockPreviewMinimizeWindow: String
    let dockPreviewRestoreWindow: String
    let dockPreviewPinPanel: String
    let dockPreviewUnpinPanel: String
    let dockPreviewPinned: String
    let dockPreviewClosePanel: String
    let dockPreviewPreviousWindow: String
    let dockPreviewNextWindow: String

    // MARK: Feature — cut & paste in Finder
    let cutPasteName: String
    let cutPasteEnable: String
    let cutPasteEnableCaption: String
    let cutPasteShowHUD: String
    let cutPasteShowHUDCaption: String
    let cutPasteHowTitle: String
    let cutPasteStep1: String
    let cutPasteStep2: String
    let cutPasteTextNote: String
    let cutPasteActiveNow: String
    let cutPasteAutomationNote: String
    let cutReadyTitle: String
    let cutReadyHint: String
    let cutCancel: String
    let cutDoneTitle: String
    let cutMovedSingular: String
    let cutMovedPluralFormat: String      // + count
    let cutSomeFailed: String
    let cutMovingTitle: String
    let cutMovingCountFormat: String      // + position, total

    // MARK: Feature — quit on last window close
    let autoQuitName: String
    let autoQuitEnable: String
    let autoQuitEnableCaption: String
    let autoQuitActiveNow: String
    let autoQuitHowTitle: String
    let autoQuitStep1: String
    let autoQuitStep2: String
    let autoQuitPredictableNote: String
    let autoQuitOngoingWorkNote: String
    let autoQuitExceptionsTitle: String
    let autoQuitExceptionsCaption: String
    let autoQuitExceptionsEmpty: String
    let autoQuitAddApp: String

    // MARK: Feature — complete app uninstaller
    let uninstallerName: String
    let uninstallerEnableCaption: String
    let uninstallerStep1: String
    let uninstallerStep2: String
    let uninstallerStep3: String
    let uninstallerMenuItem: String
    let uninstallerDropTitle: String
    let uninstallerDropSubtitle: String
    let uninstallerChoose: String
    let uninstallerPickerTitle: String
    let uninstallerPickerSearch: String
    let uninstallerLastUsedFormat: String   // + date
    let uninstallerNeverUsed: String
    let uninstallerSortName: String
    let uninstallerSortSize: String
    let uninstallerSizeUnavailable: String
    let uninstallerSortLastUsed: String
    let uninstallerPickerEmpty: String
    let uninstallerEmptyNote: String
    let uninstallerFDANote: String
    let uninstallerFDAGrant: String
    let uninstallerFDAHint: String
    let uninstallerFDARelaunch: String
    let uninstallerScanning: String
    let uninstallerRemoving: String
    let uninstallerFoundTitle: String
    let uninstallerSelectedFormat: String   // + selected, total
    let uninstallerSelectAll: String
    let uninstallerRemove: String
    let uninstallerCancel: String
    let uninstallerConfirmationExpired: String
    let uninstallerDoneTitle: String
    let uninstallerFreedFormat: String      // + size string
    let uninstallerSomeFailed: String
    let uninstallerFailedNeedsFDA: String
    let uninstallerFailedMoreFormat: String
    let uninstallerAnother: String
    let uninstallerCatApp: String
    let uninstallerCatSupport: String
    let uninstallerCatCaches: String
    let uninstallerCatPreferences: String
    let uninstallerCatContainers: String
    let uninstallerCatLogs: String
    let uninstallerCatState: String
    let uninstallerCatOther: String
    let uninstallerCommandBarBrowseTitle: String
    let uninstallerCommandBarToggle: String
    let uninstallerCommandBarCaption: String
    let uninstallerWatchTrashToggle: String
    let uninstallerWatchTrashCaption: String
    let uninstallerConfirmTrashCleanup: String
    let uninstallerTrashUnavailable: String
    let uninstallerCommandBarFinderTitle: String
    let uninstallerSelectionUnavailable: String
    let uninstallerRefusedNotApp: String
    let uninstallerRefusedSystemFormat: String        // + app name
    let uninstallerRefusedSharedFormat: String        // + app name
    let uninstallerRefusedNestedFormat: String        // + app name
    let uninstallerRefusedSelfFormat: String          // + Advanced tab name
    let uninstallerRefusedLinkFormat: String          // + app name
    let uninstallerRefusedUnidentifiedFormat: String  // + app name
    let uninstallerPickerHiddenNote: String

    // MARK: Feature — URL cleaner
    let urlCleanerName: String
    let urlCleanerEnable: String
    let urlCleanerEnableCaption: String
    let urlCleanerActiveNow: String
    let urlCleanerManualTitle: String
    let urlCleanerInputPlaceholder: String
    let urlCleanerOutputPlaceholder: String
    let urlCleanerPasteButton: String
    let urlCleanerCopyButton: String
    let urlCleanerClearButton: String
    let urlCleanerNoURL: String
    let urlCleanerNoChange: String
    let urlCleanerCleaned: String
    let urlCleanerCopied: String
    let urlCleanerLocalNote: String

    // MARK: Feature — Homebrew manager
    let homebrewName: String
    let homebrewEnableCaption: String
    let homebrewMissingTitle: String
    let homebrewMissingBody: String
    let homebrewInstallHomebrew: String
    let homebrewInstallHomebrewCaption: String
    let homebrewInstallHomebrewOpened: String
    let homebrewShellSetupTitle: String
    let homebrewShellSetupBody: String
    let homebrewShellSetupButton: String
    let homebrewShellSetupOpened: String
    let homebrewRefresh: String
    let homebrewCheckPackages: String
    let homebrewTrustTitle: String
    let homebrewTrustCaption: String
    let homebrewTrustButton: String
    let homebrewSearchPlaceholder: String
    let homebrewKeyboardHint: String
    let homebrewSearchButton: String
    let homebrewSearchResults: String
    let homebrewInstalled: String
    let homebrewAll: String
    let homebrewFormulas: String
    let homebrewCasks: String
    let homebrewNoPackages: String
    let homebrewDependencies: String
    let homebrewGroupDependencies: String
    let homebrewOrphans: String
    let homebrewOrphansNote: String
    let homebrewDependencyUpdatesFormat: String
    let homebrewNoSelection: String
    let homebrewDetailsTitle: String
    let homebrewInstall: String
    let homebrewUninstall: String
    let homebrewUpgrade: String
    let homebrewUpgradeAll: String
    let homebrewUpdateHomebrew: String
    let homebrewAllPackages: String
    let homebrewOpenTerminal: String
    let homebrewCancelOperation: String
    let homebrewClearLog: String
    let homebrewLastLogView: String
    let homebrewLastLogHide: String
    let homebrewLogTitle: String
    let homebrewVersion: String
    let homebrewDescription: String
    let homebrewHomepage: String
    let homebrewPopularity: String
    let homebrewPopularityFormat: String
    let homebrewInstalledBadge: String
    let homebrewNotInstalledBadge: String
    let homebrewUpdates: String
    let homebrewUpdateAvailableBadge: String
    let homebrewLatestVersion: String
    let homebrewConfirmInstallTitle: String
    let homebrewConfirmInstallBodyFormat: String
    let homebrewConfirmUninstallTitle: String
    let homebrewConfirmUninstallBodyFormat: String
    let homebrewConfirmUpgradeTitle: String
    let homebrewConfirmUpgradeBodyFormat: String
    let homebrewConfirmUpgradeAllTitle: String
    let homebrewConfirmUpgradeAllBody: String
    let homebrewConfirmUpdateHomebrewTitle: String
    let homebrewConfirmUpdateHomebrewBody: String
    let homebrewTerminalFallback: String
    let homebrewLoading: String
    let homebrewSearchEmpty: String
    let homebrewOperationInstallFormat: String
    let homebrewOperationUninstallFormat: String
    let homebrewOperationUpgradeFormat: String
    let homebrewOperationUpgradeAll: String
    let homebrewOperationUpdateHomebrew: String
    let homebrewOperationInstalledFormat: String
    let homebrewOperationUninstalledFormat: String
    let homebrewOperationUpgradedFormat: String
    let homebrewOperationUpgradedAll: String
    let homebrewOperationUpdatedHomebrew: String
    let homebrewOperationFailedFormat: String
    let homebrewOperationCancelled: String
    let homebrewOperationPreparing: String
    let homebrewOperationDownloading: String
    let homebrewOperationInstalling: String
    let homebrewOperationUninstalling: String
    let homebrewOperationUpgrading: String
    let homebrewOperationFinalizing: String
    let homebrewOperationRefreshing: String
    let homebrewOperationTerminal: String
    let homebrewOperationElapsedFormat: String
    let homebrewOperationShowDetails: String
    let homebrewOperationHideDetails: String
    let homebrewOperationTechnicalLog: String
    let homebrewOperationProgressUnknown: String

    // MARK: Feature — local media tools
    let mediaName: String
    let mediaEnableCaption: String
    let mediaLocalNote: String
    let mediaToolVideo: String
    let mediaToolGIF: String
    let mediaToolImage: String
    let mediaToolText: String
    let mediaSelectFile: String
    let mediaDropHint: String
    let mediaOutput: String
    let mediaOutputAutomatic: String
    let mediaChooseOutput: String
    let mediaStartVideo: String
    let mediaStartGIF: String
    let mediaStartImage: String
    let mediaStartConvertPDF: String
    let mediaStartText: String
    let mediaCancel: String
    let mediaStartTime: String
    let mediaEndTime: String
    let mediaQuality: String
    let mediaCompressionLow: String
    let mediaCompressionMedium: String
    let mediaCompressionHigh: String
    let mediaCompressionLowDescription: String
    let mediaCompressionMediumDescription: String
    let mediaCompressionHighDescription: String
    let mediaMaxSize: String
    let mediaSizingResolution: String
    let mediaSizingFileSize: String
    let mediaTargetSize: String
    let mediaTargetSizeHint: String
    let mediaErrorTargetTooSmall: String
    let mediaMegabytesSuffix: String
    let mediaWidth: String
    let mediaFPS: String
    let mediaKeepAudio: String
    let mediaCodec: String
    let mediaFormat: String
    let mediaStripMetadata: String
    let mediaLoopGIF: String
    let mediaOCRMode: String
    let mediaOCRAccurate: String
    let mediaOCRFast: String
    let mediaLanguageCorrection: String
    let mediaTextOutputNote: String
    let mediaRunning: String
    let mediaCompleted: String
    let mediaCancelled: String
    let mediaOpenInFinder: String
    let mediaCopyText: String
    let mediaRunAgain: String
    let mediaEmptyText: String
    let mediaResultSavedFormat: String
    let mediaResultSizeFormat: String
    let mediaResultGrewCaption: String
    let mediaErrorNoFile: String
    let mediaErrorNoVideo: String
    let mediaErrorSameOutput: String
    let mediaErrorUnsupported: String

    // MARK: Feature — temporary shelf
    let shelfName: String
    let shelfEnable: String
    let shelfEnableCaption: String
    let shelfHowTitle: String
    let shelfStep1: String
    let shelfStep2: String
    let shelfStep3: String
    let shelfShakeToggle: String
    let shelfShakeCaption: String
    let shelfShiftToggle: String
    let shelfShiftCaption: String
    let shelfDropZoneToggle: String
    let shelfDropZoneCaption: String
    let shelfDropZoneCaptionTopCenter: String
    let shelfDropZoneLabel: String
    let shelfDockPlacement: String
    let shelfDockMenuBar: String
    let shelfDockTopCenter: String
    let shelfDockIslandNote: String
    let shelfCollapse: String
    let shelfBehaviorTitle: String
    let shelfCloseAfterDrop: String
    let shelfCloseAfterDropCaption: String
    let shelfRemoveAfterDrop: String
    let shelfRemoveAfterDropCaption: String
    let shelfExclusionsTitle: String
    let shelfExclusionsEmpty: String
    let shelfExclusionsCaption: String
    let shelfPin: String
    let shelfUnpin: String
    let extraBrightnessName: String
    let extraBrightnessCaption: String
    let extraBrightnessLevelLabel: String
    let extraBrightnessUnsupported: String
    let shelfHotkeyLabel: String
    let shelfOpenNow: String
    let shelfNoPermission: String
    let shelfMenuItem: String
    let shelfTitle: String
    let shelfEmpty: String
    let shelfClearAll: String
    let shelfRemoveSelected: String
    let shelfSelectedFormat: String      // + count
    let shelfHint: String
    let shelfItemImage: String
    // Three forms, not two: Russian and Ukrainian agree a noun with the number
    // in front of it as one, as two through four, and as five or more. Every other
    // language here needs only the first and the last, and repeats the last
    // in the middle slot. A pile always holds two or more, so the items count
    // has no singular of its own.
    let shelfTooltipItemsFormat: String      // + count, five or more
    let shelfTooltipItemsFew: String         // + count, two through four
    let shelfTooltipImageSingular: String    // + count == 1
    let shelfTooltipImageFew: String         // + count, two through four
    let shelfTooltipImagePlural: String      // + count
    let shelfTooltipFileSingular: String     // + count == 1
    let shelfTooltipFileFew: String          // + count, two through four
    let shelfTooltipFilePlural: String       // + count
    let shelfTooltipNoteSingular: String     // + count == 1
    let shelfTooltipNoteFew: String          // + count, two through four
    let shelfTooltipNotePlural: String       // + count
    let shelfTooltipLinkSingular: String     // + count == 1
    let shelfTooltipLinkFew: String          // + count, two through four
    let shelfTooltipLinkPlural: String       // + count
    let shelfActionOpen: String
    let shelfActionOpenWith: String
    let shelfActionShare: String
    let shelfActionPin: String
    let shelfActionUnpin: String

    // MARK: Panel — per-app breakdown
    let breakdownMeasuring: String

    // MARK: Panel — volume mixer
    let mixerSection: String
    let mixerEmpty: String
    let mixerUnavailable: String
    let mixerPermissionBody: String
    let mixerResetTooltip: String
    let mixerOutputDefault: String
    let mixerOutputCurrent: String
    let mixerOutputUnavailable: String
    let mixerOutputFallback: String
    let mixerBypassedCaption: String
    let mixerOtherAudioName: String
    let mixerOutputTooltip: String
    let mixerAirPlayChooseSpeaker: String
    let mixerSystemOutputTitle: String
    let mixerSystemOutputNoDevices: String
    let mixerSystemOutputTooltip: String
    let mixerSystemOutputErrorFormat: String
    let mixerLowerOnHeadphonesDisconnect: String
    let mixerLowerOnHeadphonesDisconnectCaption: String
    let mixerHeadphonesDisconnectVolume: String
    let preciseVolumeRollerEnable: String
    let preciseVolumeRollerCaption: String
    let preciseVolumeRollerTapFailed: String
    let soundOutputSwitcherTitle: String
    let soundOutputSwitcherEnable: String
    let soundOutputSwitcherCaption: String
    let soundOutputSwitcherDevices: String
    let soundOutputSwitcherNoAvailableSelection: String
    let mixerInputTitle: String
    let mixerInputNoDevices: String
    let mixerInputUnavailable: String
    let mixerInputFallback: String
    let mixerInputTooltip: String
    let mixerInputErrorFormat: String
    let mixerVisibleApps: String
    let mixerAllShown: String
    let mixerHiddenCountLabel: String
    let mixerHideFromList: String

    // MARK: Panel — audio device priority
    let audioPrioritySection: String
    let audioPriorityOutputEnable: String
    let audioPriorityInputEnable: String
    let audioPriorityOutputList: String
    let audioPriorityInputList: String
    let audioPriorityMoveUp: String
    let audioPriorityMoveDown: String
    let audioPriorityUnavailable: String
    let audioPriorityRemove: String
    let audioPriorityCurrent: String
    let audioPriorityCaption: String

    // MARK: Settings — updates
    let updatesSection: String
    let autoCheckToggle: String
    let includeBetaUpdatesToggle: String
    let includeBetaUpdatesCaption: String
    let betaBadgeLabel: String
    let checkNowButton: String
    let updateChecking: String
    let updateUpToDate: String
    let updateAvailablePrefix: String  // + version
    let updateInstallButton: String
    let updateDownloading: String
    let updateInstalling: String
    let updateFailedPrefix: String
    let updateLastChecked: String
    let updateNotifyTitle: String
    let updateInstallFailedBody: String
    let updateNeedsApplicationsTitle: String
    let updateNeedsApplicationsBody: String
    let menuCheckUpdates: String

    // MARK: Permissions (shared by Settings & onboarding)
    let permissionRequired: String
    let permissionAccessibility: String
    let permissionScreenRecording: String
    let permissionGranted: String
    let permissionMissing: String
    let permissionOpenSettings: String
    let permissionRequest: String
    let permissionRestartNote: String

    // MARK: Secure input
    let secureInputTitle: String
    let secureInputHeldFormat: String
    let secureInputUnattributed: String
    let secureInputUnidentified: String
    let secureInputRevealFormat: String
    // The switcher page's captions: there secure input costs the switcher its
    // keys rather than typing, and ⌘Tab reaches the macOS switcher until it ends.
    let secureInputSwitcherHeldFormat: String
    let secureInputSwitcherUnattributed: String
    let secureInputSwitcherUnidentified: String

    // MARK: About
    let aboutDescription: String
    let versionPrefix: String
    let reviewIntro: String
    let reviewHighlights: String
    let viewOnGitHub: String

    // MARK: Onboarding
    let obContinue: String
    let obBack: String
    let obSkipStep: String
    let obStart: String
    let obStepWelcomeTitle: String
    let obStepWelcomeBody: String
    let obWelcomeBullet1Title: String
    let obWelcomeBullet1Body: String
    let obWelcomeBullet2Title: String
    let obWelcomeBullet2Body: String
    let obWelcomeBullet3Title: String
    let obWelcomeBullet3Body: String
    let obLanguageLabel: String
    let obStepAccessibilityTitle: String
    let obStepAccessibilityBody: String
    let obAccessibilityWhy: String
    let obStepRecordingTitle: String
    let obStepRecordingBody: String
    let obRecordingWhy: String
    let obStepMonitorTitle: String
    let obStepMonitorBody: String
    let obMonitorNoPermission: String
    let obStepOptionalTitle: String
    let obStepOptionalBody: String
    let obStepStatusTitle: String
    let obStepStatusBody: String
    let obStatusRecheck: String
    let obStepDoneTitle: String
    let obStepDoneBody: String
    let obDoneHint: String
    let obWhatsNewTitle: String
    let obWhatsNewFallback: String
    let obLanguageUpdateTitle: String
    let obLanguageUpdateBody: String
    let obPurposeTitle: String
    let obPurposeBody: String
    let obPurposeSkip: String

    // MARK: Settings — monitor / menu bar metrics
    let tabMonitor: String
    let monitorMenuBarSection: String
    let monitorMenuBarPreview: String
    let monitorMenuBarCaption: String
    let monitorCombineTemperatures: String
    let monitorCombineTemperaturesCaption: String
    let monitorSeparateMenuBarMetrics: String
    let monitorSeparateMenuBarMetricsCaption: String
    let monitorNetworkUploadFirst: String
    let monitorShowCPU: String
    let monitorShowMemory: String
    let monitorShowNetwork: String
    let monitorShowPowerLabel: String
    let monitorIntervalLabel: String
    let monitorInterval1: String
    let monitorInterval2: String
    let monitorInterval5: String
    let monitorPanelSection: String
    let panelNavigationMode: String
    let panelNavigationCaption: String
    let panelFooterSections: String
    let panelFooterList: String
    let betaBadge: String
    let betaFeatureWarning: String

    // MARK: Panel — network
    let networkSection: String
    let networkIPAddresses: String
    let networkLocalIP: String
    let networkDownload: String
    let networkUpload: String
    let networkThisSession: String
    let networkMeasuring: String
    let networkApps: String
    let networkAppsIdle: String

    // MARK: Panel — disk
    let diskSection: String
    let diskUsed: String
    let diskFree: String
    let diskMenuBarStyleLabel: String
    let diskMenuBarUsedPercentage: String
    let diskMenuBarAvailableSpace: String
    let diskMenuBarUsedSpace: String
    let diskAvailable: String
    let diskPurgeable: String
    let diskInternal: String
    let diskExternal: String
    let diskSelect: String
    let diskRead: String
    let diskWrite: String
    let diskSMARTStatus: String
    let diskSMARTUnavailable: String
    let diskTotalRead: String
    let diskTotalWritten: String
    let diskTemperature: String
    let diskHealth: String
    let diskPowerCycles: String
    let diskPowerOnHours: String
    let diskUnsafeShutdowns: String
    let diskMediaErrors: String
    let diskEject: String
    let diskEjectAll: String
    let diskEjecting: String
    let diskReadyToRemove: String
    let diskEjectFailed: String
    let diskProtectionCaption: String
    let diskNoExternal: String
    let diskOpenInFinder: String
    let diskStorageSettings: String
    let diskNoDisks: String

    // MARK: Panel — power
    let powerSection: String
    let powerSystem: String
    let powerAdapter: String
    let powerBattery: String
    let powerCharging: String
    let powerOnBattery: String
    let powerPluggedIn: String
    let powerUnavailable: String
    let powerAdapterMaxFormat: String   // + rated watts, e.g. "30 W max"
    let monitorShowGPU: String
    let monitorShowCPUTemperature: String
    let monitorShowGPUTemperature: String
    let monitorShowBatteryTemperature: String
    let monitorShowPeripheralBattery: String
    let peripheralBatteryNoDevices: String
    let monitorGraphsSection: String

    // MARK: Update notification + onboarding menu bar setup
    let updateBannerTitle: String
    let updateBannerAction: String
    let obStepMenuBarTitle: String
    let obStepMenuBarBody: String
    let obStepMenuBarNote: String
    let monitorMenuBarPresetLabel: String
    let menuBarPresetReadable: String
    let menuBarPresetDense: String
    let menuBarSpacingLabel: String
    let menuBarSpacingStandard: String
    let menuBarSpacingCompact: String
    let menuBarHideIconToggle: String
    let menuBarHideIconCaption: String
    let monitorLabelStyleLabel: String
    let menuBarLabelStyleCompact: String
    let menuBarLabelStyleClassic: String
    let monitorMemoryStyleLabel: String
    let monitorMemoryPressureDot: String
    let memoryStyleDot: String
    let memoryStylePercent: String
    let memoryStyleBoth: String
    // MARK: System uptime, battery health, speed test
    let systemUptime: String
    let batteryCharge: String
    let powerHealth: String
    let powerCycles: String
    let speedTestRun: String
    let speedTestAgain: String
    let speedTestLatency: String
    let speedTestTesting: String
    let speedTestFailed: String

    // MARK: Per-item panel config (Settings + onboarding)
    let monitorShowInPanel: String
    let disclosureExpanded: String
    let disclosureCollapsed: String
    let panelHideItem: String
    let panelShowItem: String
    let panelHiddenItem: String
    let monitorItemUptime: String
    let monitorItemNetSpeed: String
    let monitorItemNetTotals: String
    let monitorItemNetTest: String
    let monitorItemDiskUsage: String
    let monitorItemDiskActivity: String
    let monitorItemDiskSMART: String
    let monitorItemDiskProtection: String
    let monitorItemDiskTools: String
    let monitorPanelConfigHint: String
    let monitorOrderHint: String
    let obStepPanelTitle: String
    let obStepPanelBody: String
    let obStepPanelNavigationTitle: String
    let obStepPanelNavigationBody: String

    // MARK: Cleaning mode
    let cleaningMenuItem: String
    let utilitiesSection: String
    let quickControlsSection: String
    let panelCategoryWindows: String
    let panelCategoryInput: String
    let panelCategoryFiles: String
    let windowMaximizeName: String
    let windowMaximizeCaption: String
    let windowMaximizeActiveNow: String
    let windowMaximizeNeedsAccessibility: String
    let keyDebounceName: String
    let keyDebounceEnable: String
    let keyDebounceCaption: String
    let keyDebounceActiveNow: String
    let keyDebounceGlobalWindow: String
    let keyDebouncePerKeySection: String
    let keyDebouncePerKeyCaption: String
    let keyDebounceKeyLabel: String
    let keyDebounceWindowLabel: String
    let keyDebounceAddKey: String
    let keyDebounceNoOverrides: String
    let keyDebounceRemoveKey: String
    let cleaningPanelCaption: String
    let cleaningOverlayTitle: String
    let cleaningOverlaySubtitle: String
    let cleaningOverlayUnlock: String
    let cleaningOverlayMouseHint: String
    let cleaningKeepScreenVisibleToggle: String
    let cleaningKeepScreenVisibleCaption: String
    let cleaningStartNow: String
    let cleaningNeedsAxTitle: String
    let cleaningNeedsAxBody: String

    // MARK: Support / donate
    let tabSupport: String
    let shortcutsPageCaption: String
    let shortcutsPageTitle: String
    let settingsSearchPlaceholder: String
    let donateHeading: String
    let donateMessage: String
    let donateButton: String
    let donateThanks: String
    let supportIntroTitle: String
    let supportIntroMessage: String
    let supportIntroStarButton: String
    let supportIntroStarMessage: String
    /// A quiet line under the donation button inviting a GitHub star instead.
    let supportIntroStarHint: String
    let supportIntroCoffeeButton: String
    let supportIntroLaterButton: String
    let supportIntroDoneButton: String
    let discordIntroTitle: String
    let discordIntroMessage: String
    let discordIntroJoinButton: String
    let communityIntroTitle: String
    let communityIntroMessage: String
    let communityIntroFollowButton: String
    let homebrewOfficialIntroTitle: String
    let homebrewOfficialIntroMessage: String
    let homebrewOfficialIntroInstallLabel: String
    let homebrewOfficialIntroMigrationTitle: String
    let homebrewOfficialIntroMigrationMessage: String
    let homebrewOfficialIntroCopyButton: String
    let updateShowcaseTitle: String
    let updateShowcaseMessage: String
    let updateShowcaseUnavailable: String
    let updateShowcaseRestart: String
    let showMenuBarIcon: String
    let menuBarIconStillHiddenTitle: String
    let menuBarIconStillHiddenBody: String
    let menuBarIconManagerHintFormat: String  // + manager name (twice)
    let menuBarIconDisallowedBody: String

    // MARK: Configurable shortcuts
    let shortcutRecording: String
    let shortcutReset: String
    let shortcutNone: String
    let shortcutClear: String
    let shortcutInvalid: String
    let shortcutPressKeys: String
    let shortcutEscapeHint: String
    let shortcutDeleteHint: String
    let shortcutNotCaptured: String
    let shortcutConflictFormat: String
    let shortcutTakeOverOffer: String
    let shortcutTakeOverAction: String
    let shortcutTakeOverCaption: String
    let shortcutTakeOverDismiss: String
    let shortcutUnavailable: String
    let shelfShortcutToggle: String
    let switcherUsageHintFormat: String

    // MARK: Media keys
    let musicBlockSection: String
    let musicBlockTitle: String
    let musicBlockCaption: String
    let musicBlockUnavailable: String
    let musicBlockReplacementLabel: String
    let musicBlockReplacementNone: String
    let musicBlockReplacementBlocked: String
    let musicBlockChooseApp: String
    let musicBlockPlayReplacement: String

    // MARK: Cleaner
    let cleanerName: String
    let cleanerIntroTitle: String
    let cleanerIntroCaption: String
    let cleanerScan: String
    let cleanerScanning: String
    let cleanerCleaning: String
    let cleanerCatLeftovers: String
    let cleanerCatLoginItems: String
    let cleanerCatCaches: String
    let cleanerCatLogs: String
    let cleanerCatDeveloper: String
    let cleanerCatTrash: String
    let cleanerLeftoversNote: String
    let cleanerLoginItemsNote: String
    let cleanerTrashNote: String
    let cleanerCatDeviceBackups: String
    let cleanerDeviceBackupsCaption: String
    let cleanerCatScreenshots: String
    let cleanerScreenshotsCaptionFormat: String
    let cleanerScreenshotsSettingCaption: String
    let cleanerScreenshotsAfterFormat: String
    let cleanerNothingFound: String
    let cleanerClean: String
    let cleanerDoneNote: String
    let cleanerAgain: String
    let cleanerRevealInFinder: String
    let cleanerPanelCaption: String
    let cleanerSafeSection: String
    let cleanerOptionalSection: String
    let cleanerCatOtherCaches: String
    let cleanerCachesCaption: String
    let cleanerLogsCaption: String
    let cleanerDeveloperCaption: String
    let cleanerLoginItemsCaption: String
    let cleanerLeftoversCaption: String
    let cleanerOtherCachesCaption: String
    let cleanerCleanSizeFormat: String      // + size string
    let cleanerScheduleTitle: String
    let cleanerScheduleOff: String
    let cleanerScheduleDaily: String
    let cleanerScheduleWeekly: String
    let cleanerScheduleCaption: String
    let cleanerScheduleLastFormat: String   // + size string
    let cleanerAutoNotificationFormat: String  // + size string
    let cleanerScheduleNextFormat: String   // + relative date and time
    let cleanerScheduleRanFormat: String    // + relative date and time
    let cleanerScheduleNotifyToggle: String
    let cleanerNotifDenied: String
    let cleanerNotifOpenSettings: String
    let launchAtLoginNeedsApplications: String
    let launchAtLoginNeedsApproval: String
    let ocrRemoveLineBreaksToggle: String
    let ocrRemoveLineBreaksCaption: String
    let ocrQRToggle: String
    let ocrQRCaption: String
    let ocrQRCopied: String
    let qrResultTitle: String
    let qrResultCopy: String
    let qrResultOpen: String
    let highlightsTitle: String
    let highlightsTitleClipboardRedesign: String
    let highlightsTitleWindowLayout: String
    let highlightsTitleQuitProtection: String
    let highlightsTitleRecorderBlur: String
    let highlightsCaptionDockPreview: String
    let highlightsCaptionScreenshot: String
    let highlightsCaptionSnippetLibrary: String
    let highlightsCaptionCapturePalette: String
    let highlightsCaptionClipboardRedesign: String
    let highlightsCaptionWindowLayout: String
    let highlightsCaptionQuitProtection: String
    let highlightsCaptionRecorderBlur: String
    let highlightsConfigure: String
    let highlightsTry: String
    let highlightsSeeAll: String
    let switcherCurrentSpaceOnly: String
    let switcherCurrentSpaceOnlyCaption: String
    let shelfFileMissing: String
    let previewSizeSmall: String
    let mixerSoundEffectsOutputTitle: String
    let mixerSoundEffectsOutputTooltip: String
    let monitorOpenActivityMonitor: String
    let dockClickHide: String
    let dockClickHideCaption: String
    let monitorMemoryMetricLabel: String
    let memoryMetricUsed: String
    let memoryMetricApp: String
    let keepAwakeRightClickToggle: String
    let keepAwakeRightClickToggleCaption: String
    let urlCleanerRulesTitle: String
    let urlCleanerRulesCaption: String
    let urlCleanerRulesCoverageCaption: String
    let urlCleanerRulesAllSites: String
    let urlCleanerRulesCountSingular: String
    let urlCleanerRulesCountPluralFormat: String   // + count
    let urlCleanerRulesAddSite: String
    let urlCleanerRulesParameterPlaceholder: String
    let urlCleanerRulesMatchCaption: String
    let urlCleanerRulesAddButton: String
    let urlCleanerRulesRemoveButton: String
    let urlCleanerRulesRemoveSiteButton: String
    let urlCleanerRulesRestoreSiteButton: String
    let urlCleanerRemovedFormat: String            // + comma separated names
    let switcherSearchPin: String
    let switcherSearchPinCaption: String
    let invertVerticalScroll: String
    let invertHorizontalScroll: String
    let scrollHorizontalName: String
    let zoomSection: String
    let zoomControlNote: String
    let pinchZoom: String
    let scrollHorizontalModifierLabel: String
    let scrollHorizontalCommandKey: String
    let scrollHorizontalCaption: String
    let switcherShowShortcutHints: String
    let switcherShowShortcutHintsCaption: String
    let uninstallerHomebrewPackageFormat: String
    let uninstallerHomebrewCheckFailed: String
    let shelfEdgeToggle: String
    let shelfEdgeCaption: String
    let focusFollowsMouseName: String
    let focusFollowsMouseCaption: String
    let focusFollowsMouseDelay: String
    let focusFollowsMouseRaise: String
    let focusFollowsMouseWaitForStop: String
    let switcherMinimizedPlacementLabel: String
    let switcherTreatHiddenAppsLikeMinimized: String
    let switcherMinimizedPlacementNormal: String
    let switcherMinimizedPlacementEnd: String
    let switcherMinimizedPlacementHidden: String
    let switcherShowFullscreenWindows: String
    let switcherScreenPlacementLabel: String
    let switcherScreenPlacementPointer: String
    let switcherScreenPlacementMenuBar: String
    let switcherScreenPlacementActiveWindow: String
    let switcherScreenPlacementCaption: String
    let switcherCurrentDisplayOnly: String
    let switcherCurrentDisplayOnlyCaption: String
    let smoothScrollResponseLabel: String
    let smoothScrollCoastLabel: String
    let mouseAccelerationName: String
    let mouseAccelerationCaption: String
    let linearScrollName: String
    let linearScrollCaption: String
    let linearScrollLinesLabel: String
    let scrollSpeedName: String
    let scrollSpeedCaption: String
    let scrollSpeedMultiplierLabel: String
    let shelfClearOnClose: String
    let shelfClearOnCloseCaption: String
    let shelfShortcutFinderSelection: String
    let shelfShortcutFinderSelectionCaption: String
    let spacesOrderName: String
    let spacesOrderCaption: String
    let quitAppsName: String
    let quitAppsCaption: String

    /// Memberwise initializer. The catalog is a class so that reading one
    /// field no longer copies all 1101: the static language instances
    /// are immutable, so sharing one reference is indistinguishable from
    /// copying the value.
    init(
        statusIdleTooltip: String,
        statusActiveUntil: String,
        statusActiveIndefinite: String,
        menuEnableAwake: String,
        menuDisableAwake: String,
        menuActivateFor: String,
        menuSettings: String,
        menuAbout: String,
        menuQuit: String,
        menuHide: String,
        menuHideOthers: String,
        menuShowAll: String,
        menuEdit: String,
        menuUndo: String,
        menuRedo: String,
        actionClear: String,
        actionRemove: String,
        actionBack: String,
        actionSearch: String,
        actionMute: String,
        actionUnmute: String,
        actionPlay: String,
        actionPause: String,
        menuCut: String,
        menuCopy: String,
        menuPaste: String,
        menuSelectAll: String,
        menuWindow: String,
        menuMinimize: String,
        menuZoom: String,
        menuClose: String,
        minutes15: String,
        minutes30: String,
        hour1: String,
        hours2: String,
        hours4: String,
        hours8: String,
        indefinitely: String,
        indefinite: String,
        panelSettings: String,
        panelQuit: String,
        panelHotkeyHint: String,
        keepAwakeTitle: String,
        keepAwakeEndsIn: String,
        keepAwakeUntilDisabled: String,
        keepAwakeNormalRules: String,
        keepAwakeUntilLabel: String,
        keepAwakeUntilStart: String,
        keepAwakeOptions: String,
        keepAwakeMouseJiggle: String,
        keepAwakeMouseJiggleCaption: String,
        keepAwakeMouseJiggleInterval: String,
        keepAwakeActiveIconLabel: String,
        keepAwakeActiveIconVorssaint: String,
        keepAwakeActiveIconCoffee: String,
        keepAwakeActiveIconEye: String,
        keepAwakeActiveIconMoon: String,
        keepAwakeActiveIconLight: String,
        keepAwakeIconTintLabel: String,
        keepAwakeIconTintOrange: String,
        keepAwakeIconTintGreen: String,
        keepAwakeIconTintBlue: String,
        keepAwakeIconTintPurple: String,
        keepAwakeIconTintPink: String,
        keepAwakeIconTintNone: String,
        durationLabel: String,
        clamshellTitle: String,
        clamshellOnCaption: String,
        clamshellNeedsSession: String,
        clamshellReady: String,
        clamshellNeedsPassword: String,
        systemSection: String,
        temperatures: String,
        cpuLabel: String,
        gpuLabel: String,
        batteryLabel: String,
        usageSection: String,
        memorySection: String,
        memoryPressure: String,
        memorySwapUsed: String,
        memoryCompressed: String,
        memoryCachedFiles: String,
        pressureNormal: String,
        pressureWarning: String,
        pressureCritical: String,
        monitorUnavailable: String,
        energyAppsTitle: String,
        energyAppsIdle: String,
        notifySessionEndedTitle: String,
        notifySessionEndedBody: String,
        notifyBatteryTitle: String,
        notifyBatteryBody: String,
        adminPromptClamshellOn: String,
        adminPromptClamshellOff: String,
        adminPromptRecover: String,
        adminPromptUpdate: String,
        adminPromptSudoersInstall: String,
        adminPromptSudoersRemove: String,
        settingsTitle: String,
        tabGeneral: String,
        tabEnergy: String,
        tabMouse: String,
        tabSwitcher: String,
        tabAdvanced: String,
        tabAbout: String,
        tabReleaseNotes: String,
        releaseNotesOnUpdateToggle: String,
        minimalWindowPreviews: String,
        minimalWindowPreviewsCaption: String,
        previewSizeLabel: String,
        previewSizeNormal: String,
        previewSizeLarge: String,
        previewSizeXLarge: String,
        settingsGroupFeatures: String,
        advancedResetSection: String,
        advancedResetDescription: String,
        advancedClearButton: String,
        advancedCleared: String,
        advancedClearFailed: String,
        advancedClearConfirmTitle: String,
        advancedClearConfirmBody: String,
        advancedUninstallSection: String,
        advancedUninstallDescription: String,
        advancedUninstallButton: String,
        advancedUninstallConfirmTitle: String,
        advancedUninstallConfirmBody: String,
        advancedUninstallFailedTitle: String,
        advancedUninstallFailedBody: String,
        launchAtLogin: String,
        languageLabel: String,
        menuBarSection: String,
        showCountdown: String,
        globalHotkeySection: String,
        hotkeyToggle: String,
        hotkeyCaption: String,
        sessionSection: String,
        defaultDurationLabel: String,
        keepAwakeAutoStart: String,
        keepAwakeAutoStartCaption: String,
        batteryProtectionSection: String,
        batteryDisableBelow: String,
        batteryNever: String,
        batteryProtectionCaption: String,
        clamshellSection: String,
        configuring: String,
        sudoersFailed: String,
        clamshellExplanation: String,
        dimScreenOnLidCloseTitle: String,
        dimScreenOnLidCloseCaption: String,
        scrollSection: String,
        invertMouseScroll: String,
        invertMouseScrollCaption: String,
        scrollTrackpadNote: String,
        scrollActiveNow: String,
        mouseNavigationActiveNow: String,
        smoothScrollName: String,
        smoothScrollCaption: String,
        smoothScrollStepLabel: String,
        mouseNavigationSection: String,
        mouseNavigationEnable: String,
        mouseNavigationCaption: String,
        middleClickSection: String,
        middleClickEnable: String,
        middleClickEnableCaption: String,
        middleClickDragConflict: String,
        middleClickNoTrackpad: String,
        middleClickTapPicker: String,
        middleClickTapOff: String,
        middleClickTapThreeFingers: String,
        middleClickTapFourFingers: String,
        middleClickTapCaption: String,
        quickToolsTab: String,
        quickToolShortcutToggle: String,
        ocrName: String,
        ocrCaption: String,
        ocrCopied: String,
        ocrNoText: String,
        colorPickerName: String,
        colorPickerCaption: String,
        colorPickerFormatLabel: String,
        colorPickerBareHexToggle: String,
        colorPickerPickNow: String,
        micMuteName: String,
        micUnmuteName: String,
        micMuteCaption: String,
        micMuteFollowCallAppsToggle: String,
        micMuteFollowCallAppsCaption: String,
        micMutedHUD: String,
        micUnmutedHUD: String,
        micMutePartialHUD: String,
        micUnmutePartialHUD: String,
        micRestoreExhaustedHUD: String,
        micManualRestore: String,
        micManualRestoreChecked: String,
        micMuteMenuBarToggle: String,
        micMuteMenuBarCaption: String,
        pastePlainName: String,
        pastePlainCaption: String,
        launcherName: String,
        launcherCaption: String,
        launcherOpenNow: String,
        launcherEditHint: String,
        launcherEmptyState: String,
        launcherAddSection: String,
        launcherKeysHint: String,
        switcherSection: String,
        switcherEnable: String,
        switcherEnableCaption: String,
        switcherUsageHint: String,
        switcherNoWindows: String,
        switcherIconRowMode: String,
        switcherIconRowModeCaption: String,
        switcherSimpleModeCaption: String,
        switcherShortcutHintApps: String,
        switcherShortcutHintWindows: String,
        switcherWindowShortcutCaption: String,
        switcherTakeOverSystemShortcuts: String,
        switcherTakeOverSystemShortcutsCaption: String,
        switcherAppearanceDelay: String,
        switcherAppearanceDelayCaption: String,
        switcherMaxColumns: String,
        switcherMaxColumnsCaption: String,
        switcherMaxColumnsAuto: String,
        switcherInstantSelection: String,
        switcherInstantSelectionCaption: String,
        switcherIgnoreHoverSelection: String,
        switcherIgnoreHoverSelectionCaption: String,
        switcherMergeTabs: String,
        switcherMergeTabsCaption: String,
        switcherWindowlessApps: String,
        switcherWindowlessAppsCaption: String,
        switcherWindowlessAppsOff: String,
        switcherWindowlessAppsFinder: String,
        switcherWindowlessAppsAll: String,
        switcherWindowlessAppsLockedFormat: String,
        switcherNoOpenWindow: String,
        switcherOtherDesktop: String,
        dockPreviewName: String,
        dockPreviewEnable: String,
        dockPreviewEnableCaption: String,
        dockPreviewCurrentSpaceOnlyCaption: String,
        dockPreviewBackgroundOpacity: String,
        dockPreviewBackgroundOpacityCaption: String,
        dockPreviewBackgroundOpacityGlassCaption: String,
        dockPreviewOpenDelay: String,
        dockPreviewOpenDelayCaption: String,
        dockPreviewQuitAppOnClose: String,
        dockPreviewQuitAppOnCloseCaption: String,
        dockPreviewKeepDockVisible: String,
        dockPreviewKeepDockVisibleCaption: String,
        dockPreviewOrderByCreation: String,
        dockPreviewOrderByCreationCaption: String,
        dockClickMinimize: String,
        dockClickMinimizeCaption: String,
        dockClickCycleWindows: String,
        dockClickCycleWindowsCaption: String,
        dockPreviewActiveNow: String,
        dockPreviewDockUnavailable: String,
        dockPreviewAutohideBeta: String,
        dockPreviewOpenWindow: String,
        dockPreviewCloseWindow: String,
        dockPreviewMinimizeWindow: String,
        dockPreviewRestoreWindow: String,
        dockPreviewPinPanel: String,
        dockPreviewUnpinPanel: String,
        dockPreviewPinned: String,
        dockPreviewClosePanel: String,
        dockPreviewPreviousWindow: String,
        dockPreviewNextWindow: String,
        cutPasteName: String,
        cutPasteEnable: String,
        cutPasteEnableCaption: String,
        cutPasteShowHUD: String,
        cutPasteShowHUDCaption: String,
        cutPasteHowTitle: String,
        cutPasteStep1: String,
        cutPasteStep2: String,
        cutPasteTextNote: String,
        cutPasteActiveNow: String,
        cutPasteAutomationNote: String,
        cutReadyTitle: String,
        cutReadyHint: String,
        cutCancel: String,
        cutDoneTitle: String,
        cutMovedSingular: String,
        cutMovedPluralFormat: String,
        cutSomeFailed: String,
        cutMovingTitle: String,
        cutMovingCountFormat: String,
        autoQuitName: String,
        autoQuitEnable: String,
        autoQuitEnableCaption: String,
        autoQuitActiveNow: String,
        autoQuitHowTitle: String,
        autoQuitStep1: String,
        autoQuitStep2: String,
        autoQuitPredictableNote: String,
        autoQuitOngoingWorkNote: String,
        autoQuitExceptionsTitle: String,
        autoQuitExceptionsCaption: String,
        autoQuitExceptionsEmpty: String,
        autoQuitAddApp: String,
        uninstallerName: String,
        uninstallerEnableCaption: String,
        uninstallerStep1: String,
        uninstallerStep2: String,
        uninstallerStep3: String,
        uninstallerMenuItem: String,
        uninstallerDropTitle: String,
        uninstallerDropSubtitle: String,
        uninstallerChoose: String,
        uninstallerPickerTitle: String,
        uninstallerPickerSearch: String,
        uninstallerPickerEmpty: String,
        uninstallerEmptyNote: String,
        uninstallerFDANote: String,
        uninstallerFDAGrant: String,
        uninstallerFDAHint: String,
        uninstallerFDARelaunch: String,
        uninstallerScanning: String,
        uninstallerRemoving: String,
        uninstallerFoundTitle: String,
        uninstallerSelectedFormat: String,
        uninstallerSelectAll: String,
        uninstallerRemove: String,
        uninstallerCancel: String,
        uninstallerConfirmationExpired: String,
        uninstallerDoneTitle: String,
        uninstallerFreedFormat: String,
        uninstallerSomeFailed: String,
        uninstallerFailedNeedsFDA: String,
        uninstallerFailedMoreFormat: String,
        uninstallerAnother: String,
        uninstallerCatApp: String,
        uninstallerCatSupport: String,
        uninstallerCatCaches: String,
        uninstallerCatPreferences: String,
        uninstallerCatContainers: String,
        uninstallerCatLogs: String,
        uninstallerCatState: String,
        uninstallerCatOther: String,
        uninstallerCommandBarBrowseTitle: String,
        uninstallerCommandBarToggle: String,
        uninstallerCommandBarCaption: String,
        uninstallerWatchTrashToggle: String,
        uninstallerWatchTrashCaption: String,
        uninstallerConfirmTrashCleanup: String,
        uninstallerTrashUnavailable: String,
        uninstallerCommandBarFinderTitle: String,
        uninstallerSelectionUnavailable: String,
        uninstallerRefusedNotApp: String,
        uninstallerRefusedSystemFormat: String,
        uninstallerRefusedSharedFormat: String,
        uninstallerRefusedNestedFormat: String,
        uninstallerRefusedSelfFormat: String,
        uninstallerRefusedLinkFormat: String,
        uninstallerRefusedUnidentifiedFormat: String,
        uninstallerPickerHiddenNote: String,
        urlCleanerName: String,
        urlCleanerEnable: String,
        urlCleanerEnableCaption: String,
        urlCleanerActiveNow: String,
        urlCleanerManualTitle: String,
        urlCleanerInputPlaceholder: String,
        urlCleanerOutputPlaceholder: String,
        urlCleanerPasteButton: String,
        urlCleanerCopyButton: String,
        urlCleanerClearButton: String,
        urlCleanerNoURL: String,
        urlCleanerNoChange: String,
        urlCleanerCleaned: String,
        urlCleanerCopied: String,
        urlCleanerLocalNote: String,
        homebrewName: String,
        homebrewEnableCaption: String,
        homebrewMissingTitle: String,
        homebrewMissingBody: String,
        homebrewInstallHomebrew: String,
        homebrewInstallHomebrewCaption: String,
        homebrewInstallHomebrewOpened: String,
        homebrewShellSetupTitle: String,
        homebrewShellSetupBody: String,
        homebrewShellSetupButton: String,
        homebrewShellSetupOpened: String,
        homebrewRefresh: String,
        homebrewCheckPackages: String,
        homebrewTrustTitle: String,
        homebrewTrustCaption: String,
        homebrewTrustButton: String,
        homebrewSearchPlaceholder: String,
        homebrewKeyboardHint: String,
        homebrewSearchButton: String,
        homebrewSearchResults: String,
        homebrewInstalled: String,
        homebrewAll: String,
        homebrewFormulas: String,
        homebrewCasks: String,
        homebrewNoPackages: String,
        homebrewDependencies: String,
        homebrewGroupDependencies: String,
        homebrewOrphans: String,
        homebrewOrphansNote: String,
        homebrewDependencyUpdatesFormat: String,
        homebrewNoSelection: String,
        homebrewDetailsTitle: String,
        homebrewInstall: String,
        homebrewUninstall: String,
        homebrewUpgrade: String,
        homebrewUpgradeAll: String,
        homebrewUpdateHomebrew: String,
        homebrewAllPackages: String,
        homebrewOpenTerminal: String,
        homebrewCancelOperation: String,
        homebrewClearLog: String,
        homebrewLastLogView: String,
        homebrewLastLogHide: String,
        homebrewLogTitle: String,
        homebrewVersion: String,
        homebrewDescription: String,
        homebrewHomepage: String,
        homebrewPopularity: String,
        homebrewPopularityFormat: String,
        homebrewInstalledBadge: String,
        homebrewNotInstalledBadge: String,
        homebrewUpdates: String,
        homebrewUpdateAvailableBadge: String,
        homebrewLatestVersion: String,
        homebrewConfirmInstallTitle: String,
        homebrewConfirmInstallBodyFormat: String,
        homebrewConfirmUninstallTitle: String,
        homebrewConfirmUninstallBodyFormat: String,
        homebrewConfirmUpgradeTitle: String,
        homebrewConfirmUpgradeBodyFormat: String,
        homebrewConfirmUpgradeAllTitle: String,
        homebrewConfirmUpgradeAllBody: String,
        homebrewConfirmUpdateHomebrewTitle: String,
        homebrewConfirmUpdateHomebrewBody: String,
        homebrewTerminalFallback: String,
        homebrewLoading: String,
        homebrewSearchEmpty: String,
        homebrewOperationInstallFormat: String,
        homebrewOperationUninstallFormat: String,
        homebrewOperationUpgradeFormat: String,
        homebrewOperationUpgradeAll: String,
        homebrewOperationUpdateHomebrew: String,
        homebrewOperationInstalledFormat: String,
        homebrewOperationUninstalledFormat: String,
        homebrewOperationUpgradedFormat: String,
        homebrewOperationUpgradedAll: String,
        homebrewOperationUpdatedHomebrew: String,
        homebrewOperationFailedFormat: String,
        homebrewOperationCancelled: String,
        homebrewOperationPreparing: String,
        homebrewOperationDownloading: String,
        homebrewOperationInstalling: String,
        homebrewOperationUninstalling: String,
        homebrewOperationUpgrading: String,
        homebrewOperationFinalizing: String,
        homebrewOperationRefreshing: String,
        homebrewOperationTerminal: String,
        homebrewOperationElapsedFormat: String,
        homebrewOperationShowDetails: String,
        homebrewOperationHideDetails: String,
        homebrewOperationTechnicalLog: String,
        homebrewOperationProgressUnknown: String,
        mediaName: String,
        mediaEnableCaption: String,
        mediaLocalNote: String,
        mediaToolVideo: String,
        mediaToolGIF: String,
        mediaToolImage: String,
        mediaToolText: String,
        mediaSelectFile: String,
        mediaDropHint: String,
        mediaOutput: String,
        mediaOutputAutomatic: String,
        mediaChooseOutput: String,
        mediaStartVideo: String,
        mediaStartGIF: String,
        mediaStartImage: String,
        mediaStartConvertPDF: String,
        mediaStartText: String,
        mediaCancel: String,
        mediaStartTime: String,
        mediaEndTime: String,
        mediaQuality: String,
        mediaCompressionLow: String,
        mediaCompressionMedium: String,
        mediaCompressionHigh: String,
        mediaCompressionLowDescription: String,
        mediaCompressionMediumDescription: String,
        mediaCompressionHighDescription: String,
        mediaMaxSize: String,
        mediaSizingResolution: String,
        mediaSizingFileSize: String,
        mediaTargetSize: String,
        mediaTargetSizeHint: String,
        mediaErrorTargetTooSmall: String,
        mediaMegabytesSuffix: String,
        mediaWidth: String,
        mediaFPS: String,
        mediaKeepAudio: String,
        mediaCodec: String,
        mediaFormat: String,
        mediaStripMetadata: String,
        mediaLoopGIF: String,
        mediaOCRMode: String,
        mediaOCRAccurate: String,
        mediaOCRFast: String,
        mediaLanguageCorrection: String,
        mediaTextOutputNote: String,
        mediaRunning: String,
        mediaCompleted: String,
        mediaCancelled: String,
        mediaOpenInFinder: String,
        mediaCopyText: String,
        mediaRunAgain: String,
        mediaEmptyText: String,
        mediaResultSavedFormat: String,
        mediaResultSizeFormat: String,
        mediaResultGrewCaption: String,
        mediaErrorNoFile: String,
        mediaErrorNoVideo: String,
        mediaErrorSameOutput: String,
        mediaErrorUnsupported: String,
        shelfName: String,
        shelfEnable: String,
        shelfEnableCaption: String,
        shelfHowTitle: String,
        shelfStep1: String,
        shelfStep2: String,
        shelfStep3: String,
        shelfShakeToggle: String,
        shelfShakeCaption: String,
        shelfShiftToggle: String,
        shelfShiftCaption: String,
        shelfDropZoneToggle: String,
        shelfDropZoneCaption: String,
        shelfDropZoneCaptionTopCenter: String,
        shelfDropZoneLabel: String,
        shelfDockPlacement: String,
        shelfDockMenuBar: String,
        shelfDockTopCenter: String,
        shelfDockIslandNote: String,
        shelfCollapse: String,
        shelfBehaviorTitle: String,
        shelfCloseAfterDrop: String,
        shelfCloseAfterDropCaption: String,
        shelfRemoveAfterDrop: String,
        shelfRemoveAfterDropCaption: String,
        shelfExclusionsTitle: String,
        shelfExclusionsEmpty: String,
        shelfExclusionsCaption: String,
        shelfPin: String,
        shelfUnpin: String,
        extraBrightnessName: String,
        extraBrightnessCaption: String,
        extraBrightnessLevelLabel: String,
        extraBrightnessUnsupported: String,
        shelfHotkeyLabel: String,
        shelfOpenNow: String,
        shelfNoPermission: String,
        shelfMenuItem: String,
        shelfTitle: String,
        shelfEmpty: String,
        shelfClearAll: String,
        shelfRemoveSelected: String,
        shelfSelectedFormat: String,
        shelfHint: String,
        shelfItemImage: String,
        shelfTooltipItemsFormat: String,
        shelfTooltipItemsFew: String,
        shelfTooltipImageSingular: String,
        shelfTooltipImageFew: String,
        shelfTooltipImagePlural: String,
        shelfTooltipFileSingular: String,
        shelfTooltipFileFew: String,
        shelfTooltipFilePlural: String,
        shelfTooltipNoteSingular: String,
        shelfTooltipNoteFew: String,
        shelfTooltipNotePlural: String,
        shelfTooltipLinkSingular: String,
        shelfTooltipLinkFew: String,
        shelfTooltipLinkPlural: String,
        shelfActionOpen: String,
        shelfActionOpenWith: String,
        shelfActionShare: String,
        shelfActionPin: String,
        shelfActionUnpin: String,
        breakdownMeasuring: String,
        mixerSection: String,
        mixerEmpty: String,
        mixerUnavailable: String,
        mixerPermissionBody: String,
        mixerResetTooltip: String,
        mixerOutputDefault: String,
        mixerOutputCurrent: String,
        mixerOutputUnavailable: String,
        mixerOutputFallback: String,
        mixerBypassedCaption: String,
        mixerOtherAudioName: String,
        mixerOutputTooltip: String,
        mixerAirPlayChooseSpeaker: String,
        mixerSystemOutputTitle: String,
        mixerSystemOutputNoDevices: String,
        mixerSystemOutputTooltip: String,
        mixerSystemOutputErrorFormat: String,
        mixerLowerOnHeadphonesDisconnect: String,
        mixerLowerOnHeadphonesDisconnectCaption: String,
        mixerHeadphonesDisconnectVolume: String,
        preciseVolumeRollerEnable: String,
        preciseVolumeRollerCaption: String,
        preciseVolumeRollerTapFailed: String,
        soundOutputSwitcherTitle: String,
        soundOutputSwitcherEnable: String,
        soundOutputSwitcherCaption: String,
        soundOutputSwitcherDevices: String,
        soundOutputSwitcherNoAvailableSelection: String,
        mixerInputTitle: String,
        mixerInputNoDevices: String,
        mixerInputUnavailable: String,
        mixerInputFallback: String,
        mixerInputTooltip: String,
        mixerInputErrorFormat: String,
        mixerVisibleApps: String,
        mixerAllShown: String,
        mixerHiddenCountLabel: String,
        mixerHideFromList: String,
        audioPrioritySection: String,
        audioPriorityOutputEnable: String,
        audioPriorityInputEnable: String,
        audioPriorityOutputList: String,
        audioPriorityInputList: String,
        audioPriorityMoveUp: String,
        audioPriorityMoveDown: String,
        audioPriorityUnavailable: String,
        audioPriorityRemove: String,
        audioPriorityCurrent: String,
        audioPriorityCaption: String,
        updatesSection: String,
        autoCheckToggle: String,
        includeBetaUpdatesToggle: String,
        includeBetaUpdatesCaption: String,
        betaBadgeLabel: String,
        checkNowButton: String,
        updateChecking: String,
        updateUpToDate: String,
        updateAvailablePrefix: String,
        updateInstallButton: String,
        updateDownloading: String,
        updateInstalling: String,
        updateFailedPrefix: String,
        updateLastChecked: String,
        updateNotifyTitle: String,
        updateInstallFailedBody: String,
        updateNeedsApplicationsTitle: String,
        updateNeedsApplicationsBody: String,
        menuCheckUpdates: String,
        permissionRequired: String,
        permissionAccessibility: String,
        permissionScreenRecording: String,
        permissionGranted: String,
        permissionMissing: String,
        permissionOpenSettings: String,
        permissionRequest: String,
        permissionRestartNote: String,
        secureInputTitle: String,
        secureInputHeldFormat: String,
        secureInputUnattributed: String,
        secureInputUnidentified: String,
        secureInputRevealFormat: String,
        secureInputSwitcherHeldFormat: String,
        secureInputSwitcherUnattributed: String,
        secureInputSwitcherUnidentified: String,
        aboutDescription: String,
        versionPrefix: String,
        reviewIntro: String,
        reviewHighlights: String,
        viewOnGitHub: String,
        obContinue: String,
        obBack: String,
        obSkipStep: String,
        obStart: String,
        obStepWelcomeTitle: String,
        obStepWelcomeBody: String,
        obWelcomeBullet1Title: String,
        obWelcomeBullet1Body: String,
        obWelcomeBullet2Title: String,
        obWelcomeBullet2Body: String,
        obWelcomeBullet3Title: String,
        obWelcomeBullet3Body: String,
        obLanguageLabel: String,
        obStepAccessibilityTitle: String,
        obStepAccessibilityBody: String,
        obAccessibilityWhy: String,
        obStepRecordingTitle: String,
        obStepRecordingBody: String,
        obRecordingWhy: String,
        obStepMonitorTitle: String,
        obStepMonitorBody: String,
        obMonitorNoPermission: String,
        obStepOptionalTitle: String,
        obStepOptionalBody: String,
        obStepStatusTitle: String,
        obStepStatusBody: String,
        obStatusRecheck: String,
        obStepDoneTitle: String,
        obStepDoneBody: String,
        obDoneHint: String,
        obWhatsNewTitle: String,
        obWhatsNewFallback: String,
        obLanguageUpdateTitle: String,
        obLanguageUpdateBody: String,
        obPurposeTitle: String,
        obPurposeBody: String,
        obPurposeSkip: String,
        tabMonitor: String,
        monitorMenuBarSection: String,
        monitorMenuBarPreview: String,
        monitorMenuBarCaption: String,
        monitorCombineTemperatures: String,
        monitorCombineTemperaturesCaption: String,
        monitorSeparateMenuBarMetrics: String,
        monitorSeparateMenuBarMetricsCaption: String,
        monitorNetworkUploadFirst: String,
        monitorShowCPU: String,
        monitorShowMemory: String,
        monitorShowNetwork: String,
        monitorShowPowerLabel: String,
        monitorIntervalLabel: String,
        monitorInterval1: String,
        monitorInterval2: String,
        monitorInterval5: String,
        monitorPanelSection: String,
        panelNavigationMode: String,
        panelNavigationCaption: String,
        panelFooterSections: String,
        panelFooterList: String,
        betaBadge: String,
        betaFeatureWarning: String,
        networkSection: String,
        networkIPAddresses: String,
        networkLocalIP: String,
        networkDownload: String,
        networkUpload: String,
        networkThisSession: String,
        networkMeasuring: String,
        networkApps: String,
        networkAppsIdle: String,
        diskSection: String,
        diskUsed: String,
        diskFree: String,
        diskMenuBarStyleLabel: String,
        diskMenuBarUsedPercentage: String,
        diskMenuBarAvailableSpace: String,
        diskMenuBarUsedSpace: String,
        diskAvailable: String,
        diskPurgeable: String,
        diskInternal: String,
        diskExternal: String,
        diskSelect: String,
        diskRead: String,
        diskWrite: String,
        diskSMARTStatus: String,
        diskSMARTUnavailable: String,
        diskTotalRead: String,
        diskTotalWritten: String,
        diskTemperature: String,
        diskHealth: String,
        diskPowerCycles: String,
        diskPowerOnHours: String,
        diskUnsafeShutdowns: String,
        diskMediaErrors: String,
        diskEject: String,
        diskEjectAll: String,
        diskEjecting: String,
        diskReadyToRemove: String,
        diskEjectFailed: String,
        diskProtectionCaption: String,
        diskNoExternal: String,
        diskOpenInFinder: String,
        diskStorageSettings: String,
        diskNoDisks: String,
        powerSection: String,
        powerSystem: String,
        powerAdapter: String,
        powerBattery: String,
        powerCharging: String,
        powerOnBattery: String,
        powerPluggedIn: String,
        powerUnavailable: String,
        powerAdapterMaxFormat: String,
        monitorShowGPU: String,
        monitorShowCPUTemperature: String,
        monitorShowGPUTemperature: String,
        monitorShowBatteryTemperature: String,
        monitorShowPeripheralBattery: String,
        peripheralBatteryNoDevices: String,
        monitorGraphsSection: String,
        updateBannerTitle: String,
        updateBannerAction: String,
        obStepMenuBarTitle: String,
        obStepMenuBarBody: String,
        obStepMenuBarNote: String,
        monitorMenuBarPresetLabel: String,
        menuBarPresetReadable: String,
        menuBarPresetDense: String,
        menuBarSpacingLabel: String,
        menuBarSpacingStandard: String,
        menuBarSpacingCompact: String,
        menuBarHideIconToggle: String,
        menuBarHideIconCaption: String,
        monitorLabelStyleLabel: String,
        menuBarLabelStyleCompact: String,
        menuBarLabelStyleClassic: String,
        monitorMemoryStyleLabel: String,
        monitorMemoryPressureDot: String,
        memoryStyleDot: String,
        memoryStylePercent: String,
        memoryStyleBoth: String,
        systemUptime: String,
        batteryCharge: String,
        powerHealth: String,
        powerCycles: String,
        speedTestRun: String,
        speedTestAgain: String,
        speedTestLatency: String,
        speedTestTesting: String,
        speedTestFailed: String,
        monitorShowInPanel: String,
        disclosureExpanded: String,
        disclosureCollapsed: String,
        panelHideItem: String,
        panelShowItem: String,
        panelHiddenItem: String,
        monitorItemUptime: String,
        monitorItemNetSpeed: String,
        monitorItemNetTotals: String,
        monitorItemNetTest: String,
        monitorItemDiskUsage: String,
        monitorItemDiskActivity: String,
        monitorItemDiskSMART: String,
        monitorItemDiskProtection: String,
        monitorItemDiskTools: String,
        monitorPanelConfigHint: String,
        monitorOrderHint: String,
        obStepPanelTitle: String,
        obStepPanelBody: String,
        obStepPanelNavigationTitle: String,
        obStepPanelNavigationBody: String,
        cleaningMenuItem: String,
        utilitiesSection: String,
        quickControlsSection: String,
        panelCategoryWindows: String,
        panelCategoryInput: String,
        panelCategoryFiles: String,
        windowMaximizeName: String,
        windowMaximizeCaption: String,
        windowMaximizeActiveNow: String,
        windowMaximizeNeedsAccessibility: String,
        keyDebounceName: String,
        keyDebounceEnable: String,
        keyDebounceCaption: String,
        keyDebounceActiveNow: String,
        keyDebounceGlobalWindow: String,
        keyDebouncePerKeySection: String,
        keyDebouncePerKeyCaption: String,
        keyDebounceKeyLabel: String,
        keyDebounceWindowLabel: String,
        keyDebounceAddKey: String,
        keyDebounceNoOverrides: String,
        keyDebounceRemoveKey: String,
        cleaningPanelCaption: String,
        cleaningOverlayTitle: String,
        cleaningOverlaySubtitle: String,
        cleaningOverlayUnlock: String,
        cleaningOverlayMouseHint: String,
        cleaningKeepScreenVisibleToggle: String,
        cleaningKeepScreenVisibleCaption: String,
        cleaningStartNow: String,
        cleaningNeedsAxTitle: String,
        cleaningNeedsAxBody: String,
        tabSupport: String,
        shortcutsPageCaption: String,
        shortcutsPageTitle: String,
        settingsSearchPlaceholder: String,
        donateHeading: String,
        donateMessage: String,
        donateButton: String,
        donateThanks: String,
        supportIntroTitle: String,
        supportIntroMessage: String,
        supportIntroStarButton: String,
        supportIntroStarMessage: String,
        supportIntroStarHint: String,
        supportIntroCoffeeButton: String,
        supportIntroLaterButton: String,
        supportIntroDoneButton: String,
        discordIntroTitle: String,
        discordIntroMessage: String,
        discordIntroJoinButton: String,
        communityIntroTitle: String,
        communityIntroMessage: String,
        communityIntroFollowButton: String,
        homebrewOfficialIntroTitle: String,
        homebrewOfficialIntroMessage: String,
        homebrewOfficialIntroInstallLabel: String,
        homebrewOfficialIntroMigrationTitle: String,
        homebrewOfficialIntroMigrationMessage: String,
        homebrewOfficialIntroCopyButton: String,
        updateShowcaseTitle: String,
        updateShowcaseMessage: String,
        updateShowcaseUnavailable: String,
        updateShowcaseRestart: String,
        showMenuBarIcon: String,
        menuBarIconStillHiddenTitle: String,
        menuBarIconStillHiddenBody: String,
        menuBarIconManagerHintFormat: String,
        menuBarIconDisallowedBody: String,
        shortcutRecording: String,
        shortcutReset: String,
        shortcutNone: String,
        shortcutClear: String,
        shortcutInvalid: String,
        shortcutPressKeys: String,
        shortcutEscapeHint: String,
        shortcutDeleteHint: String,
        shortcutNotCaptured: String,
        shortcutConflictFormat: String,
        shortcutTakeOverOffer: String,
        shortcutTakeOverAction: String,
        shortcutTakeOverCaption: String,
        shortcutTakeOverDismiss: String,
        shortcutUnavailable: String,
        shelfShortcutToggle: String,
        switcherUsageHintFormat: String,
        musicBlockSection: String,
        musicBlockTitle: String,
        musicBlockCaption: String,
        musicBlockUnavailable: String,
        musicBlockReplacementLabel: String,
        musicBlockReplacementNone: String,
        musicBlockReplacementBlocked: String,
        musicBlockChooseApp: String,
        musicBlockPlayReplacement: String,
        cleanerName: String,
        cleanerIntroTitle: String,
        cleanerIntroCaption: String,
        cleanerScan: String,
        cleanerScanning: String,
        cleanerCleaning: String,
        cleanerCatLeftovers: String,
        cleanerCatLoginItems: String,
        cleanerCatCaches: String,
        cleanerCatLogs: String,
        cleanerCatDeveloper: String,
        cleanerCatTrash: String,
        cleanerLeftoversNote: String,
        cleanerLoginItemsNote: String,
        cleanerTrashNote: String,
        cleanerCatDeviceBackups: String,
        cleanerDeviceBackupsCaption: String,
        cleanerCatScreenshots: String,
        cleanerScreenshotsCaptionFormat: String,
        cleanerScreenshotsSettingCaption: String,
        cleanerScreenshotsAfterFormat: String,
        cleanerNothingFound: String,
        cleanerClean: String,
        cleanerDoneNote: String,
        cleanerAgain: String,
        cleanerRevealInFinder: String,
        cleanerPanelCaption: String,
        cleanerSafeSection: String,
        cleanerOptionalSection: String,
        cleanerCatOtherCaches: String,
        cleanerCachesCaption: String,
        cleanerLogsCaption: String,
        cleanerDeveloperCaption: String,
        cleanerLoginItemsCaption: String,
        cleanerLeftoversCaption: String,
        cleanerOtherCachesCaption: String,
        cleanerCleanSizeFormat: String,
        cleanerScheduleTitle: String,
        cleanerScheduleOff: String,
        cleanerScheduleDaily: String,
        cleanerScheduleWeekly: String,
        cleanerScheduleCaption: String,
        cleanerScheduleLastFormat: String,
        cleanerAutoNotificationFormat: String,
        cleanerScheduleNextFormat: String,
        cleanerScheduleRanFormat: String,
        cleanerScheduleNotifyToggle: String,
        cleanerNotifDenied: String,
        cleanerNotifOpenSettings: String,
        launchAtLoginNeedsApplications: String,
        launchAtLoginNeedsApproval: String,
        ocrRemoveLineBreaksToggle: String,
        ocrRemoveLineBreaksCaption: String,
        ocrQRToggle: String,
        ocrQRCaption: String,
        ocrQRCopied: String,
        qrResultTitle: String,
        qrResultCopy: String,
        qrResultOpen: String,
        highlightsTitle: String,
        highlightsTitleClipboardRedesign: String,
        highlightsTitleWindowLayout: String,
        highlightsTitleQuitProtection: String,
        highlightsTitleRecorderBlur: String,
        highlightsCaptionDockPreview: String,
        highlightsCaptionScreenshot: String,
        highlightsCaptionSnippetLibrary: String,
        highlightsCaptionCapturePalette: String,
        highlightsCaptionClipboardRedesign: String,
        highlightsCaptionWindowLayout: String,
        highlightsCaptionQuitProtection: String,
        highlightsCaptionRecorderBlur: String,
        highlightsConfigure: String,
        highlightsTry: String,
        highlightsSeeAll: String,
        switcherCurrentSpaceOnly: String,
        switcherCurrentSpaceOnlyCaption: String,
        shelfFileMissing: String,
        previewSizeSmall: String,
        mixerSoundEffectsOutputTitle: String,
        mixerSoundEffectsOutputTooltip: String,
        monitorOpenActivityMonitor: String,
        dockClickHide: String,
        dockClickHideCaption: String,
        monitorMemoryMetricLabel: String,
        memoryMetricUsed: String,
        memoryMetricApp: String,
        keepAwakeRightClickToggle: String,
        keepAwakeRightClickToggleCaption: String,
        urlCleanerRulesTitle: String,
        urlCleanerRulesCaption: String,
        urlCleanerRulesCoverageCaption: String,
        urlCleanerRulesAllSites: String,
        urlCleanerRulesCountSingular: String,
        urlCleanerRulesCountPluralFormat: String,
        urlCleanerRulesAddSite: String,
        urlCleanerRulesParameterPlaceholder: String,
        urlCleanerRulesMatchCaption: String,
        urlCleanerRulesAddButton: String,
        urlCleanerRulesRemoveButton: String,
        urlCleanerRulesRemoveSiteButton: String,
        urlCleanerRulesRestoreSiteButton: String,
        urlCleanerRemovedFormat: String,
        switcherSearchPin: String,
        switcherSearchPinCaption: String,
        invertVerticalScroll: String,
        invertHorizontalScroll: String,
        scrollHorizontalName: String,
        zoomSection: String,
        zoomControlNote: String,
        pinchZoom: String,
        scrollHorizontalModifierLabel: String,
        scrollHorizontalCommandKey: String,
        scrollHorizontalCaption: String,
        switcherShowShortcutHints: String,
        switcherShowShortcutHintsCaption: String,
        uninstallerHomebrewPackageFormat: String,
        uninstallerHomebrewCheckFailed: String,
        shelfEdgeToggle: String,
        shelfEdgeCaption: String,
        focusFollowsMouseName: String,
        focusFollowsMouseCaption: String,
        focusFollowsMouseDelay: String,
        focusFollowsMouseRaise: String,
        focusFollowsMouseWaitForStop: String,
        switcherMinimizedPlacementLabel: String,
        switcherTreatHiddenAppsLikeMinimized: String,
        switcherMinimizedPlacementNormal: String,
        switcherMinimizedPlacementEnd: String,
        switcherMinimizedPlacementHidden: String,
        switcherShowFullscreenWindows: String,
        switcherScreenPlacementLabel: String,
        switcherScreenPlacementPointer: String,
        switcherScreenPlacementMenuBar: String,
        switcherScreenPlacementActiveWindow: String,
        switcherScreenPlacementCaption: String,
        switcherCurrentDisplayOnly: String,
        switcherCurrentDisplayOnlyCaption: String,
        smoothScrollResponseLabel: String,
        smoothScrollCoastLabel: String,
        mouseAccelerationName: String,
        mouseAccelerationCaption: String,
        linearScrollName: String,
        linearScrollCaption: String,
        linearScrollLinesLabel: String,
        scrollSpeedName: String,
        scrollSpeedCaption: String,
        scrollSpeedMultiplierLabel: String,
        shelfClearOnClose: String,
        shelfClearOnCloseCaption: String,
        shelfShortcutFinderSelection: String,
        shelfShortcutFinderSelectionCaption: String,
        spacesOrderName: String,
        spacesOrderCaption: String,
        quitAppsName: String,
        quitAppsCaption: String
    ) {
        self.statusIdleTooltip = statusIdleTooltip
        self.statusActiveUntil = statusActiveUntil
        self.statusActiveIndefinite = statusActiveIndefinite
        self.menuEnableAwake = menuEnableAwake
        self.menuDisableAwake = menuDisableAwake
        self.menuActivateFor = menuActivateFor
        self.menuSettings = menuSettings
        self.menuAbout = menuAbout
        self.menuQuit = menuQuit
        self.menuHide = menuHide
        self.menuHideOthers = menuHideOthers
        self.menuShowAll = menuShowAll
        self.menuEdit = menuEdit
        self.menuUndo = menuUndo
        self.menuRedo = menuRedo
        self.actionClear = actionClear
        self.actionRemove = actionRemove
        self.actionBack = actionBack
        self.actionSearch = actionSearch
        self.actionMute = actionMute
        self.actionUnmute = actionUnmute
        self.actionPlay = actionPlay
        self.actionPause = actionPause
        self.menuCut = menuCut
        self.menuCopy = menuCopy
        self.menuPaste = menuPaste
        self.menuSelectAll = menuSelectAll
        self.menuWindow = menuWindow
        self.menuMinimize = menuMinimize
        self.menuZoom = menuZoom
        self.menuClose = menuClose
        self.minutes15 = minutes15
        self.minutes30 = minutes30
        self.hour1 = hour1
        self.hours2 = hours2
        self.hours4 = hours4
        self.hours8 = hours8
        self.indefinitely = indefinitely
        self.indefinite = indefinite
        self.panelSettings = panelSettings
        self.panelQuit = panelQuit
        self.panelHotkeyHint = panelHotkeyHint
        self.keepAwakeTitle = keepAwakeTitle
        self.keepAwakeEndsIn = keepAwakeEndsIn
        self.keepAwakeUntilDisabled = keepAwakeUntilDisabled
        self.keepAwakeNormalRules = keepAwakeNormalRules
        self.keepAwakeUntilLabel = keepAwakeUntilLabel
        self.keepAwakeUntilStart = keepAwakeUntilStart
        self.keepAwakeOptions = keepAwakeOptions
        self.keepAwakeMouseJiggle = keepAwakeMouseJiggle
        self.keepAwakeMouseJiggleCaption = keepAwakeMouseJiggleCaption
        self.keepAwakeMouseJiggleInterval = keepAwakeMouseJiggleInterval
        self.keepAwakeActiveIconLabel = keepAwakeActiveIconLabel
        self.keepAwakeActiveIconVorssaint = keepAwakeActiveIconVorssaint
        self.keepAwakeActiveIconCoffee = keepAwakeActiveIconCoffee
        self.keepAwakeActiveIconEye = keepAwakeActiveIconEye
        self.keepAwakeActiveIconMoon = keepAwakeActiveIconMoon
        self.keepAwakeActiveIconLight = keepAwakeActiveIconLight
        self.keepAwakeIconTintLabel = keepAwakeIconTintLabel
        self.keepAwakeIconTintOrange = keepAwakeIconTintOrange
        self.keepAwakeIconTintGreen = keepAwakeIconTintGreen
        self.keepAwakeIconTintBlue = keepAwakeIconTintBlue
        self.keepAwakeIconTintPurple = keepAwakeIconTintPurple
        self.keepAwakeIconTintPink = keepAwakeIconTintPink
        self.keepAwakeIconTintNone = keepAwakeIconTintNone
        self.durationLabel = durationLabel
        self.clamshellTitle = clamshellTitle
        self.clamshellOnCaption = clamshellOnCaption
        self.clamshellNeedsSession = clamshellNeedsSession
        self.clamshellReady = clamshellReady
        self.clamshellNeedsPassword = clamshellNeedsPassword
        self.systemSection = systemSection
        self.temperatures = temperatures
        self.cpuLabel = cpuLabel
        self.gpuLabel = gpuLabel
        self.batteryLabel = batteryLabel
        self.usageSection = usageSection
        self.memorySection = memorySection
        self.memoryPressure = memoryPressure
        self.memorySwapUsed = memorySwapUsed
        self.memoryCompressed = memoryCompressed
        self.memoryCachedFiles = memoryCachedFiles
        self.pressureNormal = pressureNormal
        self.pressureWarning = pressureWarning
        self.pressureCritical = pressureCritical
        self.monitorUnavailable = monitorUnavailable
        self.energyAppsTitle = energyAppsTitle
        self.energyAppsIdle = energyAppsIdle
        self.notifySessionEndedTitle = notifySessionEndedTitle
        self.notifySessionEndedBody = notifySessionEndedBody
        self.notifyBatteryTitle = notifyBatteryTitle
        self.notifyBatteryBody = notifyBatteryBody
        self.adminPromptClamshellOn = adminPromptClamshellOn
        self.adminPromptClamshellOff = adminPromptClamshellOff
        self.adminPromptRecover = adminPromptRecover
        self.adminPromptUpdate = adminPromptUpdate
        self.adminPromptSudoersInstall = adminPromptSudoersInstall
        self.adminPromptSudoersRemove = adminPromptSudoersRemove
        self.settingsTitle = settingsTitle
        self.tabGeneral = tabGeneral
        self.tabEnergy = tabEnergy
        self.tabMouse = tabMouse
        self.tabSwitcher = tabSwitcher
        self.tabAdvanced = tabAdvanced
        self.tabAbout = tabAbout
        self.tabReleaseNotes = tabReleaseNotes
        self.releaseNotesOnUpdateToggle = releaseNotesOnUpdateToggle
        self.minimalWindowPreviews = minimalWindowPreviews
        self.minimalWindowPreviewsCaption = minimalWindowPreviewsCaption
        self.previewSizeLabel = previewSizeLabel
        self.previewSizeNormal = previewSizeNormal
        self.previewSizeLarge = previewSizeLarge
        self.previewSizeXLarge = previewSizeXLarge
        self.settingsGroupFeatures = settingsGroupFeatures
        self.advancedResetSection = advancedResetSection
        self.advancedResetDescription = advancedResetDescription
        self.advancedClearButton = advancedClearButton
        self.advancedCleared = advancedCleared
        self.advancedClearFailed = advancedClearFailed
        self.advancedClearConfirmTitle = advancedClearConfirmTitle
        self.advancedClearConfirmBody = advancedClearConfirmBody
        self.advancedUninstallSection = advancedUninstallSection
        self.advancedUninstallDescription = advancedUninstallDescription
        self.advancedUninstallButton = advancedUninstallButton
        self.advancedUninstallConfirmTitle = advancedUninstallConfirmTitle
        self.advancedUninstallConfirmBody = advancedUninstallConfirmBody
        self.advancedUninstallFailedTitle = advancedUninstallFailedTitle
        self.advancedUninstallFailedBody = advancedUninstallFailedBody
        self.launchAtLogin = launchAtLogin
        self.languageLabel = languageLabel
        self.menuBarSection = menuBarSection
        self.showCountdown = showCountdown
        self.globalHotkeySection = globalHotkeySection
        self.hotkeyToggle = hotkeyToggle
        self.hotkeyCaption = hotkeyCaption
        self.sessionSection = sessionSection
        self.defaultDurationLabel = defaultDurationLabel
        self.keepAwakeAutoStart = keepAwakeAutoStart
        self.keepAwakeAutoStartCaption = keepAwakeAutoStartCaption
        self.batteryProtectionSection = batteryProtectionSection
        self.batteryDisableBelow = batteryDisableBelow
        self.batteryNever = batteryNever
        self.batteryProtectionCaption = batteryProtectionCaption
        self.clamshellSection = clamshellSection
        self.configuring = configuring
        self.sudoersFailed = sudoersFailed
        self.clamshellExplanation = clamshellExplanation
        self.dimScreenOnLidCloseTitle = dimScreenOnLidCloseTitle
        self.dimScreenOnLidCloseCaption = dimScreenOnLidCloseCaption
        self.scrollSection = scrollSection
        self.invertMouseScroll = invertMouseScroll
        self.invertMouseScrollCaption = invertMouseScrollCaption
        self.scrollTrackpadNote = scrollTrackpadNote
        self.scrollActiveNow = scrollActiveNow
        self.mouseNavigationActiveNow = mouseNavigationActiveNow
        self.smoothScrollName = smoothScrollName
        self.smoothScrollCaption = smoothScrollCaption
        self.smoothScrollStepLabel = smoothScrollStepLabel
        self.mouseNavigationSection = mouseNavigationSection
        self.mouseNavigationEnable = mouseNavigationEnable
        self.mouseNavigationCaption = mouseNavigationCaption
        self.middleClickSection = middleClickSection
        self.middleClickEnable = middleClickEnable
        self.middleClickEnableCaption = middleClickEnableCaption
        self.middleClickDragConflict = middleClickDragConflict
        self.middleClickNoTrackpad = middleClickNoTrackpad
        self.middleClickTapPicker = middleClickTapPicker
        self.middleClickTapOff = middleClickTapOff
        self.middleClickTapThreeFingers = middleClickTapThreeFingers
        self.middleClickTapFourFingers = middleClickTapFourFingers
        self.middleClickTapCaption = middleClickTapCaption
        self.quickToolsTab = quickToolsTab
        self.quickToolShortcutToggle = quickToolShortcutToggle
        self.ocrName = ocrName
        self.ocrCaption = ocrCaption
        self.ocrCopied = ocrCopied
        self.ocrNoText = ocrNoText
        self.colorPickerName = colorPickerName
        self.colorPickerCaption = colorPickerCaption
        self.colorPickerFormatLabel = colorPickerFormatLabel
        self.colorPickerBareHexToggle = colorPickerBareHexToggle
        self.colorPickerPickNow = colorPickerPickNow
        self.micMuteName = micMuteName
        self.micUnmuteName = micUnmuteName
        self.micMuteCaption = micMuteCaption
        self.micMuteFollowCallAppsToggle = micMuteFollowCallAppsToggle
        self.micMuteFollowCallAppsCaption = micMuteFollowCallAppsCaption
        self.micMutedHUD = micMutedHUD
        self.micUnmutedHUD = micUnmutedHUD
        self.micMutePartialHUD = micMutePartialHUD
        self.micUnmutePartialHUD = micUnmutePartialHUD
        self.micRestoreExhaustedHUD = micRestoreExhaustedHUD
        self.micManualRestore = micManualRestore
        self.micManualRestoreChecked = micManualRestoreChecked
        self.micMuteMenuBarToggle = micMuteMenuBarToggle
        self.micMuteMenuBarCaption = micMuteMenuBarCaption
        self.pastePlainName = pastePlainName
        self.pastePlainCaption = pastePlainCaption
        self.launcherName = launcherName
        self.launcherCaption = launcherCaption
        self.launcherOpenNow = launcherOpenNow
        self.launcherEditHint = launcherEditHint
        self.launcherEmptyState = launcherEmptyState
        self.launcherAddSection = launcherAddSection
        self.launcherKeysHint = launcherKeysHint
        self.switcherSection = switcherSection
        self.switcherEnable = switcherEnable
        self.switcherEnableCaption = switcherEnableCaption
        self.switcherUsageHint = switcherUsageHint
        self.switcherNoWindows = switcherNoWindows
        self.switcherIconRowMode = switcherIconRowMode
        self.switcherIconRowModeCaption = switcherIconRowModeCaption
        self.switcherSimpleModeCaption = switcherSimpleModeCaption
        self.switcherShortcutHintApps = switcherShortcutHintApps
        self.switcherShortcutHintWindows = switcherShortcutHintWindows
        self.switcherWindowShortcutCaption = switcherWindowShortcutCaption
        self.switcherTakeOverSystemShortcuts = switcherTakeOverSystemShortcuts
        self.switcherTakeOverSystemShortcutsCaption = switcherTakeOverSystemShortcutsCaption
        self.switcherAppearanceDelay = switcherAppearanceDelay
        self.switcherAppearanceDelayCaption = switcherAppearanceDelayCaption
        self.switcherMaxColumns = switcherMaxColumns
        self.switcherMaxColumnsCaption = switcherMaxColumnsCaption
        self.switcherMaxColumnsAuto = switcherMaxColumnsAuto
        self.switcherInstantSelection = switcherInstantSelection
        self.switcherInstantSelectionCaption = switcherInstantSelectionCaption
        self.switcherIgnoreHoverSelection = switcherIgnoreHoverSelection
        self.switcherIgnoreHoverSelectionCaption = switcherIgnoreHoverSelectionCaption
        self.switcherMergeTabs = switcherMergeTabs
        self.switcherMergeTabsCaption = switcherMergeTabsCaption
        self.switcherWindowlessApps = switcherWindowlessApps
        self.switcherWindowlessAppsCaption = switcherWindowlessAppsCaption
        self.switcherWindowlessAppsOff = switcherWindowlessAppsOff
        self.switcherWindowlessAppsFinder = switcherWindowlessAppsFinder
        self.switcherWindowlessAppsAll = switcherWindowlessAppsAll
        self.switcherWindowlessAppsLockedFormat = switcherWindowlessAppsLockedFormat
        self.switcherNoOpenWindow = switcherNoOpenWindow
        self.switcherOtherDesktop = switcherOtherDesktop
        self.dockPreviewName = dockPreviewName
        self.dockPreviewEnable = dockPreviewEnable
        self.dockPreviewEnableCaption = dockPreviewEnableCaption
        self.dockPreviewCurrentSpaceOnlyCaption = dockPreviewCurrentSpaceOnlyCaption
        self.dockPreviewBackgroundOpacity = dockPreviewBackgroundOpacity
        self.dockPreviewBackgroundOpacityCaption = dockPreviewBackgroundOpacityCaption
        self.dockPreviewBackgroundOpacityGlassCaption = dockPreviewBackgroundOpacityGlassCaption
        self.dockPreviewOpenDelay = dockPreviewOpenDelay
        self.dockPreviewOpenDelayCaption = dockPreviewOpenDelayCaption
        self.dockPreviewQuitAppOnClose = dockPreviewQuitAppOnClose
        self.dockPreviewQuitAppOnCloseCaption = dockPreviewQuitAppOnCloseCaption
        self.dockPreviewKeepDockVisible = dockPreviewKeepDockVisible
        self.dockPreviewKeepDockVisibleCaption = dockPreviewKeepDockVisibleCaption
        self.dockPreviewOrderByCreation = dockPreviewOrderByCreation
        self.dockPreviewOrderByCreationCaption = dockPreviewOrderByCreationCaption
        self.dockClickMinimize = dockClickMinimize
        self.dockClickMinimizeCaption = dockClickMinimizeCaption
        self.dockClickCycleWindows = dockClickCycleWindows
        self.dockClickCycleWindowsCaption = dockClickCycleWindowsCaption
        self.dockPreviewActiveNow = dockPreviewActiveNow
        self.dockPreviewDockUnavailable = dockPreviewDockUnavailable
        self.dockPreviewAutohideBeta = dockPreviewAutohideBeta
        self.dockPreviewOpenWindow = dockPreviewOpenWindow
        self.dockPreviewCloseWindow = dockPreviewCloseWindow
        self.dockPreviewMinimizeWindow = dockPreviewMinimizeWindow
        self.dockPreviewRestoreWindow = dockPreviewRestoreWindow
        self.dockPreviewPinPanel = dockPreviewPinPanel
        self.dockPreviewUnpinPanel = dockPreviewUnpinPanel
        self.dockPreviewPinned = dockPreviewPinned
        self.dockPreviewClosePanel = dockPreviewClosePanel
        self.dockPreviewPreviousWindow = dockPreviewPreviousWindow
        self.dockPreviewNextWindow = dockPreviewNextWindow
        self.cutPasteName = cutPasteName
        self.cutPasteEnable = cutPasteEnable
        self.cutPasteEnableCaption = cutPasteEnableCaption
        self.cutPasteShowHUD = cutPasteShowHUD
        self.cutPasteShowHUDCaption = cutPasteShowHUDCaption
        self.cutPasteHowTitle = cutPasteHowTitle
        self.cutPasteStep1 = cutPasteStep1
        self.cutPasteStep2 = cutPasteStep2
        self.cutPasteTextNote = cutPasteTextNote
        self.cutPasteActiveNow = cutPasteActiveNow
        self.cutPasteAutomationNote = cutPasteAutomationNote
        self.cutReadyTitle = cutReadyTitle
        self.cutReadyHint = cutReadyHint
        self.cutCancel = cutCancel
        self.cutDoneTitle = cutDoneTitle
        self.cutMovedSingular = cutMovedSingular
        self.cutMovedPluralFormat = cutMovedPluralFormat
        self.cutSomeFailed = cutSomeFailed
        self.cutMovingTitle = cutMovingTitle
        self.cutMovingCountFormat = cutMovingCountFormat
        self.autoQuitName = autoQuitName
        self.autoQuitEnable = autoQuitEnable
        self.autoQuitEnableCaption = autoQuitEnableCaption
        self.autoQuitActiveNow = autoQuitActiveNow
        self.autoQuitHowTitle = autoQuitHowTitle
        self.autoQuitStep1 = autoQuitStep1
        self.autoQuitStep2 = autoQuitStep2
        self.autoQuitPredictableNote = autoQuitPredictableNote
        self.autoQuitOngoingWorkNote = autoQuitOngoingWorkNote
        self.autoQuitExceptionsTitle = autoQuitExceptionsTitle
        self.autoQuitExceptionsCaption = autoQuitExceptionsCaption
        self.autoQuitExceptionsEmpty = autoQuitExceptionsEmpty
        self.autoQuitAddApp = autoQuitAddApp
        self.uninstallerName = uninstallerName
        self.uninstallerEnableCaption = uninstallerEnableCaption
        self.uninstallerStep1 = uninstallerStep1
        self.uninstallerStep2 = uninstallerStep2
        self.uninstallerStep3 = uninstallerStep3
        self.uninstallerMenuItem = uninstallerMenuItem
        self.uninstallerDropTitle = uninstallerDropTitle
        self.uninstallerDropSubtitle = uninstallerDropSubtitle
        self.uninstallerChoose = uninstallerChoose
        self.uninstallerPickerTitle = uninstallerPickerTitle
        self.uninstallerPickerSearch = uninstallerPickerSearch
        self.uninstallerPickerEmpty = uninstallerPickerEmpty
        self.uninstallerEmptyNote = uninstallerEmptyNote
        self.uninstallerFDANote = uninstallerFDANote
        self.uninstallerFDAGrant = uninstallerFDAGrant
        self.uninstallerFDAHint = uninstallerFDAHint
        self.uninstallerFDARelaunch = uninstallerFDARelaunch
        self.uninstallerScanning = uninstallerScanning
        self.uninstallerRemoving = uninstallerRemoving
        self.uninstallerFoundTitle = uninstallerFoundTitle
        self.uninstallerSelectedFormat = uninstallerSelectedFormat
        self.uninstallerSelectAll = uninstallerSelectAll
        self.uninstallerRemove = uninstallerRemove
        self.uninstallerCancel = uninstallerCancel
        self.uninstallerConfirmationExpired = uninstallerConfirmationExpired
        self.uninstallerDoneTitle = uninstallerDoneTitle
        self.uninstallerFreedFormat = uninstallerFreedFormat
        self.uninstallerSomeFailed = uninstallerSomeFailed
        self.uninstallerFailedNeedsFDA = uninstallerFailedNeedsFDA
        self.uninstallerFailedMoreFormat = uninstallerFailedMoreFormat
        self.uninstallerAnother = uninstallerAnother
        self.uninstallerCatApp = uninstallerCatApp
        self.uninstallerCatSupport = uninstallerCatSupport
        self.uninstallerCatCaches = uninstallerCatCaches
        self.uninstallerCatPreferences = uninstallerCatPreferences
        self.uninstallerCatContainers = uninstallerCatContainers
        self.uninstallerCatLogs = uninstallerCatLogs
        self.uninstallerCatState = uninstallerCatState
        self.uninstallerCatOther = uninstallerCatOther
        self.uninstallerCommandBarBrowseTitle = uninstallerCommandBarBrowseTitle
        self.uninstallerCommandBarToggle = uninstallerCommandBarToggle
        self.uninstallerCommandBarCaption = uninstallerCommandBarCaption
        self.uninstallerWatchTrashToggle = uninstallerWatchTrashToggle
        self.uninstallerWatchTrashCaption = uninstallerWatchTrashCaption
        self.uninstallerConfirmTrashCleanup = uninstallerConfirmTrashCleanup
        self.uninstallerTrashUnavailable = uninstallerTrashUnavailable
        self.uninstallerCommandBarFinderTitle = uninstallerCommandBarFinderTitle
        self.uninstallerSelectionUnavailable = uninstallerSelectionUnavailable
        self.uninstallerRefusedNotApp = uninstallerRefusedNotApp
        self.uninstallerRefusedSystemFormat = uninstallerRefusedSystemFormat
        self.uninstallerRefusedSharedFormat = uninstallerRefusedSharedFormat
        self.uninstallerRefusedNestedFormat = uninstallerRefusedNestedFormat
        self.uninstallerRefusedSelfFormat = uninstallerRefusedSelfFormat
        self.uninstallerRefusedLinkFormat = uninstallerRefusedLinkFormat
        self.uninstallerRefusedUnidentifiedFormat = uninstallerRefusedUnidentifiedFormat
        self.uninstallerPickerHiddenNote = uninstallerPickerHiddenNote
        self.urlCleanerName = urlCleanerName
        self.urlCleanerEnable = urlCleanerEnable
        self.urlCleanerEnableCaption = urlCleanerEnableCaption
        self.urlCleanerActiveNow = urlCleanerActiveNow
        self.urlCleanerManualTitle = urlCleanerManualTitle
        self.urlCleanerInputPlaceholder = urlCleanerInputPlaceholder
        self.urlCleanerOutputPlaceholder = urlCleanerOutputPlaceholder
        self.urlCleanerPasteButton = urlCleanerPasteButton
        self.urlCleanerCopyButton = urlCleanerCopyButton
        self.urlCleanerClearButton = urlCleanerClearButton
        self.urlCleanerNoURL = urlCleanerNoURL
        self.urlCleanerNoChange = urlCleanerNoChange
        self.urlCleanerCleaned = urlCleanerCleaned
        self.urlCleanerCopied = urlCleanerCopied
        self.urlCleanerLocalNote = urlCleanerLocalNote
        self.homebrewName = homebrewName
        self.homebrewEnableCaption = homebrewEnableCaption
        self.homebrewMissingTitle = homebrewMissingTitle
        self.homebrewMissingBody = homebrewMissingBody
        self.homebrewInstallHomebrew = homebrewInstallHomebrew
        self.homebrewInstallHomebrewCaption = homebrewInstallHomebrewCaption
        self.homebrewInstallHomebrewOpened = homebrewInstallHomebrewOpened
        self.homebrewShellSetupTitle = homebrewShellSetupTitle
        self.homebrewShellSetupBody = homebrewShellSetupBody
        self.homebrewShellSetupButton = homebrewShellSetupButton
        self.homebrewShellSetupOpened = homebrewShellSetupOpened
        self.homebrewRefresh = homebrewRefresh
        self.homebrewCheckPackages = homebrewCheckPackages
        self.homebrewTrustTitle = homebrewTrustTitle
        self.homebrewTrustCaption = homebrewTrustCaption
        self.homebrewTrustButton = homebrewTrustButton
        self.homebrewSearchPlaceholder = homebrewSearchPlaceholder
        self.homebrewKeyboardHint = homebrewKeyboardHint
        self.homebrewSearchButton = homebrewSearchButton
        self.homebrewSearchResults = homebrewSearchResults
        self.homebrewInstalled = homebrewInstalled
        self.homebrewAll = homebrewAll
        self.homebrewFormulas = homebrewFormulas
        self.homebrewCasks = homebrewCasks
        self.homebrewNoPackages = homebrewNoPackages
        self.homebrewDependencies = homebrewDependencies
        self.homebrewGroupDependencies = homebrewGroupDependencies
        self.homebrewOrphans = homebrewOrphans
        self.homebrewOrphansNote = homebrewOrphansNote
        self.homebrewDependencyUpdatesFormat = homebrewDependencyUpdatesFormat
        self.homebrewNoSelection = homebrewNoSelection
        self.homebrewDetailsTitle = homebrewDetailsTitle
        self.homebrewInstall = homebrewInstall
        self.homebrewUninstall = homebrewUninstall
        self.homebrewUpgrade = homebrewUpgrade
        self.homebrewUpgradeAll = homebrewUpgradeAll
        self.homebrewUpdateHomebrew = homebrewUpdateHomebrew
        self.homebrewAllPackages = homebrewAllPackages
        self.homebrewOpenTerminal = homebrewOpenTerminal
        self.homebrewCancelOperation = homebrewCancelOperation
        self.homebrewClearLog = homebrewClearLog
        self.homebrewLastLogView = homebrewLastLogView
        self.homebrewLastLogHide = homebrewLastLogHide
        self.homebrewLogTitle = homebrewLogTitle
        self.homebrewVersion = homebrewVersion
        self.homebrewDescription = homebrewDescription
        self.homebrewHomepage = homebrewHomepage
        self.homebrewPopularity = homebrewPopularity
        self.homebrewPopularityFormat = homebrewPopularityFormat
        self.homebrewInstalledBadge = homebrewInstalledBadge
        self.homebrewNotInstalledBadge = homebrewNotInstalledBadge
        self.homebrewUpdates = homebrewUpdates
        self.homebrewUpdateAvailableBadge = homebrewUpdateAvailableBadge
        self.homebrewLatestVersion = homebrewLatestVersion
        self.homebrewConfirmInstallTitle = homebrewConfirmInstallTitle
        self.homebrewConfirmInstallBodyFormat = homebrewConfirmInstallBodyFormat
        self.homebrewConfirmUninstallTitle = homebrewConfirmUninstallTitle
        self.homebrewConfirmUninstallBodyFormat = homebrewConfirmUninstallBodyFormat
        self.homebrewConfirmUpgradeTitle = homebrewConfirmUpgradeTitle
        self.homebrewConfirmUpgradeBodyFormat = homebrewConfirmUpgradeBodyFormat
        self.homebrewConfirmUpgradeAllTitle = homebrewConfirmUpgradeAllTitle
        self.homebrewConfirmUpgradeAllBody = homebrewConfirmUpgradeAllBody
        self.homebrewConfirmUpdateHomebrewTitle = homebrewConfirmUpdateHomebrewTitle
        self.homebrewConfirmUpdateHomebrewBody = homebrewConfirmUpdateHomebrewBody
        self.homebrewTerminalFallback = homebrewTerminalFallback
        self.homebrewLoading = homebrewLoading
        self.homebrewSearchEmpty = homebrewSearchEmpty
        self.homebrewOperationInstallFormat = homebrewOperationInstallFormat
        self.homebrewOperationUninstallFormat = homebrewOperationUninstallFormat
        self.homebrewOperationUpgradeFormat = homebrewOperationUpgradeFormat
        self.homebrewOperationUpgradeAll = homebrewOperationUpgradeAll
        self.homebrewOperationUpdateHomebrew = homebrewOperationUpdateHomebrew
        self.homebrewOperationInstalledFormat = homebrewOperationInstalledFormat
        self.homebrewOperationUninstalledFormat = homebrewOperationUninstalledFormat
        self.homebrewOperationUpgradedFormat = homebrewOperationUpgradedFormat
        self.homebrewOperationUpgradedAll = homebrewOperationUpgradedAll
        self.homebrewOperationUpdatedHomebrew = homebrewOperationUpdatedHomebrew
        self.homebrewOperationFailedFormat = homebrewOperationFailedFormat
        self.homebrewOperationCancelled = homebrewOperationCancelled
        self.homebrewOperationPreparing = homebrewOperationPreparing
        self.homebrewOperationDownloading = homebrewOperationDownloading
        self.homebrewOperationInstalling = homebrewOperationInstalling
        self.homebrewOperationUninstalling = homebrewOperationUninstalling
        self.homebrewOperationUpgrading = homebrewOperationUpgrading
        self.homebrewOperationFinalizing = homebrewOperationFinalizing
        self.homebrewOperationRefreshing = homebrewOperationRefreshing
        self.homebrewOperationTerminal = homebrewOperationTerminal
        self.homebrewOperationElapsedFormat = homebrewOperationElapsedFormat
        self.homebrewOperationShowDetails = homebrewOperationShowDetails
        self.homebrewOperationHideDetails = homebrewOperationHideDetails
        self.homebrewOperationTechnicalLog = homebrewOperationTechnicalLog
        self.homebrewOperationProgressUnknown = homebrewOperationProgressUnknown
        self.mediaName = mediaName
        self.mediaEnableCaption = mediaEnableCaption
        self.mediaLocalNote = mediaLocalNote
        self.mediaToolVideo = mediaToolVideo
        self.mediaToolGIF = mediaToolGIF
        self.mediaToolImage = mediaToolImage
        self.mediaToolText = mediaToolText
        self.mediaSelectFile = mediaSelectFile
        self.mediaDropHint = mediaDropHint
        self.mediaOutput = mediaOutput
        self.mediaOutputAutomatic = mediaOutputAutomatic
        self.mediaChooseOutput = mediaChooseOutput
        self.mediaStartVideo = mediaStartVideo
        self.mediaStartGIF = mediaStartGIF
        self.mediaStartImage = mediaStartImage
        self.mediaStartConvertPDF = mediaStartConvertPDF
        self.mediaStartText = mediaStartText
        self.mediaCancel = mediaCancel
        self.mediaStartTime = mediaStartTime
        self.mediaEndTime = mediaEndTime
        self.mediaQuality = mediaQuality
        self.mediaCompressionLow = mediaCompressionLow
        self.mediaCompressionMedium = mediaCompressionMedium
        self.mediaCompressionHigh = mediaCompressionHigh
        self.mediaCompressionLowDescription = mediaCompressionLowDescription
        self.mediaCompressionMediumDescription = mediaCompressionMediumDescription
        self.mediaCompressionHighDescription = mediaCompressionHighDescription
        self.mediaMaxSize = mediaMaxSize
        self.mediaSizingResolution = mediaSizingResolution
        self.mediaSizingFileSize = mediaSizingFileSize
        self.mediaTargetSize = mediaTargetSize
        self.mediaTargetSizeHint = mediaTargetSizeHint
        self.mediaErrorTargetTooSmall = mediaErrorTargetTooSmall
        self.mediaMegabytesSuffix = mediaMegabytesSuffix
        self.mediaWidth = mediaWidth
        self.mediaFPS = mediaFPS
        self.mediaKeepAudio = mediaKeepAudio
        self.mediaCodec = mediaCodec
        self.mediaFormat = mediaFormat
        self.mediaStripMetadata = mediaStripMetadata
        self.mediaLoopGIF = mediaLoopGIF
        self.mediaOCRMode = mediaOCRMode
        self.mediaOCRAccurate = mediaOCRAccurate
        self.mediaOCRFast = mediaOCRFast
        self.mediaLanguageCorrection = mediaLanguageCorrection
        self.mediaTextOutputNote = mediaTextOutputNote
        self.mediaRunning = mediaRunning
        self.mediaCompleted = mediaCompleted
        self.mediaCancelled = mediaCancelled
        self.mediaOpenInFinder = mediaOpenInFinder
        self.mediaCopyText = mediaCopyText
        self.mediaRunAgain = mediaRunAgain
        self.mediaEmptyText = mediaEmptyText
        self.mediaResultSavedFormat = mediaResultSavedFormat
        self.mediaResultSizeFormat = mediaResultSizeFormat
        self.mediaResultGrewCaption = mediaResultGrewCaption
        self.mediaErrorNoFile = mediaErrorNoFile
        self.mediaErrorNoVideo = mediaErrorNoVideo
        self.mediaErrorSameOutput = mediaErrorSameOutput
        self.mediaErrorUnsupported = mediaErrorUnsupported
        self.shelfName = shelfName
        self.shelfEnable = shelfEnable
        self.shelfEnableCaption = shelfEnableCaption
        self.shelfHowTitle = shelfHowTitle
        self.shelfStep1 = shelfStep1
        self.shelfStep2 = shelfStep2
        self.shelfStep3 = shelfStep3
        self.shelfShakeToggle = shelfShakeToggle
        self.shelfShakeCaption = shelfShakeCaption
        self.shelfShiftToggle = shelfShiftToggle
        self.shelfShiftCaption = shelfShiftCaption
        self.shelfDropZoneToggle = shelfDropZoneToggle
        self.shelfDropZoneCaption = shelfDropZoneCaption
        self.shelfDropZoneCaptionTopCenter = shelfDropZoneCaptionTopCenter
        self.shelfDropZoneLabel = shelfDropZoneLabel
        self.shelfDockPlacement = shelfDockPlacement
        self.shelfDockMenuBar = shelfDockMenuBar
        self.shelfDockTopCenter = shelfDockTopCenter
        self.shelfDockIslandNote = shelfDockIslandNote
        self.shelfCollapse = shelfCollapse
        self.shelfBehaviorTitle = shelfBehaviorTitle
        self.shelfCloseAfterDrop = shelfCloseAfterDrop
        self.shelfCloseAfterDropCaption = shelfCloseAfterDropCaption
        self.shelfRemoveAfterDrop = shelfRemoveAfterDrop
        self.shelfRemoveAfterDropCaption = shelfRemoveAfterDropCaption
        self.shelfExclusionsTitle = shelfExclusionsTitle
        self.shelfExclusionsEmpty = shelfExclusionsEmpty
        self.shelfExclusionsCaption = shelfExclusionsCaption
        self.shelfPin = shelfPin
        self.shelfUnpin = shelfUnpin
        self.extraBrightnessName = extraBrightnessName
        self.extraBrightnessCaption = extraBrightnessCaption
        self.extraBrightnessLevelLabel = extraBrightnessLevelLabel
        self.extraBrightnessUnsupported = extraBrightnessUnsupported
        self.shelfHotkeyLabel = shelfHotkeyLabel
        self.shelfOpenNow = shelfOpenNow
        self.shelfNoPermission = shelfNoPermission
        self.shelfMenuItem = shelfMenuItem
        self.shelfTitle = shelfTitle
        self.shelfEmpty = shelfEmpty
        self.shelfClearAll = shelfClearAll
        self.shelfRemoveSelected = shelfRemoveSelected
        self.shelfSelectedFormat = shelfSelectedFormat
        self.shelfHint = shelfHint
        self.shelfItemImage = shelfItemImage
        self.shelfTooltipItemsFormat = shelfTooltipItemsFormat
        self.shelfTooltipItemsFew = shelfTooltipItemsFew
        self.shelfTooltipImageSingular = shelfTooltipImageSingular
        self.shelfTooltipImageFew = shelfTooltipImageFew
        self.shelfTooltipImagePlural = shelfTooltipImagePlural
        self.shelfTooltipFileSingular = shelfTooltipFileSingular
        self.shelfTooltipFileFew = shelfTooltipFileFew
        self.shelfTooltipFilePlural = shelfTooltipFilePlural
        self.shelfTooltipNoteSingular = shelfTooltipNoteSingular
        self.shelfTooltipNoteFew = shelfTooltipNoteFew
        self.shelfTooltipNotePlural = shelfTooltipNotePlural
        self.shelfTooltipLinkSingular = shelfTooltipLinkSingular
        self.shelfTooltipLinkFew = shelfTooltipLinkFew
        self.shelfTooltipLinkPlural = shelfTooltipLinkPlural
        self.shelfActionOpen = shelfActionOpen
        self.shelfActionOpenWith = shelfActionOpenWith
        self.shelfActionShare = shelfActionShare
        self.shelfActionPin = shelfActionPin
        self.shelfActionUnpin = shelfActionUnpin
        self.breakdownMeasuring = breakdownMeasuring
        self.mixerSection = mixerSection
        self.mixerEmpty = mixerEmpty
        self.mixerUnavailable = mixerUnavailable
        self.mixerPermissionBody = mixerPermissionBody
        self.mixerResetTooltip = mixerResetTooltip
        self.mixerOutputDefault = mixerOutputDefault
        self.mixerOutputCurrent = mixerOutputCurrent
        self.mixerOutputUnavailable = mixerOutputUnavailable
        self.mixerOutputFallback = mixerOutputFallback
        self.mixerBypassedCaption = mixerBypassedCaption
        self.mixerOtherAudioName = mixerOtherAudioName
        self.mixerOutputTooltip = mixerOutputTooltip
        self.mixerAirPlayChooseSpeaker = mixerAirPlayChooseSpeaker
        self.mixerSystemOutputTitle = mixerSystemOutputTitle
        self.mixerSystemOutputNoDevices = mixerSystemOutputNoDevices
        self.mixerSystemOutputTooltip = mixerSystemOutputTooltip
        self.mixerSystemOutputErrorFormat = mixerSystemOutputErrorFormat
        self.mixerLowerOnHeadphonesDisconnect = mixerLowerOnHeadphonesDisconnect
        self.mixerLowerOnHeadphonesDisconnectCaption = mixerLowerOnHeadphonesDisconnectCaption
        self.mixerHeadphonesDisconnectVolume = mixerHeadphonesDisconnectVolume
        self.preciseVolumeRollerEnable = preciseVolumeRollerEnable
        self.preciseVolumeRollerCaption = preciseVolumeRollerCaption
        self.preciseVolumeRollerTapFailed = preciseVolumeRollerTapFailed
        self.soundOutputSwitcherTitle = soundOutputSwitcherTitle
        self.soundOutputSwitcherEnable = soundOutputSwitcherEnable
        self.soundOutputSwitcherCaption = soundOutputSwitcherCaption
        self.soundOutputSwitcherDevices = soundOutputSwitcherDevices
        self.soundOutputSwitcherNoAvailableSelection = soundOutputSwitcherNoAvailableSelection
        self.mixerInputTitle = mixerInputTitle
        self.mixerInputNoDevices = mixerInputNoDevices
        self.mixerInputUnavailable = mixerInputUnavailable
        self.mixerInputFallback = mixerInputFallback
        self.mixerInputTooltip = mixerInputTooltip
        self.mixerInputErrorFormat = mixerInputErrorFormat
        self.mixerVisibleApps = mixerVisibleApps
        self.mixerAllShown = mixerAllShown
        self.mixerHiddenCountLabel = mixerHiddenCountLabel
        self.mixerHideFromList = mixerHideFromList
        self.audioPrioritySection = audioPrioritySection
        self.audioPriorityOutputEnable = audioPriorityOutputEnable
        self.audioPriorityInputEnable = audioPriorityInputEnable
        self.audioPriorityOutputList = audioPriorityOutputList
        self.audioPriorityInputList = audioPriorityInputList
        self.audioPriorityMoveUp = audioPriorityMoveUp
        self.audioPriorityMoveDown = audioPriorityMoveDown
        self.audioPriorityUnavailable = audioPriorityUnavailable
        self.audioPriorityRemove = audioPriorityRemove
        self.audioPriorityCurrent = audioPriorityCurrent
        self.audioPriorityCaption = audioPriorityCaption
        self.updatesSection = updatesSection
        self.autoCheckToggle = autoCheckToggle
        self.includeBetaUpdatesToggle = includeBetaUpdatesToggle
        self.includeBetaUpdatesCaption = includeBetaUpdatesCaption
        self.betaBadgeLabel = betaBadgeLabel
        self.checkNowButton = checkNowButton
        self.updateChecking = updateChecking
        self.updateUpToDate = updateUpToDate
        self.updateAvailablePrefix = updateAvailablePrefix
        self.updateInstallButton = updateInstallButton
        self.updateDownloading = updateDownloading
        self.updateInstalling = updateInstalling
        self.updateFailedPrefix = updateFailedPrefix
        self.updateLastChecked = updateLastChecked
        self.updateNotifyTitle = updateNotifyTitle
        self.updateInstallFailedBody = updateInstallFailedBody
        self.updateNeedsApplicationsTitle = updateNeedsApplicationsTitle
        self.updateNeedsApplicationsBody = updateNeedsApplicationsBody
        self.menuCheckUpdates = menuCheckUpdates
        self.permissionRequired = permissionRequired
        self.permissionAccessibility = permissionAccessibility
        self.permissionScreenRecording = permissionScreenRecording
        self.permissionGranted = permissionGranted
        self.permissionMissing = permissionMissing
        self.permissionOpenSettings = permissionOpenSettings
        self.permissionRequest = permissionRequest
        self.permissionRestartNote = permissionRestartNote
        self.secureInputTitle = secureInputTitle
        self.secureInputHeldFormat = secureInputHeldFormat
        self.secureInputUnattributed = secureInputUnattributed
        self.secureInputUnidentified = secureInputUnidentified
        self.secureInputRevealFormat = secureInputRevealFormat
        self.secureInputSwitcherHeldFormat = secureInputSwitcherHeldFormat
        self.secureInputSwitcherUnattributed = secureInputSwitcherUnattributed
        self.secureInputSwitcherUnidentified = secureInputSwitcherUnidentified
        self.aboutDescription = aboutDescription
        self.versionPrefix = versionPrefix
        self.reviewIntro = reviewIntro
        self.reviewHighlights = reviewHighlights
        self.viewOnGitHub = viewOnGitHub
        self.obContinue = obContinue
        self.obBack = obBack
        self.obSkipStep = obSkipStep
        self.obStart = obStart
        self.obStepWelcomeTitle = obStepWelcomeTitle
        self.obStepWelcomeBody = obStepWelcomeBody
        self.obWelcomeBullet1Title = obWelcomeBullet1Title
        self.obWelcomeBullet1Body = obWelcomeBullet1Body
        self.obWelcomeBullet2Title = obWelcomeBullet2Title
        self.obWelcomeBullet2Body = obWelcomeBullet2Body
        self.obWelcomeBullet3Title = obWelcomeBullet3Title
        self.obWelcomeBullet3Body = obWelcomeBullet3Body
        self.obLanguageLabel = obLanguageLabel
        self.obStepAccessibilityTitle = obStepAccessibilityTitle
        self.obStepAccessibilityBody = obStepAccessibilityBody
        self.obAccessibilityWhy = obAccessibilityWhy
        self.obStepRecordingTitle = obStepRecordingTitle
        self.obStepRecordingBody = obStepRecordingBody
        self.obRecordingWhy = obRecordingWhy
        self.obStepMonitorTitle = obStepMonitorTitle
        self.obStepMonitorBody = obStepMonitorBody
        self.obMonitorNoPermission = obMonitorNoPermission
        self.obStepOptionalTitle = obStepOptionalTitle
        self.obStepOptionalBody = obStepOptionalBody
        self.obStepStatusTitle = obStepStatusTitle
        self.obStepStatusBody = obStepStatusBody
        self.obStatusRecheck = obStatusRecheck
        self.obStepDoneTitle = obStepDoneTitle
        self.obStepDoneBody = obStepDoneBody
        self.obDoneHint = obDoneHint
        self.obWhatsNewTitle = obWhatsNewTitle
        self.obWhatsNewFallback = obWhatsNewFallback
        self.obLanguageUpdateTitle = obLanguageUpdateTitle
        self.obLanguageUpdateBody = obLanguageUpdateBody
        self.obPurposeTitle = obPurposeTitle
        self.obPurposeBody = obPurposeBody
        self.obPurposeSkip = obPurposeSkip
        self.tabMonitor = tabMonitor
        self.monitorMenuBarSection = monitorMenuBarSection
        self.monitorMenuBarPreview = monitorMenuBarPreview
        self.monitorMenuBarCaption = monitorMenuBarCaption
        self.monitorCombineTemperatures = monitorCombineTemperatures
        self.monitorCombineTemperaturesCaption = monitorCombineTemperaturesCaption
        self.monitorSeparateMenuBarMetrics = monitorSeparateMenuBarMetrics
        self.monitorSeparateMenuBarMetricsCaption = monitorSeparateMenuBarMetricsCaption
        self.monitorNetworkUploadFirst = monitorNetworkUploadFirst
        self.monitorShowCPU = monitorShowCPU
        self.monitorShowMemory = monitorShowMemory
        self.monitorShowNetwork = monitorShowNetwork
        self.monitorShowPowerLabel = monitorShowPowerLabel
        self.monitorIntervalLabel = monitorIntervalLabel
        self.monitorInterval1 = monitorInterval1
        self.monitorInterval2 = monitorInterval2
        self.monitorInterval5 = monitorInterval5
        self.monitorPanelSection = monitorPanelSection
        self.panelNavigationMode = panelNavigationMode
        self.panelNavigationCaption = panelNavigationCaption
        self.panelFooterSections = panelFooterSections
        self.panelFooterList = panelFooterList
        self.betaBadge = betaBadge
        self.betaFeatureWarning = betaFeatureWarning
        self.networkSection = networkSection
        self.networkIPAddresses = networkIPAddresses
        self.networkLocalIP = networkLocalIP
        self.networkDownload = networkDownload
        self.networkUpload = networkUpload
        self.networkThisSession = networkThisSession
        self.networkMeasuring = networkMeasuring
        self.networkApps = networkApps
        self.networkAppsIdle = networkAppsIdle
        self.diskSection = diskSection
        self.diskUsed = diskUsed
        self.diskFree = diskFree
        self.diskMenuBarStyleLabel = diskMenuBarStyleLabel
        self.diskMenuBarUsedPercentage = diskMenuBarUsedPercentage
        self.diskMenuBarAvailableSpace = diskMenuBarAvailableSpace
        self.diskMenuBarUsedSpace = diskMenuBarUsedSpace
        self.diskAvailable = diskAvailable
        self.diskPurgeable = diskPurgeable
        self.diskInternal = diskInternal
        self.diskExternal = diskExternal
        self.diskSelect = diskSelect
        self.diskRead = diskRead
        self.diskWrite = diskWrite
        self.diskSMARTStatus = diskSMARTStatus
        self.diskSMARTUnavailable = diskSMARTUnavailable
        self.diskTotalRead = diskTotalRead
        self.diskTotalWritten = diskTotalWritten
        self.diskTemperature = diskTemperature
        self.diskHealth = diskHealth
        self.diskPowerCycles = diskPowerCycles
        self.diskPowerOnHours = diskPowerOnHours
        self.diskUnsafeShutdowns = diskUnsafeShutdowns
        self.diskMediaErrors = diskMediaErrors
        self.diskEject = diskEject
        self.diskEjectAll = diskEjectAll
        self.diskEjecting = diskEjecting
        self.diskReadyToRemove = diskReadyToRemove
        self.diskEjectFailed = diskEjectFailed
        self.diskProtectionCaption = diskProtectionCaption
        self.diskNoExternal = diskNoExternal
        self.diskOpenInFinder = diskOpenInFinder
        self.diskStorageSettings = diskStorageSettings
        self.diskNoDisks = diskNoDisks
        self.powerSection = powerSection
        self.powerSystem = powerSystem
        self.powerAdapter = powerAdapter
        self.powerBattery = powerBattery
        self.powerCharging = powerCharging
        self.powerOnBattery = powerOnBattery
        self.powerPluggedIn = powerPluggedIn
        self.powerUnavailable = powerUnavailable
        self.powerAdapterMaxFormat = powerAdapterMaxFormat
        self.monitorShowGPU = monitorShowGPU
        self.monitorShowCPUTemperature = monitorShowCPUTemperature
        self.monitorShowGPUTemperature = monitorShowGPUTemperature
        self.monitorShowBatteryTemperature = monitorShowBatteryTemperature
        self.monitorShowPeripheralBattery = monitorShowPeripheralBattery
        self.peripheralBatteryNoDevices = peripheralBatteryNoDevices
        self.monitorGraphsSection = monitorGraphsSection
        self.updateBannerTitle = updateBannerTitle
        self.updateBannerAction = updateBannerAction
        self.obStepMenuBarTitle = obStepMenuBarTitle
        self.obStepMenuBarBody = obStepMenuBarBody
        self.obStepMenuBarNote = obStepMenuBarNote
        self.monitorMenuBarPresetLabel = monitorMenuBarPresetLabel
        self.menuBarPresetReadable = menuBarPresetReadable
        self.menuBarPresetDense = menuBarPresetDense
        self.menuBarSpacingLabel = menuBarSpacingLabel
        self.menuBarSpacingStandard = menuBarSpacingStandard
        self.menuBarSpacingCompact = menuBarSpacingCompact
        self.menuBarHideIconToggle = menuBarHideIconToggle
        self.menuBarHideIconCaption = menuBarHideIconCaption
        self.monitorLabelStyleLabel = monitorLabelStyleLabel
        self.menuBarLabelStyleCompact = menuBarLabelStyleCompact
        self.menuBarLabelStyleClassic = menuBarLabelStyleClassic
        self.monitorMemoryStyleLabel = monitorMemoryStyleLabel
        self.monitorMemoryPressureDot = monitorMemoryPressureDot
        self.memoryStyleDot = memoryStyleDot
        self.memoryStylePercent = memoryStylePercent
        self.memoryStyleBoth = memoryStyleBoth
        self.systemUptime = systemUptime
        self.batteryCharge = batteryCharge
        self.powerHealth = powerHealth
        self.powerCycles = powerCycles
        self.speedTestRun = speedTestRun
        self.speedTestAgain = speedTestAgain
        self.speedTestLatency = speedTestLatency
        self.speedTestTesting = speedTestTesting
        self.speedTestFailed = speedTestFailed
        self.monitorShowInPanel = monitorShowInPanel
        self.disclosureExpanded = disclosureExpanded
        self.disclosureCollapsed = disclosureCollapsed
        self.panelHideItem = panelHideItem
        self.panelShowItem = panelShowItem
        self.panelHiddenItem = panelHiddenItem
        self.monitorItemUptime = monitorItemUptime
        self.monitorItemNetSpeed = monitorItemNetSpeed
        self.monitorItemNetTotals = monitorItemNetTotals
        self.monitorItemNetTest = monitorItemNetTest
        self.monitorItemDiskUsage = monitorItemDiskUsage
        self.monitorItemDiskActivity = monitorItemDiskActivity
        self.monitorItemDiskSMART = monitorItemDiskSMART
        self.monitorItemDiskProtection = monitorItemDiskProtection
        self.monitorItemDiskTools = monitorItemDiskTools
        self.monitorPanelConfigHint = monitorPanelConfigHint
        self.monitorOrderHint = monitorOrderHint
        self.obStepPanelTitle = obStepPanelTitle
        self.obStepPanelBody = obStepPanelBody
        self.obStepPanelNavigationTitle = obStepPanelNavigationTitle
        self.obStepPanelNavigationBody = obStepPanelNavigationBody
        self.cleaningMenuItem = cleaningMenuItem
        self.utilitiesSection = utilitiesSection
        self.quickControlsSection = quickControlsSection
        self.panelCategoryWindows = panelCategoryWindows
        self.panelCategoryInput = panelCategoryInput
        self.panelCategoryFiles = panelCategoryFiles
        self.windowMaximizeName = windowMaximizeName
        self.windowMaximizeCaption = windowMaximizeCaption
        self.windowMaximizeActiveNow = windowMaximizeActiveNow
        self.windowMaximizeNeedsAccessibility = windowMaximizeNeedsAccessibility
        self.keyDebounceName = keyDebounceName
        self.keyDebounceEnable = keyDebounceEnable
        self.keyDebounceCaption = keyDebounceCaption
        self.keyDebounceActiveNow = keyDebounceActiveNow
        self.keyDebounceGlobalWindow = keyDebounceGlobalWindow
        self.keyDebouncePerKeySection = keyDebouncePerKeySection
        self.keyDebouncePerKeyCaption = keyDebouncePerKeyCaption
        self.keyDebounceKeyLabel = keyDebounceKeyLabel
        self.keyDebounceWindowLabel = keyDebounceWindowLabel
        self.keyDebounceAddKey = keyDebounceAddKey
        self.keyDebounceNoOverrides = keyDebounceNoOverrides
        self.keyDebounceRemoveKey = keyDebounceRemoveKey
        self.cleaningPanelCaption = cleaningPanelCaption
        self.cleaningOverlayTitle = cleaningOverlayTitle
        self.cleaningOverlaySubtitle = cleaningOverlaySubtitle
        self.cleaningOverlayUnlock = cleaningOverlayUnlock
        self.cleaningOverlayMouseHint = cleaningOverlayMouseHint
        self.cleaningKeepScreenVisibleToggle = cleaningKeepScreenVisibleToggle
        self.cleaningKeepScreenVisibleCaption = cleaningKeepScreenVisibleCaption
        self.cleaningStartNow = cleaningStartNow
        self.cleaningNeedsAxTitle = cleaningNeedsAxTitle
        self.cleaningNeedsAxBody = cleaningNeedsAxBody
        self.tabSupport = tabSupport
        self.shortcutsPageCaption = shortcutsPageCaption
        self.shortcutsPageTitle = shortcutsPageTitle
        self.settingsSearchPlaceholder = settingsSearchPlaceholder
        self.donateHeading = donateHeading
        self.donateMessage = donateMessage
        self.donateButton = donateButton
        self.donateThanks = donateThanks
        self.supportIntroTitle = supportIntroTitle
        self.supportIntroMessage = supportIntroMessage
        self.supportIntroStarButton = supportIntroStarButton
        self.supportIntroStarMessage = supportIntroStarMessage
        self.supportIntroStarHint = supportIntroStarHint
        self.supportIntroCoffeeButton = supportIntroCoffeeButton
        self.supportIntroLaterButton = supportIntroLaterButton
        self.supportIntroDoneButton = supportIntroDoneButton
        self.discordIntroTitle = discordIntroTitle
        self.discordIntroMessage = discordIntroMessage
        self.discordIntroJoinButton = discordIntroJoinButton
        self.communityIntroTitle = communityIntroTitle
        self.communityIntroMessage = communityIntroMessage
        self.communityIntroFollowButton = communityIntroFollowButton
        self.homebrewOfficialIntroTitle = homebrewOfficialIntroTitle
        self.homebrewOfficialIntroMessage = homebrewOfficialIntroMessage
        self.homebrewOfficialIntroInstallLabel = homebrewOfficialIntroInstallLabel
        self.homebrewOfficialIntroMigrationTitle = homebrewOfficialIntroMigrationTitle
        self.homebrewOfficialIntroMigrationMessage = homebrewOfficialIntroMigrationMessage
        self.homebrewOfficialIntroCopyButton = homebrewOfficialIntroCopyButton
        self.updateShowcaseTitle = updateShowcaseTitle
        self.updateShowcaseMessage = updateShowcaseMessage
        self.updateShowcaseUnavailable = updateShowcaseUnavailable
        self.updateShowcaseRestart = updateShowcaseRestart
        self.showMenuBarIcon = showMenuBarIcon
        self.menuBarIconStillHiddenTitle = menuBarIconStillHiddenTitle
        self.menuBarIconStillHiddenBody = menuBarIconStillHiddenBody
        self.menuBarIconManagerHintFormat = menuBarIconManagerHintFormat
        self.menuBarIconDisallowedBody = menuBarIconDisallowedBody
        self.shortcutRecording = shortcutRecording
        self.shortcutReset = shortcutReset
        self.shortcutNone = shortcutNone
        self.shortcutClear = shortcutClear
        self.shortcutInvalid = shortcutInvalid
        self.shortcutPressKeys = shortcutPressKeys
        self.shortcutEscapeHint = shortcutEscapeHint
        self.shortcutDeleteHint = shortcutDeleteHint
        self.shortcutNotCaptured = shortcutNotCaptured
        self.shortcutConflictFormat = shortcutConflictFormat
        self.shortcutTakeOverOffer = shortcutTakeOverOffer
        self.shortcutTakeOverAction = shortcutTakeOverAction
        self.shortcutTakeOverCaption = shortcutTakeOverCaption
        self.shortcutTakeOverDismiss = shortcutTakeOverDismiss
        self.shortcutUnavailable = shortcutUnavailable
        self.shelfShortcutToggle = shelfShortcutToggle
        self.switcherUsageHintFormat = switcherUsageHintFormat
        self.musicBlockSection = musicBlockSection
        self.musicBlockTitle = musicBlockTitle
        self.musicBlockCaption = musicBlockCaption
        self.musicBlockUnavailable = musicBlockUnavailable
        self.musicBlockReplacementLabel = musicBlockReplacementLabel
        self.musicBlockReplacementNone = musicBlockReplacementNone
        self.musicBlockReplacementBlocked = musicBlockReplacementBlocked
        self.musicBlockChooseApp = musicBlockChooseApp
        self.musicBlockPlayReplacement = musicBlockPlayReplacement
        self.cleanerName = cleanerName
        self.cleanerIntroTitle = cleanerIntroTitle
        self.cleanerIntroCaption = cleanerIntroCaption
        self.cleanerScan = cleanerScan
        self.cleanerScanning = cleanerScanning
        self.cleanerCleaning = cleanerCleaning
        self.cleanerCatLeftovers = cleanerCatLeftovers
        self.cleanerCatLoginItems = cleanerCatLoginItems
        self.cleanerCatCaches = cleanerCatCaches
        self.cleanerCatLogs = cleanerCatLogs
        self.cleanerCatDeveloper = cleanerCatDeveloper
        self.cleanerCatTrash = cleanerCatTrash
        self.cleanerLeftoversNote = cleanerLeftoversNote
        self.cleanerLoginItemsNote = cleanerLoginItemsNote
        self.cleanerTrashNote = cleanerTrashNote
        self.cleanerCatDeviceBackups = cleanerCatDeviceBackups
        self.cleanerDeviceBackupsCaption = cleanerDeviceBackupsCaption
        self.cleanerCatScreenshots = cleanerCatScreenshots
        self.cleanerScreenshotsCaptionFormat = cleanerScreenshotsCaptionFormat
        self.cleanerScreenshotsSettingCaption = cleanerScreenshotsSettingCaption
        self.cleanerScreenshotsAfterFormat = cleanerScreenshotsAfterFormat
        self.cleanerNothingFound = cleanerNothingFound
        self.cleanerClean = cleanerClean
        self.cleanerDoneNote = cleanerDoneNote
        self.cleanerAgain = cleanerAgain
        self.cleanerRevealInFinder = cleanerRevealInFinder
        self.cleanerPanelCaption = cleanerPanelCaption
        self.cleanerSafeSection = cleanerSafeSection
        self.cleanerOptionalSection = cleanerOptionalSection
        self.cleanerCatOtherCaches = cleanerCatOtherCaches
        self.cleanerCachesCaption = cleanerCachesCaption
        self.cleanerLogsCaption = cleanerLogsCaption
        self.cleanerDeveloperCaption = cleanerDeveloperCaption
        self.cleanerLoginItemsCaption = cleanerLoginItemsCaption
        self.cleanerLeftoversCaption = cleanerLeftoversCaption
        self.cleanerOtherCachesCaption = cleanerOtherCachesCaption
        self.cleanerCleanSizeFormat = cleanerCleanSizeFormat
        self.cleanerScheduleTitle = cleanerScheduleTitle
        self.cleanerScheduleOff = cleanerScheduleOff
        self.cleanerScheduleDaily = cleanerScheduleDaily
        self.cleanerScheduleWeekly = cleanerScheduleWeekly
        self.cleanerScheduleCaption = cleanerScheduleCaption
        self.cleanerScheduleLastFormat = cleanerScheduleLastFormat
        self.cleanerAutoNotificationFormat = cleanerAutoNotificationFormat
        self.cleanerScheduleNextFormat = cleanerScheduleNextFormat
        self.cleanerScheduleRanFormat = cleanerScheduleRanFormat
        self.cleanerScheduleNotifyToggle = cleanerScheduleNotifyToggle
        self.cleanerNotifDenied = cleanerNotifDenied
        self.cleanerNotifOpenSettings = cleanerNotifOpenSettings
        self.launchAtLoginNeedsApplications = launchAtLoginNeedsApplications
        self.launchAtLoginNeedsApproval = launchAtLoginNeedsApproval
        self.ocrRemoveLineBreaksToggle = ocrRemoveLineBreaksToggle
        self.ocrRemoveLineBreaksCaption = ocrRemoveLineBreaksCaption
        self.ocrQRToggle = ocrQRToggle
        self.ocrQRCaption = ocrQRCaption
        self.ocrQRCopied = ocrQRCopied
        self.qrResultTitle = qrResultTitle
        self.qrResultCopy = qrResultCopy
        self.qrResultOpen = qrResultOpen
        self.highlightsTitle = highlightsTitle
        self.highlightsTitleClipboardRedesign = highlightsTitleClipboardRedesign
        self.highlightsTitleWindowLayout = highlightsTitleWindowLayout
        self.highlightsTitleQuitProtection = highlightsTitleQuitProtection
        self.highlightsTitleRecorderBlur = highlightsTitleRecorderBlur
        self.highlightsCaptionDockPreview = highlightsCaptionDockPreview
        self.highlightsCaptionScreenshot = highlightsCaptionScreenshot
        self.highlightsCaptionSnippetLibrary = highlightsCaptionSnippetLibrary
        self.highlightsCaptionCapturePalette = highlightsCaptionCapturePalette
        self.highlightsCaptionClipboardRedesign = highlightsCaptionClipboardRedesign
        self.highlightsCaptionWindowLayout = highlightsCaptionWindowLayout
        self.highlightsCaptionQuitProtection = highlightsCaptionQuitProtection
        self.highlightsCaptionRecorderBlur = highlightsCaptionRecorderBlur
        self.highlightsConfigure = highlightsConfigure
        self.highlightsTry = highlightsTry
        self.highlightsSeeAll = highlightsSeeAll
        self.switcherCurrentSpaceOnly = switcherCurrentSpaceOnly
        self.switcherCurrentSpaceOnlyCaption = switcherCurrentSpaceOnlyCaption
        self.shelfFileMissing = shelfFileMissing
        self.previewSizeSmall = previewSizeSmall
        self.mixerSoundEffectsOutputTitle = mixerSoundEffectsOutputTitle
        self.mixerSoundEffectsOutputTooltip = mixerSoundEffectsOutputTooltip
        self.monitorOpenActivityMonitor = monitorOpenActivityMonitor
        self.dockClickHide = dockClickHide
        self.dockClickHideCaption = dockClickHideCaption
        self.monitorMemoryMetricLabel = monitorMemoryMetricLabel
        self.memoryMetricUsed = memoryMetricUsed
        self.memoryMetricApp = memoryMetricApp
        self.keepAwakeRightClickToggle = keepAwakeRightClickToggle
        self.keepAwakeRightClickToggleCaption = keepAwakeRightClickToggleCaption
        self.urlCleanerRulesTitle = urlCleanerRulesTitle
        self.urlCleanerRulesCaption = urlCleanerRulesCaption
        self.urlCleanerRulesCoverageCaption = urlCleanerRulesCoverageCaption
        self.urlCleanerRulesAllSites = urlCleanerRulesAllSites
        self.urlCleanerRulesCountSingular = urlCleanerRulesCountSingular
        self.urlCleanerRulesCountPluralFormat = urlCleanerRulesCountPluralFormat
        self.urlCleanerRulesAddSite = urlCleanerRulesAddSite
        self.urlCleanerRulesParameterPlaceholder = urlCleanerRulesParameterPlaceholder
        self.urlCleanerRulesMatchCaption = urlCleanerRulesMatchCaption
        self.urlCleanerRulesAddButton = urlCleanerRulesAddButton
        self.urlCleanerRulesRemoveButton = urlCleanerRulesRemoveButton
        self.urlCleanerRulesRemoveSiteButton = urlCleanerRulesRemoveSiteButton
        self.urlCleanerRulesRestoreSiteButton = urlCleanerRulesRestoreSiteButton
        self.urlCleanerRemovedFormat = urlCleanerRemovedFormat
        self.switcherSearchPin = switcherSearchPin
        self.switcherSearchPinCaption = switcherSearchPinCaption
        self.invertVerticalScroll = invertVerticalScroll
        self.invertHorizontalScroll = invertHorizontalScroll
        self.scrollHorizontalName = scrollHorizontalName
        self.zoomSection = zoomSection
        self.zoomControlNote = zoomControlNote
        self.pinchZoom = pinchZoom
        self.scrollHorizontalModifierLabel = scrollHorizontalModifierLabel
        self.scrollHorizontalCommandKey = scrollHorizontalCommandKey
        self.scrollHorizontalCaption = scrollHorizontalCaption
        self.switcherShowShortcutHints = switcherShowShortcutHints
        self.switcherShowShortcutHintsCaption = switcherShowShortcutHintsCaption
        self.uninstallerHomebrewPackageFormat = uninstallerHomebrewPackageFormat
        self.uninstallerHomebrewCheckFailed = uninstallerHomebrewCheckFailed
        self.shelfEdgeToggle = shelfEdgeToggle
        self.shelfEdgeCaption = shelfEdgeCaption
        self.focusFollowsMouseName = focusFollowsMouseName
        self.focusFollowsMouseCaption = focusFollowsMouseCaption
        self.focusFollowsMouseDelay = focusFollowsMouseDelay
        self.focusFollowsMouseRaise = focusFollowsMouseRaise
        self.focusFollowsMouseWaitForStop = focusFollowsMouseWaitForStop
        self.switcherMinimizedPlacementLabel = switcherMinimizedPlacementLabel
        self.switcherTreatHiddenAppsLikeMinimized = switcherTreatHiddenAppsLikeMinimized
        self.switcherMinimizedPlacementNormal = switcherMinimizedPlacementNormal
        self.switcherMinimizedPlacementEnd = switcherMinimizedPlacementEnd
        self.switcherMinimizedPlacementHidden = switcherMinimizedPlacementHidden
        self.switcherShowFullscreenWindows = switcherShowFullscreenWindows
        self.switcherScreenPlacementLabel = switcherScreenPlacementLabel
        self.switcherScreenPlacementPointer = switcherScreenPlacementPointer
        self.switcherScreenPlacementMenuBar = switcherScreenPlacementMenuBar
        self.switcherScreenPlacementActiveWindow = switcherScreenPlacementActiveWindow
        self.switcherScreenPlacementCaption = switcherScreenPlacementCaption
        self.switcherCurrentDisplayOnly = switcherCurrentDisplayOnly
        self.switcherCurrentDisplayOnlyCaption = switcherCurrentDisplayOnlyCaption
        self.smoothScrollResponseLabel = smoothScrollResponseLabel
        self.smoothScrollCoastLabel = smoothScrollCoastLabel
        self.mouseAccelerationName = mouseAccelerationName
        self.mouseAccelerationCaption = mouseAccelerationCaption
        self.linearScrollName = linearScrollName
        self.linearScrollCaption = linearScrollCaption
        self.linearScrollLinesLabel = linearScrollLinesLabel
        self.scrollSpeedName = scrollSpeedName
        self.scrollSpeedCaption = scrollSpeedCaption
        self.scrollSpeedMultiplierLabel = scrollSpeedMultiplierLabel
        self.shelfClearOnClose = shelfClearOnClose
        self.shelfClearOnCloseCaption = shelfClearOnCloseCaption
        self.shelfShortcutFinderSelection = shelfShortcutFinderSelection
        self.shelfShortcutFinderSelectionCaption = shelfShortcutFinderSelectionCaption
        self.spacesOrderName = spacesOrderName
        self.spacesOrderCaption = spacesOrderCaption
        self.quitAppsName = quitAppsName
        self.quitAppsCaption = quitAppsCaption
    }
}

// MARK: - Português (Brasil)

extension Strings {
    static let ptBR = Strings(
        statusIdleTooltip: "Vorssaint: suspensão normal",
        statusActiveUntil: "Vorssaint: ativo até",
        statusActiveIndefinite: "Vorssaint: ativo indefinidamente",
        menuEnableAwake: "Ativar manter acordado",
        menuDisableAwake: "Desativar manter acordado",
        menuActivateFor: "Ativar por…",
        menuSettings: "Ajustes…",
        menuAbout: "Sobre o Vorssaint",
        menuQuit: "Sair do Vorssaint",
        menuHide: "Ocultar o Vorssaint",
        menuHideOthers: "Ocultar Outros",
        menuShowAll: "Mostrar Tudo",
        menuEdit: "Editar",
        menuUndo: "Desfazer",
        menuRedo: "Refazer",
        actionClear: "Limpar",
        actionRemove: "Remover",
        actionBack: "Voltar",
        actionSearch: "Buscar",
        actionMute: "Silenciar",
        actionUnmute: "Reativar som",
        actionPlay: "Reproduzir",
        actionPause: "Pausar",
        menuCut: "Recortar",
        menuCopy: "Copiar",
        menuPaste: "Colar",
        menuSelectAll: "Selecionar Tudo",
        menuWindow: "Janela",
        menuMinimize: "Minimizar",
        menuZoom: "Zoom",
        menuClose: "Fechar",

        minutes15: "15 minutos",
        minutes30: "30 minutos",
        hour1: "1 hora",
        hours2: "2 horas",
        hours4: "4 horas",
        hours8: "8 horas",
        indefinitely: "Indefinidamente",
        indefinite: "Indefinida",

        panelSettings: "Ajustes",
        panelQuit: "Sair",
        panelHotkeyHint: "Atalho alterna",

        keepAwakeTitle: "Manter acordado",
        keepAwakeEndsIn: "Termina em",
        keepAwakeUntilDisabled: "Ativo até você desativar",
        keepAwakeNormalRules: "O Mac segue as regras normais de energia",
        keepAwakeUntilLabel: "Até",
        keepAwakeUntilStart: "Iniciar",
        keepAwakeOptions: "Opções",
        keepAwakeMouseJiggle: "Mover cursor levemente",
        keepAwakeMouseJiggleCaption: "Durante uma sessão, move o cursor um pouco no intervalo escolhido.",
        keepAwakeMouseJiggleInterval: "Intervalo",
        keepAwakeActiveIconLabel: "Ícone ativo",
        keepAwakeActiveIconVorssaint: "Vorssaint",
        keepAwakeActiveIconCoffee: "Café",
        keepAwakeActiveIconEye: "Olho",
        keepAwakeActiveIconMoon: "Lua",
        keepAwakeActiveIconLight: "Lâmpada",
        keepAwakeIconTintLabel: "Cor do ícone ativo",
        keepAwakeIconTintOrange: "Laranja",
        keepAwakeIconTintGreen: "Verde",
        keepAwakeIconTintBlue: "Azul",
        keepAwakeIconTintPurple: "Roxo",
        keepAwakeIconTintPink: "Rosa",
        keepAwakeIconTintNone: "Sem cor",
        durationLabel: "Duração",
        clamshellTitle: "Continuar com a tampa fechada",
        clamshellOnCaption: "Suspensão totalmente desativada. Atenção à energia",
        clamshellNeedsSession: "Será aplicada sempre que “Manter acordado” estiver ativo",
        clamshellReady: "Pronto. Liga e desliga sem senha",
        clamshellNeedsPassword: "Pedirá a senha de administrador uma vez",

        systemSection: "Sistema",
        temperatures: "Temperaturas",
        cpuLabel: "CPU",
        gpuLabel: "GPU",
        batteryLabel: "Bateria",
        usageSection: "Uso de hardware",
        memorySection: "Memória",
        memoryPressure: "Pressão",
        memorySwapUsed: "Swap em uso",
        memoryCompressed: "Comprimida",
        memoryCachedFiles: "Arquivos em cache",
        pressureNormal: "Normal",
        pressureWarning: "Atenção",
        pressureCritical: "Crítico",
        monitorUnavailable: "Sensores indisponíveis neste Mac",
        energyAppsTitle: "Uso significativo de energia",
        energyAppsIdle: "Sem uso significativo de energia",

        notifySessionEndedTitle: "Sessão encerrada",
        notifySessionEndedBody: "O tempo acabou. O Mac voltará a suspender normalmente.",
        notifyBatteryTitle: "Vorssaint desativado",
        notifyBatteryBody: "Bateria baixa. A suspensão normal foi restaurada para proteger a carga.",
        adminPromptClamshellOn: "O Vorssaint precisa da sua senha para manter o Mac ativo com a tampa fechada.",
        adminPromptClamshellOff: "O Vorssaint precisa da sua senha para reativar a suspensão normal do Mac.",
        adminPromptRecover: "O Vorssaint foi encerrado com a suspensão do Mac desativada. Digite a senha para restaurar a suspensão normal.",
        adminPromptUpdate: "O Vorssaint precisa da sua senha para instalar a atualização.",
        adminPromptSudoersInstall: "O Vorssaint vai criar uma regra restrita (somente pmset disablesleep) para alternar a tampa fechada sem pedir senha. Esta é a única vez que a senha será necessária.",
        adminPromptSudoersRemove: "O Vorssaint vai remover a regra de tampa fechada sem senha.",

        settingsTitle: "Ajustes do Vorssaint",
        tabGeneral: "Geral",
        tabEnergy: "Energia",
        tabMouse: "Mouse e Trackpad",
        tabSwitcher: "Alternador",
        tabAdvanced: "Avançado",
        tabAbout: "Sobre",
        tabReleaseNotes: "Novidades",
        releaseNotesOnUpdateToggle: "Mostrar novidades depois de atualizar",
        minimalWindowPreviews: "Prévias minimalistas",
        minimalWindowPreviewsCaption: "Oculta títulos, botões e detalhes decorativos nas prévias do Dock e do alternador. A seleção continua visível.",
        previewSizeLabel: "Tamanho dos previews",
        previewSizeNormal: "Normal",
        previewSizeLarge: "Grande",
        previewSizeXLarge: "Extra grande",
        settingsGroupFeatures: "Recursos",
        advancedResetSection: "Permissões",
        advancedResetDescription: "Remove todas as permissões que você concedeu ao Vorssaint (Acessibilidade, Gravação de Tela, Acesso Total ao Disco e outras), o item de início e a regra de tampa fechada. Útil para começar do zero ou antes de desinstalar. O app continua instalado.",
        advancedClearButton: "Limpar todas as permissões",
        advancedCleared: "Permissões limpas.",
        advancedClearFailed: "Não foi possível remover algumas permissões ou a regra de tampa fechada. Tente de novo e permita o pedido de senha, se ele aparecer.",
        advancedClearConfirmTitle: "Limpar todas as permissões?",
        advancedClearConfirmBody: "Os recursos que dependem de permissão vão parar de funcionar até você conceder de novo. As suas configurações são mantidas.",
        advancedUninstallSection: "Desinstalar",
        advancedUninstallDescription: "Faz tudo acima e ainda apaga as preferências e move o Vorssaint para a Lixeira, sem deixar rastro no sistema. O app fecha ao final. Você pode reinstalar quando quiser.",
        advancedUninstallButton: "Desinstalar o Vorssaint completamente",
        advancedUninstallConfirmTitle: "Desinstalar o Vorssaint?",
        advancedUninstallConfirmBody: "O Vorssaint vai limpar as permissões, apagar as preferências e ir para a Lixeira, e então fechar. Esta ação não pode ser desfeita pelo app, mas ele fica na Lixeira até você esvaziá-la.",
        advancedUninstallFailedTitle: "A desinstalação parou",
        advancedUninstallFailedBody: "O Vorssaint não conseguiu restaurar uma configuração do sistema que ele mudou: repouso, velocidade das ventoinhas, aceleração do mouse ou ordem dos Espaços. Nada foi removido. Tente de novo e permita o pedido de senha, se ele aparecer.",

        launchAtLogin: "Iniciar junto com o Mac",
        languageLabel: "Idioma",
        menuBarSection: "Barra de menus",
        showCountdown: "Mostrar tempo restante ao lado do ícone",
        globalHotkeySection: "Atalho global",
        hotkeyToggle: "Ativar atalho para “Manter acordado”",
        hotkeyCaption: "Funciona em qualquer app, sem permissões extras.",

        sessionSection: "Sessão",
        defaultDurationLabel: "Duração padrão",
        keepAwakeAutoStart: "Manter acordado ao abrir o Vorssaint",
        keepAwakeAutoStartCaption: "Inicia uma sessão com a duração padrão.",
        batteryProtectionSection: "Proteção de bateria",
        batteryDisableBelow: "Desativar com bateria abaixo de",
        batteryNever: "Nunca",
        batteryProtectionCaption: "Evita que uma sessão esquecida drene a bateria do MacBook.",
        clamshellSection: "Tampa fechada",
        configuring: "Configurando…",
        sudoersFailed: "Não foi possível ativar a tampa fechada. Tente de novo.",
        clamshellExplanation: "“Continuar com a tampa fechada” desativa completamente a suspensão enquanto “Manter acordado” estiver ativo e é revertido automaticamente quando a sessão termina ou o app é encerrado. Prefira usá-lo conectado à energia.",
        dimScreenOnLidCloseTitle: "Escurecer a tela completamente",
        dimScreenOnLidCloseCaption: "Escurece a tela quando a tampa fecha e restaura o brilho quando ela abre.",

        scrollSection: "Rolagem",
        invertMouseScroll: "Inverter rolagem do mouse",
        invertMouseScrollCaption: "Inverte a direção da roda do mouse.",
        scrollTrackpadNote: "O trackpad não muda: continua com a rolagem natural do macOS.",
        scrollActiveNow: "Invertendo a rolagem do mouse agora",
        mouseNavigationActiveNow: "Botões laterais ativos agora",
        smoothScrollName: "Rolagem suave",
        smoothScrollCaption: "Transforma cada passo da rodinha do mouse em um deslize curto e macio. O trackpad não muda.",
        smoothScrollStepLabel: "Velocidade da rolagem",
        mouseNavigationSection: "Navegação",
        mouseNavigationEnable: "Usar botões laterais para voltar e avançar",
        mouseNavigationCaption: "Converte os botões Voltar e Avançar do mouse em comandos de navegação no Finder, navegadores e apps compatíveis.",
        middleClickSection: "Botão do meio no trackpad",
        middleClickEnable: "Clique com três dedos vira botão do meio",
        middleClickEnableCaption: "Pressionar o trackpad com três dedos funciona como o clique da rodinha do mouse: abre links em nova aba, fecha abas e tudo mais que o botão do meio faz.",
        middleClickDragConflict: "O arrastar com três dedos do macOS está ativado e usa três dedos, então clique com quatro dedos para o clique do meio. Para usar três, desative-o nos Ajustes do Sistema em Acessibilidade, Controle do Cursor, Opções do Trackpad.",
        middleClickNoTrackpad: "Não é possível ler os toques no trackpad. Conecte um trackpad compatível.",
        middleClickTapPicker: "Toque leve também clica",
        middleClickTapOff: "Desligado",
        middleClickTapThreeFingers: "3 dedos",
        middleClickTapFourFingers: "4 dedos",
        middleClickTapCaption: "Um toque leve com esse número de dedos, sem pressionar, também dispara o clique do meio. Deslizar nunca conta. Se o toque de três dedos do macOS estiver atribuído à Busca, desative-o para os dois não abrirem juntos.",
        quickToolsTab: "Painel rápido",
        quickToolShortcutToggle: "Atalho global",
        ocrName: "Copiar texto da tela",
        ocrCaption: "Selecione uma área da tela e o texto reconhecido é copiado, pronto para colar.",
        ocrCopied: "Texto copiado",
        copiedToClipboard: "Copiado para a área de transferência",
        ocrNoText: "Nenhum texto encontrado",
        qrScanName: "Escanear QR code",
        qrScanCaption: "Selecione uma área da tela. Se houver um QR code, o conteúdo aparece para copiar ou abrir o link.",
        qrScanNone: "Nenhum QR code encontrado",
        colorPickerName: "Conta-gotas de cor",
        colorPickerCaption: "Capture a cor de qualquer pixel da tela e copie no formato que preferir.",
        colorPickerFormatLabel: "Formato copiado",
        colorPickerBareHexToggle: "Copiar sem o prefixo #",
        colorPickerPickNow: "Capturar cor",
        micMuteName: "Silenciar microfone",
        micUnmuteName: "Reativar microfone",
        micMuteCaption: "Tenta acionar as chaves de silenciamento disponíveis e zerar o volume das entradas que permitem ajuste. Um aviso indica que algum microfone pode continuar captando. A Siri e alguns apps ainda podem ouvir você.",
        micMuteFollowCallAppsToggle: "Permitir que apps de chamada reativem o microfone",
        micMuteFollowCallAppsCaption: "Quando um app está gravando e o microfone em uso é reativado, o Vorssaint restaura todos os microfones que silenciou. Um ajuste automático de ganho também pode causar isso.",
        micMutedHUD: "Silenciamento ativado",
        micUnmutedHUD: "Silenciamento desativado",
        micMutePartialHUD: "Não foi possível confirmar o silenciamento em todos os microfones",
        micUnmutePartialHUD: "Não foi possível confirmar a restauração de todos os microfones",
        micRestoreExhaustedHUD: "Não foi possível confirmar a restauração automática. Confira se o microfone está mudo e ajuste o volume de entrada no mixer.",
        micManualRestore: "Não foi possível confirmar todos os ajustes do microfone. Confira o botão de mudo e o nível de entrada de cada canal. Se precisar, use o mixer ou os ajustes de Som.",
        micManualRestoreChecked: "Já conferi o microfone",
        micMuteMenuBarToggle: "Mostrar na barra de menus enquanto ativo",
        micMuteMenuBarCaption: "O microfone vermelho na barra de menus indica que o recurso está ativo. Isso não garante que todos os apps deixem de captar áudio.",
        pastePlainName: "Colar como texto puro",
        pastePlainCaption: "Cola o que foi copiado sem cores, fontes ou formatação. O conteúdo original continua no clipboard.",
        launcherName: "Painel rápido",
        launcherCaption: "Um painel flutuante com suas ferramentas favoritas, aberto por atalho de qualquer lugar.",
        launcherOpenNow: "Abrir painel rápido",
        launcherEditHint: "Use o botão de ajustes para escolher, ocultar e arrastar as ferramentas.",
        launcherEmptyState: "Todas as ferramentas estão ocultas. Use o botão de ajustes para trazê-las de volta.",
        launcherAddSection: "Adicionar de volta",
        launcherKeysHint: "Setas navegam, Enter abre, 1 a 9 abrem direto",

        switcherSection: "Alternador de janelas",
        switcherEnable: "Usar o alternador do Vorssaint",
        switcherEnableCaption: "Troque de app ou janela, inclusive janelas minimizadas e várias janelas do mesmo app.",
        switcherUsageHint: "Segure o atalho para navegar; solte para ativar a janela. Shift ou ← volta; W fecha a janela; Q encerra o app; Esc cancela.",
        switcherNoWindows: "Nenhuma janela aberta",
        switcherIconRowMode: "Mostrar %@ com ícones grandes",
        switcherIconRowModeCaption: "Mostra um ícone por app com os previews das janelas do app acima.",
        switcherSimpleModeCaption: "Mostra ícones de apps e títulos das janelas, sem previews nem captura da tela pelo alternador.",
        switcherShortcutHintApps: "Apps",
        switcherShortcutHintWindows: "Janelas",
        switcherWindowShortcutCaption: "Abre um seletor das janelas do app em primeiro plano. Com o seletor aberto, pula entre as janelas do app selecionado.",
        switcherTakeOverSystemShortcuts: "Substituir ⌘Tab e ⌘` do macOS",
        switcherTakeOverSystemShortcutsCaption: "Desativa os atalhos correspondentes de apps e janelas do macOS somente enquanto o alternador do Vorssaint estiver ativo. Todos os apps abertos continuam acessíveis.",
        switcherAppearanceDelay: "Atraso de exibição",
        switcherAppearanceDelayCaption: "Quanto tempo o atalho precisa ficar pressionado antes de o alternador aparecer.",
        switcherMaxColumns: "Máximo de colunas",
        switcherMaxColumnsCaption: "Quebra para mais linhas depois desse número de itens. Útil em monitores ultrawide.",
        switcherMaxColumnsAuto: "Automático",
        switcherInstantSelection: "Seleção instantânea",
        switcherInstantSelectionCaption: "Move o destaque e a rolagem imediatamente ao navegar por apps e janelas.",
        switcherIgnoreHoverSelection: "Ignorar seleção ao passar o cursor",
        switcherIgnoreHoverSelectionCaption: "Mover o ponteiro sobre apps e janelas deixa o destaque onde está. Clicar ainda abre um.",
        switcherMergeTabs: "Mostrar uma entrada por app",
        switcherMergeTabsCaption: "Junta todas as janelas de um app em uma só entrada no alternador, em vez de uma por janela.",
        switcherWindowlessApps: "Apps sem janela aberta",
        switcherWindowlessAppsCaption: "Escolhe quais apps que estão abertos sem nenhuma janela aparecem no alternador.",
        switcherWindowlessAppsOff: "Não mostrar",
        switcherWindowlessAppsFinder: "Só o Finder",
        switcherWindowlessAppsAll: "Todos os apps",
        switcherWindowlessAppsLockedFormat: "Todos os apps abertos continuam acessíveis enquanto “%@” estiver ativado. Desative para escolher.",
        switcherNoOpenWindow: "Sem janela aberta",
        switcherOtherDesktop: "Outra Mesa",
        dockPreviewName: "Dock Preview",
        dockPreviewEnable: "Pré-visualizar janelas no Dock",
        dockPreviewEnableCaption: "Passe o mouse em um app aberto no Dock para ver suas janelas e clique na que quiser abrir.",
        dockPreviewCurrentSpaceOnlyCaption: "Quando desligado, mostra janelas de todas as mesas. Escolher uma janela em outra mesa leva você até ela.",
        dockPreviewBackgroundOpacity: "Fundo do painel",
        dockPreviewBackgroundOpacityCaption: "Diminua para ver mais do que está atrás do painel.",
        dockPreviewBackgroundOpacityGlassCaption: "Com o Liquid Glass ligado, a transparência do painel é definida em Ajustes do Sistema > Aparência.",
        dockPreviewOpenDelay: "Atraso de abertura",
        dockPreviewOpenDelayCaption: "Quanto tempo o ponteiro precisa ficar sobre um ícone antes de o painel abrir.",
        dockPreviewQuitAppOnClose: "Encerrar o app com o botão ×",
        dockPreviewQuitAppOnCloseCaption: "No Dock Preview, × encerra o app inteiro em vez de fechar apenas aquela janela.",
        dockPreviewKeepDockVisible: "Manter Dock visível (experimental)",
        dockPreviewKeepDockVisibleCaption: "Suspende o ocultamento automático enquanto o preview está aberto e restaura ao sair. Pode reajustar janelas. Se o app for interrompido, reabra-o para restaurar o Dock.",
        dockPreviewOrderByCreation: "Ordenar janelas por criação",
        dockPreviewOrderByCreationCaption: "Mostra primeiro as janelas mais antigas em vez das usadas mais recentemente.",
        dockClickMinimize: "Clicar no Dock minimiza",
        dockClickMinimizeCaption: "As janelas do app ativo são minimizadas ao clicar no ícone dele no Dock. Clique de novo para trazê-las de volta.",
        dockClickCycleWindows: "Clicar no Dock alterna janelas",
        dockClickCycleWindowsCaption: "Clique no ícone do Dock do app ativo para alternar entre suas janelas, como ⌘`.",
        dockPreviewActiveNow: "Ativo no Dock",
        dockPreviewDockUnavailable: "Não foi possível ler os itens do Dock.",
        dockPreviewAutohideBeta: "Beta. Você pode encontrar alguns bugs.",
        dockPreviewOpenWindow: "Abrir janela",
        dockPreviewCloseWindow: "Fechar janela",
        dockPreviewMinimizeWindow: "Minimizar janela",
        dockPreviewRestoreWindow: "Restaurar janela",
        dockPreviewPinPanel: "Fixar prévia",
        dockPreviewUnpinPanel: "Desfixar prévia",
        dockPreviewPinned: "Fixado",
        dockPreviewClosePanel: "Fechar prévia",
        dockPreviewPreviousWindow: "Janela anterior",
        dockPreviewNextWindow: "Próxima janela",

        cutPasteName: "Recortar e colar",
        cutPasteEnable: "Recortar e colar arquivos no Finder",
        cutPasteEnableCaption: "Use ⌘X para recortar e ⌘V para mover arquivos e pastas no Finder.",
        cutPasteShowHUD: "Mostrar painel flutuante",
        cutPasteShowHUDCaption: "Exibe um indicador com os arquivos recortados enquanto o Finder estiver ativo.",
        cutPasteHowTitle: "Como usar",
        cutPasteStep1: "Selecione itens no Finder e pressione ⌘X para recortá-los.",
        cutPasteStep2: "Abra a pasta de destino e pressione ⌘V para movê-los para lá.",
        cutPasteTextNote: "Em campos de texto (como ao renomear), ⌘X e ⌘V continuam funcionando normalmente.",
        cutPasteActiveNow: "Pronto para recortar no Finder",
        cutPasteAutomationNote: "Na primeira vez, o macOS pede permissão para controlar o Finder.",
        cutReadyTitle: "Recortado",
        cutReadyHint: "na pasta de destino para mover",
        cutCancel: "Cancelar recorte",
        cutDoneTitle: "Movido!",
        cutMovedSingular: "1 item movido",
        cutMovedPluralFormat: "%d itens movidos",
        cutSomeFailed: "Alguns itens não puderam ser movidos",
        cutMovingTitle: "Movendo…",
        cutMovingCountFormat: "%d de %d",

        autoQuitName: "Encerrar ao fechar",
        autoQuitEnable: "Encerrar o app ao fechar a última janela",
        autoQuitEnableCaption: "Fechar a última janela de um app também o encerra.",
        autoQuitActiveNow: "Ativo agora",
        autoQuitHowTitle: "Como funciona",
        autoQuitStep1: "Feche a última janela de um app (⌘W ou o botão vermelho).",
        autoQuitStep2: "O app é encerrado sozinho. Diálogos de “salvar?” continuam aparecendo.",
        autoQuitPredictableNote: "Apps que ainda não abriram uma janela continuam abertos. Apps da barra de menus continuam abertos, a menos que você autorize seu encerramento.",
        autoQuitOngoingWorkNote: "Alguns apps fecham a última janela e continuam trabalhando, como um gravador de tela depois que a captura começa. Esses também são encerrados, a menos que estejam na lista de exceções.",
        autoQuitExceptionsTitle: "Exceções",
        autoQuitExceptionsCaption: "Apps nesta lista continuam abertos mesmo sem nenhuma janela.",
        autoQuitExceptionsEmpty: "Nenhuma exceção",
        autoQuitAddApp: "Adicionar app…",

        uninstallerName: "Desinstalador",
        uninstallerEnableCaption: "Remove um app junto com os caches, preferências, logs e resíduos que ele deixa para trás.",
        uninstallerStep1: "Arraste um app para os Ajustes ou escolha um da lista.",
        uninstallerStep2: "Revise os arquivos encontrados e quanto espaço ocupam.",
        uninstallerStep3: "Mova o que quiser para a Lixeira. Nada é apagado de forma definitiva.",
        uninstallerMenuItem: "Desinstalar um app…",
        uninstallerDropTitle: "Arraste um app aqui",
        uninstallerDropSubtitle: "ou escolha um para analisar",
        uninstallerChoose: "Escolher app…",
        uninstallerPickerTitle: "Escolher app",
        uninstallerPickerSearch: "Buscar apps",
        uninstallerLastUsedFormat: "Último uso: %@",
        uninstallerNeverUsed: "Nenhum uso recente registrado",
        uninstallerSortName: "Nome",
        uninstallerSortSize: "Tamanho",
        uninstallerSizeUnavailable: "Tamanho indisponível",
        uninstallerSortLastUsed: "Último uso",
        uninstallerPickerEmpty: "Nenhum app encontrado",
        uninstallerEmptyNote: "Nada é removido sem a sua confirmação.",
        uninstallerFDANote: "Conceda Acesso Total ao Disco para uma análise mais completa.",
        uninstallerFDAGrant: "Conceder acesso…",
        uninstallerFDAHint: "Ative o Vorssaint na lista. Se ele não aparecer, clique no + e escolha o Vorssaint em Aplicativos. O acesso só vale depois de reabrir o app.",
        uninstallerFDARelaunch: "Reabrir agora",
        uninstallerScanning: "Analisando arquivos…",
        uninstallerRemoving: "Movendo para a Lixeira…",
        uninstallerFoundTitle: "encontrado",
        uninstallerSelectedFormat: "%d de %d selecionados",
        uninstallerSelectAll: "Selecionar tudo",
        uninstallerRemove: "Mover para a Lixeira",
        uninstallerCancel: "Cancelar",
        uninstallerConfirmationExpired: "Esta confirmação não é mais válida. Revise os itens atuais e confirme de novo.",
        uninstallerDoneTitle: "Pronto!",
        uninstallerFreedFormat: "%@ removidos",
        uninstallerSomeFailed: "Alguns itens não puderam ser movidos para a Lixeira.",
        uninstallerFailedNeedsFDA: "Os dados de apps em área restrita só podem ser movidos com Acesso Total ao Disco. A senha de administrador não substitui essa permissão.",
        uninstallerFailedMoreFormat: "e mais %d",
        uninstallerAnother: "Desinstalar outro",
        uninstallerCatApp: "Aplicativo",
        uninstallerCatSupport: "Suporte",
        uninstallerCatCaches: "Caches",
        uninstallerCatPreferences: "Preferências",
        uninstallerCatContainers: "Contêineres",
        uninstallerCatLogs: "Logs",
        uninstallerCatState: "Estado salvo",
        uninstallerCatOther: "Outros",
        uninstallerCommandBarBrowseTitle: "Desinstalar aplicativo",
        uninstallerCommandBarToggle: "Mostrar na Barra de Comandos",
        uninstallerCommandBarCaption: "Permite escolher e desinstalar aplicativos pela Barra de Comandos.",
        uninstallerWatchTrashToggle: "Oferecer limpeza ao mover um app para o Lixo",
        uninstallerWatchTrashCaption: "Abre o Desinstalador quando você apaga um app no Finder. Requer Acesso Total ao Disco.",
        uninstallerConfirmTrashCleanup: "Se você moveu este app para o Lixo para desinstalá-lo, confirme para mover também os dados selecionados. Se o app estiver sendo atualizado, cancele para manter seus dados.",
        uninstallerTrashUnavailable: "Só é possível limpar dados do Lixo após mover a última cópia do app da pasta Aplicativos. Se ele ainda estiver instalado ou em atualização, seus dados serão mantidos.",
        uninstallerCommandBarFinderTitle: "Desinstalar aplicativo selecionado no Finder",
        uninstallerSelectionUnavailable: "Selecione um aplicativo que possa ser removido no Finder ou escolha outro na lista.",
        uninstallerRefusedNotApp: "Só é possível desinstalar apps.",
        uninstallerRefusedSystemFormat: "%@ não pode ser desinstalado porque faz parte do macOS.",
        uninstallerRefusedSharedFormat: "%@ não pode ser desinstalado aqui porque compartilha arquivos com o macOS ou com outros apps.",
        uninstallerRefusedNestedFormat: "%@ não pode ser desinstalado sozinho porque faz parte de outro app.",
        uninstallerRefusedSelfFormat: "O Vorssaint não pode se desinstalar por aqui. Use Ajustes › %@.",
        uninstallerRefusedLinkFormat: "%@ não pode ser desinstalado porque é um link para um app guardado em outro lugar.",
        uninstallerRefusedUnidentifiedFormat: "%@ não pode ser desinstalado porque não foi possível identificá-lo como app.",
        uninstallerPickerHiddenNote: "Apps que fazem parte do macOS ou são da Apple não aparecem na lista.",

        urlCleanerName: "Limpar URL",
        urlCleanerEnable: "Limpar URLs ao copiar",
        urlCleanerEnableCaption: "Remove os parâmetros de rastreamento de um link assim que ele chega à área de transferência.",
        urlCleanerActiveNow: "Ativo agora",
        urlCleanerManualTitle: "Limpar agora",
        urlCleanerInputPlaceholder: "Cole uma URL",
        urlCleanerOutputPlaceholder: "A URL limpa aparece aqui",
        urlCleanerPasteButton: "Colar",
        urlCleanerCopyButton: "Copiar",
        urlCleanerClearButton: "Limpar campo",
        urlCleanerNoURL: "Cole uma URL válida.",
        urlCleanerNoChange: "Nada para limpar.",
        urlCleanerCleaned: "URL limpa.",
        urlCleanerCopied: "Copiado.",
        urlCleanerLocalNote: "Local. Sem rede.",

        homebrewName: "Homebrew",
        homebrewEnableCaption: "Pesquise, instale e remova fórmulas e casks.",
        homebrewMissingTitle: "Homebrew não encontrado",
        homebrewMissingBody: "O Vorssaint pode abrir o instalador oficial do Homebrew no seu terminal. Ele mostra os passos e pede sua senha se precisar.",
        homebrewInstallHomebrew: "Instalar Homebrew",
        homebrewInstallHomebrewCaption: "Depois que o instalador terminar, volte aqui e clique em Atualizar.",
        homebrewInstallHomebrewOpened: "Instalador aberto no seu terminal.",
        homebrewShellSetupTitle: "Finalizar configuração do terminal",
        homebrewShellSetupBody: "O Homebrew está instalado, mas o seu terminal ainda pode não encontrar o comando brew. O Vorssaint pode abrir o comando de configuração no seu terminal.",
        homebrewShellSetupButton: "Configurar terminal",
        homebrewShellSetupOpened: "Comando aberto no seu terminal. Depois volte aqui e clique em Atualizar.",
        homebrewRefresh: "Atualizar",
        homebrewCheckPackages: "Verificar pacotes",
        homebrewTrustTitle: "Tap ainda não confiável",
        homebrewTrustCaption: "O Homebrew agora pede sua confirmação antes de usar taps de terceiros. Confie em %@ para continuar.",
        homebrewTrustButton: "Confiar e continuar",
        homebrewSearchPlaceholder: "Pesquisar pacotes",
        homebrewKeyboardHint: "Espaço ou Enter fecham o painel do macOS. Use o botão de busca.",
        homebrewSearchButton: "Pesquisar",
        homebrewSearchResults: "Resultados",
        homebrewInstalled: "Instalados",
        homebrewAll: "Todos",
        homebrewFormulas: "Fórmulas",
        homebrewCasks: "Casks",
        homebrewNoPackages: "Nenhum pacote encontrado",
        homebrewDependencies: "Dependências",
        homebrewGroupDependencies: "Agrupar dependências",
        homebrewOrphans: "Não são mais necessárias",
        homebrewOrphansNote: "Instaladas como dependências, mas nenhum pacote instalado precisa mais delas.",
        homebrewDependencyUpdatesFormat: "Atualizações de dependências: %d",
        homebrewNoSelection: "Selecione um pacote instalado ou pesquise um novo.",
        homebrewDetailsTitle: "Detalhes do pacote",
        homebrewInstall: "Instalar",
        homebrewUninstall: "Desinstalar",
        homebrewUpgrade: "Atualizar",
        homebrewUpgradeAll: "Atualizar tudo",
        homebrewUpdateHomebrew: "Atualizar Homebrew",
        homebrewAllPackages: "pacotes",
        homebrewOpenTerminal: "Abrir terminal",
        homebrewCancelOperation: "Cancelar",
        homebrewClearLog: "Limpar log",
        homebrewLastLogView: "Ver o último log",
        homebrewLastLogHide: "Ocultar o último log",
        homebrewLogTitle: "Log",
        homebrewVersion: "Versão",
        homebrewDescription: "Tipo",
        homebrewHomepage: "Abrir site",
        homebrewPopularity: "Popularidade",
        homebrewPopularityFormat: "%@ instalações em %@ dias",
        homebrewInstalledBadge: "Instalado",
        homebrewNotInstalledBadge: "Não instalado",
        homebrewUpdates: "Atualizações",
        homebrewUpdateAvailableBadge: "Atualização disponível",
        homebrewLatestVersion: "Mais recente",
        homebrewConfirmInstallTitle: "Instalar pelo Homebrew?",
        homebrewConfirmInstallBodyFormat: "O Homebrew vai baixar e instalar %@. Dependências também podem ser instaladas.",
        homebrewConfirmUninstallTitle: "Desinstalar pelo Homebrew?",
        homebrewConfirmUninstallBodyFormat: "O Homebrew vai desinstalar %@. Arquivos de configuração podem permanecer no sistema.",
        homebrewConfirmUpgradeTitle: "Atualizar pelo Homebrew?",
        homebrewConfirmUpgradeBodyFormat: "O Homebrew vai baixar e aplicar a versão mais recente de %@. Dependências também podem ser atualizadas.",
        homebrewConfirmUpgradeAllTitle: "Atualizar todos pelo Homebrew?",
        homebrewConfirmUpgradeAllBody: "O Homebrew vai baixar e aplicar as versões mais recentes dos pacotes com atualização disponível. Dependências também podem ser atualizadas.",
        homebrewConfirmUpdateHomebrewTitle: "Atualizar Homebrew?",
        homebrewConfirmUpdateHomebrewBody: "O Homebrew vai buscar as informações mais recentes e depois recarregar seus pacotes.",
        homebrewTerminalFallback: "Esta operação precisa do seu terminal para pedir a senha de administrador. O Vorssaint não captura senhas.",
        homebrewLoading: "Carregando…",
        homebrewSearchEmpty: "Nenhum resultado",
        homebrewOperationInstallFormat: "Instalando %@",
        homebrewOperationUninstallFormat: "Desinstalando %@",
        homebrewOperationUpgradeFormat: "Atualizando %@",
        homebrewOperationUpgradeAll: "Atualizando pacotes",
        homebrewOperationUpdateHomebrew: "Atualizando Homebrew",
        homebrewOperationInstalledFormat: "%@ instalado.",
        homebrewOperationUninstalledFormat: "%@ desinstalado.",
        homebrewOperationUpgradedFormat: "%@ atualizado.",
        homebrewOperationUpgradedAll: "Pacotes atualizados.",
        homebrewOperationUpdatedHomebrew: "Homebrew atualizado.",
        homebrewOperationFailedFormat: "Não foi possível concluir %@.",
        homebrewOperationCancelled: "Operação cancelada.",
        homebrewOperationPreparing: "Preparando…",
        homebrewOperationDownloading: "Baixando arquivos…",
        homebrewOperationInstalling: "Instalando arquivos…",
        homebrewOperationUninstalling: "Removendo arquivos…",
        homebrewOperationUpgrading: "Atualizando arquivos…",
        homebrewOperationFinalizing: "Finalizando…",
        homebrewOperationRefreshing: "Atualizando lista…",
        homebrewOperationTerminal: "Continue no seu terminal.",
        homebrewOperationElapsedFormat: "%@ decorridos",
        homebrewOperationShowDetails: "Mostrar detalhes",
        homebrewOperationHideDetails: "Ocultar detalhes",
        homebrewOperationTechnicalLog: "Detalhes técnicos",
        homebrewOperationProgressUnknown: "O Homebrew ainda não informou uma porcentagem.",

        mediaName: "Media",
        mediaEnableCaption: "Comprima vídeos, converta e processe imagens, crie GIFs e extraia texto localmente.",
        mediaLocalNote: "Local. Sem rede.",
        mediaToolVideo: "Vídeo",
        mediaToolGIF: "GIF",
        mediaToolImage: "Imagem",
        mediaToolText: "Texto",
        mediaSelectFile: "Escolher arquivo",
        mediaDropHint: "Arraste um arquivo aqui ou clique para escolher.",
        mediaOutput: "Saída",
        mediaOutputAutomatic: "Automática",
        mediaChooseOutput: "Destino",
        mediaStartVideo: "Comprimir vídeo",
        mediaStartGIF: "Criar GIF",
        mediaStartImage: "Processar imagem",
        mediaStartConvertPDF: "Converter em PDF",
        mediaStartText: "Extrair texto",
        mediaCancel: "Cancelar",
        mediaStartTime: "Início",
        mediaEndTime: "Fim",
        mediaQuality: "Compressão",
        mediaCompressionLow: "Baixa",
        mediaCompressionMedium: "Média",
        mediaCompressionHigh: "Alta",
        mediaCompressionLowDescription: "Alta qualidade, arquivo grande",
        mediaCompressionMediumDescription: "Equilíbrio entre qualidade e tamanho do arquivo",
        mediaCompressionHighDescription: "Baixa qualidade, arquivo pequeno",
        mediaMaxSize: "Tamanho",
        mediaSizingResolution: "Resolução",
        mediaSizingFileSize: "Tamanho do arquivo",
        mediaTargetSize: "Tamanho alvo",
        mediaTargetSizeHint: "A resolução se ajusta para ficar abaixo do limite.",
        mediaErrorTargetTooSmall: "Tamanho alvo pequeno demais para este clipe. Encurte-o ou aumente o limite.",
        mediaMegabytesSuffix: " MB",
        mediaWidth: "Largura",
        mediaFPS: "FPS",
        mediaKeepAudio: "Manter áudio",
        mediaCodec: "Codec",
        mediaFormat: "Formato",
        mediaStripMetadata: "Remover metadados",
        mediaLoopGIF: "Repetir GIF",
        mediaOCRMode: "OCR",
        mediaOCRAccurate: "Preciso",
        mediaOCRFast: "Rápido",
        mediaLanguageCorrection: "Correção de idioma",
        mediaTextOutputNote: "O texto extraído pode ser copiado e salvo em TXT.",
        mediaRunning: "Processando",
        mediaCompleted: "Concluído",
        mediaCancelled: "Cancelado.",
        mediaOpenInFinder: "Mostrar",
        mediaCopyText: "Copiar texto",
        mediaRunAgain: "Rodar de novo",
        mediaEmptyText: "Nenhum texto encontrado.",
        mediaResultSavedFormat: "Salvo como %@",
        mediaResultSizeFormat: "%@ para %@",
        mediaResultGrewCaption: "O arquivo convertido ficou maior que o original.",
        mediaErrorNoFile: "Escolha um arquivo primeiro.",
        mediaErrorNoVideo: "Este arquivo não tem trilha de vídeo.",
        mediaErrorSameOutput: "Escolha um destino diferente do arquivo original.",
        mediaErrorUnsupported: "Formato não suportado pelo macOS.",

        shelfName: "Área temporária",
        shelfEnable: "Área temporária para arrastar arquivos",
        shelfEnableCaption: "Um espaço flutuante para juntar arquivos, imagens e textos e arrastá-los depois para qualquer app.",
        shelfHowTitle: "Como usar",
        shelfStep1: "Abra a área com o atalho ou sacudindo o mouse durante um arraste.",
        shelfStep2: "Solte arquivos, imagens, links ou texto sobre ela para guardá-los.",
        shelfStep3: "Arraste cada item de volta para qualquer app quando precisar.",
        shelfShakeToggle: "Abrir sacudindo o mouse durante o arraste",
        shelfShakeCaption: "Sacuda o ponteiro rapidamente segurando um item para chamar a área perto do cursor.",
        shelfShiftToggle: "Abrir apertando Shift durante o arraste",
        shelfShiftCaption: "Aperte Shift segurando um item para chamar a área perto do cursor.",
        shelfDropZoneToggle: "Guardar arquivos na barra de menus ao arrastar",
        shelfDropZoneCaption: "Ao arrastar um arquivo, a área aparece embaixo do ícone na barra de menus. O que você soltar fica guardado ali, num botão que você encolhe e abre com um clique e que some quando a área fica vazia.",
        shelfDropZoneCaptionTopCenter: "Ao arrastar um arquivo, a área aparece como um selo no topo, no centro da tela. O que você soltar fica guardado ali, num selo que você abre com um clique e que some quando a área fica vazia.",
        shelfDropZoneLabel: "Solte aqui",
        shelfDockPlacement: "Posição",
        shelfDockMenuBar: "Embaixo do ícone da barra de menus",
        shelfDockTopCenter: "No topo, no centro da tela",
        shelfDockIslandNote: "Enquanto a Dynamic Island está ligada, o centro do topo é dela.",
        shelfCollapse: "Encolher",
        shelfBehaviorTitle: "Depois de usar",
        shelfCloseAfterDrop: "Fechar depois de soltar em outro app",
        shelfCloseAfterDropCaption: "Fecha a área quando o destino aceita os itens. O alfinete no painel a mantém aberta.",
        shelfRemoveAfterDrop: "Remover itens depois de soltar",
        shelfRemoveAfterDropCaption: "Itens aceitos por outro app saem da área. Desative para manter uma cópia nela. Itens fixados sempre ficam.",
        shelfExclusionsTitle: "Exceções automáticas",
        shelfExclusionsEmpty: "Nenhum app adicionado.",
        shelfExclusionsCaption: "Sacudir e a área da barra de menus não abrem durante arrastes iniciados nesses apps. O atalho e Abrir agora continuam funcionando.",
        shelfPin: "Manter aberta",
        shelfUnpin: "Deixar fechar após o uso",
        extraBrightnessName: "Brilho extra",
        extraBrightnessCaption: "Usa a reserva HDR da tela para passar do brilho máximo. Consome mais bateria e o Mac pode esquentar.",
        extraBrightnessLevelLabel: "Intensidade",
        extraBrightnessUnsupported: "Disponível apenas em telas XDR, como as dos MacBook Pro de 14 e 16 polegadas.",
        shelfHotkeyLabel: "Atalho",
        shelfOpenNow: "Abrir agora",
        shelfNoPermission: "Não requer nenhuma permissão.",
        shelfMenuItem: "Abrir área temporária",
        shelfTitle: "Área temporária",
        shelfEmpty: "Arraste itens aqui",
        shelfClearAll: "Limpar tudo",
        shelfRemoveSelected: "Remover selecionados",
        shelfSelectedFormat: "%d selecionados",
        shelfHint: "Clique para selecionar. Arraste para usar ou clique com o botão direito para mais ações.",
        shelfItemImage: "Imagem",
        shelfTooltipItemsFormat: "%d itens",
        shelfTooltipItemsFew: "%d itens",
        shelfTooltipImageSingular: "%d imagem",
        shelfTooltipImageFew: "%d imagens",
        shelfTooltipImagePlural: "%d imagens",
        shelfTooltipFileSingular: "%d arquivo",
        shelfTooltipFileFew: "%d arquivos",
        shelfTooltipFilePlural: "%d arquivos",
        shelfTooltipNoteSingular: "%d nota",
        shelfTooltipNoteFew: "%d notas",
        shelfTooltipNotePlural: "%d notas",
        shelfTooltipLinkSingular: "%d link",
        shelfTooltipLinkFew: "%d links",
        shelfTooltipLinkPlural: "%d links",
        shelfActionOpen: "Abrir",
        shelfActionOpenWith: "Abrir com",
        shelfActionShare: "Compartilhar",
        shelfActionPin: "Fixar",
        shelfActionUnpin: "Desafixar",

        breakdownMeasuring: "Medindo…",

        mixerSection: "Mixer de volume",
        mixerEmpty: "Apps que usam áudio aparecem aqui",
        mixerUnavailable: "Disponível a partir do macOS 14.4",
        mixerPermissionBody: "Para ajustar o volume por app, permita “Gravação de Tela e Áudio do Sistema” nos Ajustes do Sistema. O áudio nunca é gravado.",
        mixerResetTooltip: "Voltar para 100%",
        mixerOutputDefault: "Padrão",
        mixerOutputCurrent: "atual",
        mixerOutputUnavailable: "Saída indisponível",
        mixerOutputFallback: "Usando o padrão até esse dispositivo voltar.",
        mixerBypassedCaption: "Este app controla o próprio áudio.",
        mixerOtherAudioName: "Outros / Áudio do sistema",
        mixerOutputTooltip: "Escolher saída",
        mixerAirPlayChooseSpeaker: "Escolher alto-falante AirPlay…",
        mixerSystemOutputTitle: "Saída",
        mixerSystemOutputNoDevices: "Nenhuma saída encontrada",
        mixerSystemOutputTooltip: "Escolher saída do sistema",
        mixerSystemOutputErrorFormat: "Não foi possível trocar: %@",
        mixerLowerOnHeadphonesDisconnect: "Baixar volume ao desconectar fones",
        mixerLowerOnHeadphonesDisconnectCaption: "Ajusta a saída quando fones com fio ou Bluetooth desconectam.",
        mixerHeadphonesDisconnectVolume: "Volume ao desconectar",
        preciseVolumeRollerEnable: "Volume mais preciso no controle",
        preciseVolumeRollerCaption: "Transforma roletes e teclas de volume em passos menores.",
        preciseVolumeRollerTapFailed: "Não foi possível ouvir as teclas de volume.",
        soundOutputSwitcherTitle: "Alternador de saída",
        soundOutputSwitcherEnable: "Alternar saídas por atalho",
        soundOutputSwitcherCaption: "Escolha as saídas e use o atalho para passar para a próxima disponível.",
        soundOutputSwitcherDevices: "Saídas no ciclo",
        soundOutputSwitcherNoAvailableSelection: "Selecione pelo menos uma saída disponível.",
        mixerInputTitle: "Microfone",
        mixerInputNoDevices: "Nenhum microfone encontrado",
        mixerInputUnavailable: "Microfone indisponível",
        mixerInputFallback: "Usando o padrão até esse microfone voltar.",
        mixerInputTooltip: "Escolher microfone",
        mixerInputErrorFormat: "Não foi possível trocar: %@",
        mixerVisibleApps: "Apps na lista",
        mixerAllShown: "Todos",
        mixerHiddenCountLabel: "Escondidos",
        mixerHideFromList: "Esconder da lista",
        audioPrioritySection: "Prioridade dos dispositivos de áudio",
        audioPriorityOutputEnable: "Trocar automaticamente para a saída de áudio com maior prioridade",
        audioPriorityInputEnable: "Trocar automaticamente para o microfone de maior prioridade",
        audioPriorityOutputList: "Prioridade das saídas de áudio",
        audioPriorityInputList: "Prioridade dos microfones",
        audioPriorityMoveUp: "Mover para cima",
        audioPriorityMoveDown: "Mover para baixo",
        audioPriorityUnavailable: "Indisponível",
        audioPriorityRemove: "Remover",
        audioPriorityCurrent: "Em uso",
        audioPriorityCaption: "Os dispositivos são selecionados por ordem de prioridade. Quando um dispositivo de maior prioridade é conectado, ele passa a ser usado. Quando o dispositivo ativo é desconectado, o próximo disponível é selecionado.",

        updatesSection: "Atualizações",
        autoCheckToggle: "Procurar atualizações automaticamente",
        includeBetaUpdatesToggle: "Receber atualizações beta",
        includeBetaUpdatesCaption: "Versões beta incluem novidades em desenvolvimento e podem apresentar instabilidades ou comportamentos incompletos.",
        betaBadgeLabel: "Beta",
        checkNowButton: "Procurar agora",
        updateChecking: "Procurando…",
        updateUpToDate: "Você está na versão mais recente.",
        updateAvailablePrefix: "Atualização disponível:",
        updateInstallButton: "Baixar e instalar",
        updateDownloading: "Baixando atualização…",
        updateInstalling: "Instalando e reiniciando…",
        updateFailedPrefix: "Não foi possível verificar:",
        updateLastChecked: "Última verificação:",
        updateNotifyTitle: "Atualização do Vorssaint",
        updateInstallFailedBody: "A atualização foi baixada, mas não pôde ser aplicada. Baixe a versão mais recente na página de releases do GitHub e arraste o app por cima do atual.",
        updateNeedsApplicationsTitle: "Mova o Vorssaint para Aplicativos",
        updateNeedsApplicationsBody: "O app está rodando de um lugar que não dá para atualizar, como a imagem de disco ou uma área temporária do sistema. Arraste o Vorssaint para a pasta Aplicativos, abra de lá e tente de novo.",
        menuCheckUpdates: "Procurar atualizações…",

        permissionRequired: "Permissão necessária",
        permissionAccessibility: "Acessibilidade",
        permissionScreenRecording: "Gravação de Tela",
        permissionGranted: "Concedida",
        permissionMissing: "Não concedida",
        permissionOpenSettings: "Abrir Ajustes do Sistema…",
        permissionRequest: "Conceder acesso",
        permissionRestartNote: "O macOS pode pedir para reabrir o app depois de conceder.",
        secureInputTitle: "A entrada segura está ativa",
        secureInputHeldFormat: "%@ era o app em primeiro plano quando ela foi ligada e pode estar mantendo-a ativa, então o Vorssaint não consegue digitar por você. Saia do campo de senha do app, ou encerre-o, para liberá-la.",
        secureInputUnattributed: "Não é possível dizer qual app a está mantendo ativa, então o Vorssaint não consegue digitar por você. Saia de qualquer campo de senha aberto, ou encerre a sessão e entre novamente, para limpá-la.",
        secureInputUnidentified: "Não foi possível identificar o app que a está mantendo ativa, então o Vorssaint não consegue digitar por você.",
        secureInputRevealFormat: "Mostrar %@",
        secureInputSwitcherHeldFormat: "%@ era o app em primeiro plano quando ela foi ligada e pode estar mantendo-a ativa. Até ela ser desativada, o macOS esconde do alternador as teclas que você pressiona e o ⌘Tab abre o alternador do macOS. Saia do campo de senha do app, ou encerre-o, para liberá-la.",
        secureInputSwitcherUnattributed: "Não é possível dizer qual app a está mantendo ativa. Até ela ser desativada, o macOS esconde do alternador as teclas que você pressiona e o ⌘Tab abre o alternador do macOS. Saia de qualquer campo de senha aberto, ou encerre a sessão e entre novamente, para limpá-la.",
        secureInputSwitcherUnidentified: "Não foi possível identificar o app que a está mantendo ativa. Até ela ser desativada, o macOS esconde do alternador as teclas que você pressiona e o ⌘Tab abre o alternador do macOS.",

        aboutDescription: "Central de utilidades para o seu Mac.\nEnergia, monitor do sistema, rolagem e alternador de janelas, direto na barra de menus.",
        versionPrefix: "Versão",
        reviewIntro: "Rever introdução",
        reviewHighlights: "Rever novidades",
        viewOnGitHub: "Ver no GitHub",

        obContinue: "Continuar",
        obBack: "Voltar",
        obSkipStep: "Pular esta etapa",
        obStart: "Abrir o Vorssaint",
        obStepWelcomeTitle: "Bem-vindo ao Vorssaint",
        obStepWelcomeBody: "Um utilitário discreto na barra de menus que deixa o macOS mais prático no dia a dia.",
        obWelcomeBullet1Title: "Energia sob controle",
        obWelcomeBullet1Body: "Mantenha o Mac acordado por quanto tempo quiser, até com a tampa fechada.",
        obWelcomeBullet2Title: "Visão clara do sistema",
        obWelcomeBullet2Body: "Temperaturas, uso de CPU e GPU e pressão de memória em tempo real.",
        obWelcomeBullet3Title: "Mouse e janelas do seu jeito",
        obWelcomeBullet3Body: "Rolagem invertida no mouse e um alternador de janelas com miniaturas.",
        obLanguageLabel: "Idioma",
        obStepAccessibilityTitle: "Acessibilidade",
        obStepAccessibilityBody: "Necessária para inverter a rolagem do mouse e para o alternador de janelas responder ao teclado.",
        obAccessibilityWhy: "O app só observa a roda do mouse e o atalho do alternador. Nada é gravado nem enviado a lugar algum.",
        obStepRecordingTitle: "Gravação de Tela",
        obStepRecordingBody: "Permite mostrar miniaturas reais das janelas no alternador, em vez de apenas ícones.",
        obRecordingWhy: "As miniaturas são geradas na hora, ficam só na memória e nunca saem do seu Mac. Sem ela, o alternador funciona com ícones.",
        obStepMonitorTitle: "Monitor do sistema",
        obStepMonitorBody: "O painel mostra as temperaturas de CPU, GPU e bateria, o uso de hardware e a pressão de memória.",
        obMonitorNoPermission: "Não precisa de permissão. Os sensores são lidos direto do sistema.",
        obStepOptionalTitle: "Recursos opcionais",
        obStepOptionalBody: "Ative agora o que quiser usar. Tudo pode ser mudado depois nos Ajustes.",
        obStepStatusTitle: "Verificação",
        obStepStatusBody: "Confira se está tudo pronto para os recursos que você quer usar.",
        obStatusRecheck: "Verificar novamente",
        obStepDoneTitle: "Tudo pronto!",
        obStepDoneBody: "O Vorssaint já está cuidando do seu Mac.",
        obDoneHint: "Procure o buraco negro na barra de menus, no canto superior direito da tela.",
        obWhatsNewTitle: "Novidades nesta versão",
        obWhatsNewFallback: "Esta atualização inclui as correções e melhorias mais recentes.",
        obLanguageUpdateTitle: "Agora no seu idioma",
        obLanguageUpdateBody: "O Vorssaint agora fala vários idiomas. Escolha o que você prefere usar; dá para mudar quando quiser nos Ajustes.",
        obPurposeTitle: "O que te trouxe aqui?",
        obPurposeBody: "Escolha uma configuração pronta ou marque exatamente o que quer usar.",
        obPurposeSkip: "Você pode adicionar ou remover recursos depois nos Ajustes.",

        tabMonitor: "Monitor",
        monitorMenuBarSection: "Na barra de menus",
        monitorMenuBarPreview: "Prévia da barra de menus",
        monitorMenuBarCaption: "Escolha o que aparece ao lado do ícone na barra de menus.",
        monitorCombineTemperatures: "Combinar uso e temperatura",
        monitorCombineTemperaturesCaption: "Quando uso e temperatura do mesmo item estiverem ativos, mostra tudo em um bloco só.",
        monitorSeparateMenuBarMetrics: "Separar métricas em itens próprios",
        monitorSeparateMenuBarMetricsCaption: "Separa os blocos ativos na barra de menus e mantém uso e temperatura juntos quando combinar estiver ativo.",
        monitorNetworkUploadFirst: "Upload acima do download",
        monitorShowCPU: "CPU",
        monitorShowMemory: "Memória",
        monitorShowNetwork: "Rede",
        monitorShowPowerLabel: "Energia",
        monitorIntervalLabel: "Atualizar a cada",
        monitorInterval1: "1 segundo",
        monitorInterval2: "2 segundos",
        monitorInterval5: "5 segundos",
        monitorPanelSection: "No painel",
        panelNavigationMode: "Navegar por seções no painel",
        panelNavigationCaption: "Mostra uma seção por vez. Escolha Lista para ver tudo em uma rolagem contínua.",
        panelFooterSections: "Seções",
        panelFooterList: "Lista",
        betaBadge: "BETA",
        betaFeatureWarning: "Beta. Você pode encontrar alguns bugs.",

        networkSection: "Rede",
        networkIPAddresses: "Endereços IP",
        networkLocalIP: "IPv4 local",
        networkDownload: "Download",
        networkUpload: "Upload",
        networkThisSession: "Nesta sessão",
        networkMeasuring: "Medindo…",
        networkApps: "Apps usando rede",
        networkAppsIdle: "Nenhum app usando rede agora",

        diskSection: "Discos",
        diskUsed: "usado",
        diskFree: "livre",
        diskMenuBarStyleLabel: "Exibição do disco",
        diskMenuBarUsedPercentage: "Porcentagem usada",
        diskMenuBarAvailableSpace: "Espaço disponível",
        diskMenuBarUsedSpace: "Espaço usado",
        diskAvailable: "disponível",
        diskPurgeable: "purgável",
        diskInternal: "Interno",
        diskExternal: "Externo",
        diskSelect: "Selecionar disco",
        diskRead: "Leitura",
        diskWrite: "Escrita",
        diskSMARTStatus: "Status",
        diskSMARTUnavailable: "SMART indisponível para este disco",
        diskTotalRead: "Total lido",
        diskTotalWritten: "Total escrito",
        diskTemperature: "Temperatura",
        diskHealth: "Saúde",
        diskPowerCycles: "Ciclos",
        diskPowerOnHours: "Horas ligado",
        diskUnsafeShutdowns: "Desligamentos inseguros",
        diskMediaErrors: "Erros de mídia",
        diskEject: "Ejetar",
        diskEjectAll: "Ejetar todos",
        diskEjecting: "Ejetando…",
        diskReadyToRemove: "Pronto para remover",
        diskEjectFailed: "Não foi possível ejetar",
        diskProtectionCaption: "Ejete antes de desconectar.",
        diskNoExternal: "Nenhum disco externo pronto para ejeção.",
        diskOpenInFinder: "Abrir",
        diskStorageSettings: "Armazenamento",
        diskNoDisks: "Nenhum disco montado encontrado.",

        powerSection: "Energia",
        powerSystem: "Sistema",
        powerAdapter: "Adaptador",
        powerBattery: "Bateria",
        powerCharging: "Carregando",
        powerOnBattery: "Na bateria",
        powerPluggedIn: "Na tomada",
        powerUnavailable: "Métricas de energia indisponíveis neste Mac",
        powerAdapterMaxFormat: "%@ máx.",
        monitorShowGPU: "GPU",
        monitorShowCPUTemperature: "Temperatura da CPU",
        monitorShowGPUTemperature: "Temperatura da GPU",
        monitorShowBatteryTemperature: "Temperatura da bateria",
        monitorShowPeripheralBattery: "Bateria dos periféricos",
        peripheralBatteryNoDevices: "Nenhum periférico encontrado",
        monitorGraphsSection: "Gráficos",

        updateBannerTitle: "Atualização disponível",
        updateBannerAction: "Atualizar",
        obStepMenuBarTitle: "Métricas na barra de menus",
        obStepMenuBarBody: "Escolha o que mostrar ao lado do ícone. A prévia acima muda em tempo real.",
        obStepMenuBarNote: "Novidade: blocos de Rede e Energia e gráficos no painel. Ajuste tudo depois em Ajustes › Monitor.",
        monitorMenuBarPresetLabel: "Estilo",
        menuBarPresetReadable: "Legível",
        menuBarPresetDense: "Denso",
        menuBarSpacingLabel: "Espaçamento na barra",
        menuBarSpacingStandard: "Padrão",
        menuBarSpacingCompact: "Compacto",
        menuBarHideIconToggle: "Ocultar o ícone do app enquanto houver métricas",
        menuBarHideIconCaption: "O ícone volta sozinho quando as métricas saem da barra e quando há algo a avisar (atualização pronta, “Manter acordado” ativo ou microfone silenciado).",
        monitorLabelStyleLabel: "Rótulos",
        menuBarLabelStyleCompact: "Compactos",
        menuBarLabelStyleClassic: "Clássicos",
        monitorMemoryStyleLabel: "Mostrar memória como",
        monitorMemoryPressureDot: "Ponto de pressão",
        memoryStyleDot: "Ponto",
        memoryStylePercent: "%",
        memoryStyleBoth: "Ambos",
        systemUptime: "Ativo há",
        batteryCharge: "Carga",
        powerHealth: "Saúde da bateria",
        powerCycles: "Ciclos",
        speedTestRun: "Testar velocidade",
        speedTestAgain: "Testar de novo",
        speedTestLatency: "Latência",
        speedTestTesting: "Testando…",
        speedTestFailed: "Falha no teste",

        monitorShowInPanel: "Mostrar no painel",
        disclosureExpanded: "Expandido",
        disclosureCollapsed: "Recolhido",
        panelHideItem: "Ocultar do painel",
        panelShowItem: "Mostrar no painel",
        panelHiddenItem: "Oculto",
        monitorItemUptime: "Tempo ativo",
        monitorItemNetSpeed: "Velocidade ao vivo",
        monitorItemNetTotals: "Totais da sessão",
        monitorItemNetTest: "Teste de velocidade",
        monitorItemDiskUsage: "Uso do disco",
        monitorItemDiskActivity: "Atividade ao vivo",
        monitorItemDiskSMART: "SMART",
        monitorItemDiskProtection: "Proteção externa",
        monitorItemDiskTools: "Ferramentas",
        monitorPanelConfigHint: "Abra um bloco para escolher o que ele mostra.",
        monitorOrderHint: "Arraste para reordenar as seções do painel e use o olho para mostrar ou ocultar cada uma.",
        obStepPanelTitle: "O que aparece no painel",
        obStepPanelBody: "Abra cada bloco e escolha exatamente o que mostrar quando você clica no ícone.",
        obStepPanelNavigationTitle: "Painel por seções",
        obStepPanelNavigationBody: "O painel agora pode mostrar uma seção por vez. Você pode mudar entre Seções e Lista nos Ajustes.",

        cleaningMenuItem: "Modo de limpeza",
        utilitiesSection: "Utilidades",
        quickControlsSection: "Controles",
        panelCategoryWindows: "Janelas",
        panelCategoryInput: "Mouse e teclado",
        panelCategoryFiles: "Arquivos",
        windowMaximizeName: "Maximizar janelas",
        windowMaximizeCaption: "O botão verde maximiza sem criar outro Espaço.",
        windowMaximizeActiveNow: "Ativo no botão verde",
        windowMaximizeNeedsAccessibility: "Precisa de Acessibilidade para funcionar.",
        keyDebounceName: "Debounce",
        keyDebounceEnable: "Filtrar teclas duplicadas",
        keyDebounceCaption: "Filtra toques duplicados muito rápidos.",
        keyDebounceActiveNow: "Filtro ativo",
        keyDebounceGlobalWindow: "Janela global",
        keyDebouncePerKeySection: "Teclas específicas",
        keyDebouncePerKeyCaption: "Valores por tecla substituem a janela global. Use 0 ms para não filtrar uma tecla.",
        keyDebounceKeyLabel: "Tecla",
        keyDebounceWindowLabel: "Janela",
        keyDebounceAddKey: "Adicionar tecla",
        keyDebounceNoOverrides: "Nenhuma tecla específica configurada.",
        keyDebounceRemoveKey: "Remover tecla",
        cleaningPanelCaption: "Bloqueia o teclado para limpar com segurança.",
        cleaningOverlayTitle: "Teclado bloqueado para limpeza",
        cleaningOverlaySubtitle: "Pressione Esc 5 vezes para desbloquear",
        cleaningOverlayUnlock: "Desbloquear",
        cleaningOverlayMouseHint: "O mouse e o trackpad continuam funcionando",
        cleaningKeepScreenVisibleToggle: "Manter a tela visível",
        cleaningKeepScreenVisibleCaption: "Exibe um indicador discreto no canto da tela em vez de escurecer o conteúdo.",
        cleaningStartNow: "Bloquear teclado agora",
        cleaningNeedsAxTitle: "Precisa de Acessibilidade",
        cleaningNeedsAxBody: "Para bloquear o teclado com segurança, o Vorssaint precisa da permissão de Acessibilidade. Conceda em Ajustes do Sistema e tente de novo.",

        tabSupport: "Apoiar",
        shortcutsPageCaption: "Edite aqui todos os atalhos globais dos recursos instalados neste Mac. Os inativos continuam salvos, mas não funcionam.",
        shortcutsPageTitle: "Atalhos de teclado",
        settingsSearchPlaceholder: "Buscar ajustes",
        donateHeading: "Ajude o Vorssaint a continuar crescendo",
        donateMessage: "O Vorssaint continua de graça, local e sem anúncios ou coleta de dados de uso. Se ele te ajuda, o Buy Me a Coffee é a única forma de apoiar seu desenvolvimento financeiramente.",
        donateButton: "Apoiar no Buy Me a Coffee",
        donateThanks: "Obrigado por estar aqui. 🖤",
        supportIntroTitle: "Ajude o Vorssaint a continuar crescendo",
        supportIntroMessage: "O Vorssaint continua de graça, local e sem anúncios ou coleta de dados de uso. Se ele te ajuda, o Buy Me a Coffee é a única forma de apoiar seu desenvolvimento financeiramente.",
        supportIntroStarButton: "Dar uma estrela no GitHub",
        supportIntroStarMessage: "Apoio financeiro nunca é esperado. Dar uma estrela no GitHub ajuda mais pessoas a encontrar o Vorssaint e faz uma diferença enorme no desenvolvimento.",
        supportIntroStarHint: "Uma estrela no GitHub também ajuda mais pessoas a conhecer o Vorssaint e significa muito.",
        supportIntroCoffeeButton: "Apoiar no Buy Me a Coffee",
        supportIntroLaterButton: "Agora não",
        supportIntroDoneButton: "Concluir",
        discordIntroTitle: "A comunidade do Vorssaint no Discord está começando",
        discordIntroMessage: "A comunidade do Vorssaint é nova e ainda está em desenvolvimento. Entre desde o começo para conhecer outros usuários e ajudar a construir um espaço acolhedor em torno do app.",
        discordIntroJoinButton: "Entrar na comunidade no Discord",
        communityIntroTitle: "Vem ver antes de todo mundo",
        communityIntroMessage: "Quem já me seguia no X viu várias novidades desta atualização antes de todo mundo. Lá eu posto prévias do que vem depois e mostro como funciona, para você já saber o básico antes mesmo da atualização sair. Segue lá e veja o que vem depois!",
        communityIntroFollowButton: "Seguir @vorssaint no X",
        homebrewOfficialIntroTitle: "Agora no catálogo oficial do Homebrew",
        homebrewOfficialIntroMessage: "O Vorssaint agora pode ser instalado direto do catálogo oficial do Homebrew.",
        homebrewOfficialIntroInstallLabel: "Nova instalação",
        homebrewOfficialIntroMigrationTitle: "Usava o tap antigo?",
        homebrewOfficialIntroMigrationMessage: "Remova o tap uma vez. O app e seus ajustes continuam no lugar.",
        homebrewOfficialIntroCopyButton: "Copiar comando",
        updateShowcaseTitle: "Novidades da 3.1.4",
        updateShowcaseMessage: "Veja uma prévia rápida das principais melhorias desta atualização.",
        updateShowcaseUnavailable: "Não foi possível carregar o vídeo agora. Você ainda pode continuar.",
        updateShowcaseRestart: "Voltar ao início",
        showMenuBarIcon: "Mostrar ícone na barra de menus",
        menuBarIconStillHiddenTitle: "O ícone continua escondido",
        menuBarIconStillHiddenBody: "O ícone foi recriado, mas o macOS não deu um lugar visível a ele. A barra de menus provavelmente está sem espaço: remova alguns ícones da barra (ou feche apps com menus longos) e tente de novo.",
        menuBarIconManagerHintFormat: "O %@ está aberto e pode estar guardando o ícone na seção oculta dele. Procure o Vorssaint lá, ou configure o %@ para sempre mostrar o Vorssaint.",
        menuBarIconDisallowedBody: "O macOS está impedindo o Vorssaint de aparecer na barra de menus. Abra Ajustes do Sistema > Barra de Menus, encontre o Vorssaint na lista de apps e ative “Permitir na Barra de Menus” (Allow in the Menu Bar). O ícone aparece assim que a opção é ligada.",
        shortcutRecording: "Pressione o novo atalho",
        shortcutReset: "Redefinir",
        shortcutNone: "Nenhum",
        shortcutClear: "Remover atalho",
        shortcutInvalid: "Use pelo menos Control, Option ou Command junto com uma tecla.",
        shortcutPressKeys: "Pressione",
        shortcutEscapeHint: "Esc cancela.",
        shortcutDeleteHint: "Delete remove.",
        shortcutNotCaptured: "Nada foi capturado. O macOS ou outro app já usa essa combinação. Tente outra.",
        shortcutConflictFormat: "Este atalho já está em uso por %@.",
        shortcutTakeOverOffer: "O macOS usa %@ em um atalho próprio.",
        shortcutTakeOverAction: "Assumir enquanto o Vorssaint estiver aberto",
        shortcutTakeOverCaption: "O macOS recupera a tecla sempre que o Vorssaint não estiver aberto ou este recurso estiver desligado.",
        shortcutTakeOverDismiss: "Não assumir",
        shortcutUnavailable: "O macOS recusou este atalho. Escolha outro.",
        shelfShortcutToggle: "Atalho da área temporária",
        switcherUsageHintFormat: "Segure %@ para navegar; solte para ativar a janela. Shift ou ← volta; W fecha a janela; Q encerra o app; Esc cancela.",
        musicBlockSection: "Teclas de mídia",
        musicBlockTitle: "Impedir que o Música abra sozinho",
        musicBlockCaption: "Bloqueia a abertura do app de música após detectar uma tecla de mídia. Requer acesso à Acessibilidade. Comandos de fones sem uma tecla detectada são preservados.",
        musicBlockUnavailable: "Esta proteção está indisponível agora. Desligue e ligue a opção para tentar novamente.",
        musicBlockReplacementLabel: "Abrir no lugar",
        musicBlockReplacementNone: "Nenhum",
        musicBlockReplacementBlocked: "O Música e o iTunes são os apps bloqueados, então não podem abrir no lugar. Escolha outro app.",
        musicBlockChooseApp: "Escolher app…",
        musicBlockPlayReplacement: "Reproduzir após abrir o app substituto",
        cleanerName: "Limpeza",
        cleanerIntroTitle: "Limpe o lixo do Mac",
        cleanerIntroCaption: "Procura restos de apps desinstalados, caches, registros e a Lixeira. Você revisa tudo antes e os itens removidos vão para a Lixeira.",
        cleanerScan: "Verificar",
        cleanerScanning: "Verificando…",
        cleanerCleaning: "Limpando…",
        cleanerCatLeftovers: "Restos de apps desinstalados",
        cleanerCatLoginItems: "Itens de início órfãos",
        cleanerCatCaches: "Caches",
        cleanerCatLogs: "Registros",
        cleanerCatDeveloper: "Lixo de desenvolvimento",
        cleanerCatTrash: "Lixeira",
        cleanerLeftoversNote: "Encontrados por análise e começam desmarcados. Confira o caminho antes de marcar.",
        cleanerLoginItemsNote: "Itens que exigem autorização de administrador ficam no lugar. Depois de remover um item, pode ser preciso reiniciar o Mac para atualizar a lista.",
        cleanerTrashNote: "Esvaziar a Lixeira é permanente.",
        cleanerCatDeviceBackups: "Backups de iPhone",
        cleanerDeviceBackupsCaption: "Backups antigos de iPhone e iPad ocupam boa parte do que o macOS chama de Outros. Remova só os que você não precisa mais; um novo backup é feito quando o aparelho for conectado de novo.",
        cleanerCatScreenshots: "Capturas de tela esquecidas",
        cleanerScreenshotsCaptionFormat: "Capturas de tela que você não abre há %d dias e que ainda têm o nome e a pasta que o macOS deu. As que você renomeou ou moveu nunca aparecem aqui.",
        cleanerScreenshotsSettingCaption: "A varredura lista, desmarcadas e com o tamanho total, as capturas de tela que você não abre há esse tempo.",
        cleanerScreenshotsAfterFormat: "Após %d dias",
        cleanerNothingFound: "Nada para limpar. Seu Mac está em ordem.",
        cleanerClean: "Limpar",
        cleanerDoneNote: "Os itens foram para a Lixeira e podem ser recuperados de lá.",
        cleanerAgain: "Verificar de novo",
        cleanerRevealInFinder: "Mostrar no Finder",
        cleanerPanelCaption: "Restos de apps, caches e logs",
        cleanerSafeSection: "Limpeza segura",
        cleanerOptionalSection: "Opcional, revise antes",
        cleanerCatOtherCaches: "Outros caches",
        cleanerCachesCaption: "Arquivos temporários que os apps refazem sozinhos.",
        cleanerLogsCaption: "Registros antigos de diagnóstico.",
        cleanerDeveloperCaption: "Restos de compilações e simuladores do Xcode.",
        cleanerLoginItemsCaption: "Entradas de início deixadas por apps que não existem mais.",
        cleanerLeftoversCaption: "Arquivos deixados por apps que você desinstalou.",
        cleanerOtherCachesCaption: "Seguro apagar, nada quebra. Apps podem abrir mais devagar na primeira vez e conteúdo baixado, como músicas offline, baixa de novo.",
        cleanerCleanSizeFormat: "Limpar %@",
        cleanerScheduleTitle: "Limpeza automática",
        cleanerScheduleOff: "Desativada",
        cleanerScheduleDaily: "Diária",
        cleanerScheduleWeekly: "Semanal",
        cleanerScheduleCaption: "Limpa sozinha só a parte segura no horário escolhido e manda tudo para a Lixeira.",
        cleanerScheduleLastFormat: "A última limpeza automática liberou %@.",
        cleanerAutoNotificationFormat: "%@ liberados e enviados para a Lixeira.",
        cleanerScheduleNextFormat: "Próxima limpeza %@.",
        cleanerScheduleRanFormat: "Última limpeza automática %@.",
        cleanerScheduleNotifyToggle: "Avisar quando terminar",
        cleanerNotifDenied: "As notificações do Vorssaint estão desativadas no sistema.",
        cleanerNotifOpenSettings: "Abrir Ajustes de Notificações…",
        launchAtLoginNeedsApplications: "O app está rodando de um lugar que não permite abrir no login. Arraste o Vorssaint para a pasta Aplicativos, abra de lá e ligue de novo.",
        launchAtLoginNeedsApproval: "O item de login está registrado, mas o macOS ainda precisa da sua aprovação. Nos Ajustes do Sistema, permita que o Vorssaint abra no login e funcione em segundo plano.",
        ocrRemoveLineBreaksToggle: "Remover quebras de linha",
        ocrRemoveLineBreaksCaption: "Remove as quebras de linha para que o texto copiado seja colado como um único parágrafo.",
        ocrQRToggle: "Ler QR codes",
        ocrQRCaption: "Se a área tiver um QR code, o conteúdo dele aparece para copiar ou abrir.",
        ocrQRCopied: "QR code copiado",
        qrResultTitle: "QR code",
        qrResultCopy: "Copiar",
        qrResultOpen: "Abrir link",
        highlightsTitle: "Novidades desta versão",
        highlightsTitleClipboardRedesign: "Novo visual da área de transferência",
        highlightsTitleWindowLayout: "Organização de janelas",
        highlightsTitleQuitProtection: "Proteção de ⌘Q e ⌘W",
        highlightsTitleRecorderBlur: "Desfoque no gravador de tela",
        highlightsCaptionDockPreview: "O Dock Preview agora funciona com a ampliação do Dock ligada",
        highlightsCaptionScreenshot: "A captura de tela ganhou uma lupa de pixels e leitura de QR codes",
        highlightsCaptionSnippetLibrary: "Um menu de snippets com busca digita qualquer snippet direto no cursor",
        highlightsCaptionCapturePalette: "Um único atalho agora abre uma paleta flutuante para capturas, gravações, texto na tela e cores com ajustes por perto.",
        highlightsCaptionClipboardRedesign: "O histórico agora abre como uma paleta compacta, com linhas limpas e prévia sob demanda para ler ou editar o item completo.",
        highlightsCaptionWindowLayout: "Use o anel direcional com atalho e ponteiro para posicionar janelas, ou arraste até as bordas da tela para encaixar com margens personalizadas.",
        highlightsCaptionQuitProtection: "Evite fechar aplicativos ou janelas por engano exigindo segurar a tecla, tocar duas vezes ou usar um atalho extra, ajustável por aplicativo.",
        highlightsCaptionRecorderBlur: "Oculte dados confidenciais, senhas e informações privadas em qualquer trecho do seu vídeo gravado antes de salvar ou exportar.",
        highlightsConfigure: "Configurar",
        highlightsTry: "Experimentar",
        highlightsSeeAll: "Ver todas as mudanças",
        switcherCurrentSpaceOnly: "Mostrar só a Mesa atual",
        switcherCurrentSpaceOnlyCaption: "Mostra as janelas da Mesa atual. Janelas em tela cheia de outras Mesas também aparecem enquanto “Mostrar janelas em tela cheia” estiver ativo.",
        shelfFileMissing: "O arquivo não existe mais",
        previewSizeSmall: "Pequeno",
        mixerSoundEffectsOutputTitle: "Sons do sistema",
        mixerSoundEffectsOutputTooltip: "Escolher onde alertas e efeitos sonoros tocam",
        monitorOpenActivityMonitor: "Abrir o Monitor de Atividade",
        dockClickHide: "Clicar no Dock oculta o app",
        dockClickHideCaption: "O app ativo é ocultado ao clicar no ícone dele no Dock. Clique de novo para trazê-lo de volta.",
        monitorMemoryMetricLabel: "Medir memória como",
        memoryMetricUsed: "Memória usada",
        memoryMetricApp: "Memória de apps",
        keepAwakeRightClickToggle: "Clique com o botão direito no ícone da barra de menus para alternar “Manter acordado”",
        keepAwakeRightClickToggleCaption: "Substitui o menu de contexto do clique com o botão direito.",
        urlCleanerRulesTitle: "Regras de limpeza",
        urlCleanerRulesCaption: "Um site anexa estes parâmetros aos próprios links de compartilhamento para rastrear de onde o link veio. Ligado, o nome é removido ao limpar um link; desligado, ele permanece. Os nomes que você adicionar podem ser excluídos.",
        urlCleanerRulesCoverageCaption: "A lista cobre os diferentes caminhos de compartilhamento de um site (a página, o app, uma sala ao vivo), por isso é longa; um link real costuma carregar apenas dois a quatro deles.",
        urlCleanerRulesAllSites: "Todos os sites",
        urlCleanerRulesCountSingular: "1 parâmetro",
        urlCleanerRulesCountPluralFormat: "%d parâmetros",
        urlCleanerRulesAddSite: "Adicionar site",
        urlCleanerRulesParameterPlaceholder: "Nome do parâmetro",
        urlCleanerRulesMatchCaption: "Escreva o nome à esquerda do = , como utm_source. Um nome que corresponde tira aquele parâmetro do link e deixa o resto como está.",
        urlCleanerRulesAddButton: "Adicionar",
        urlCleanerRulesRemoveButton: "Excluir nome",
        urlCleanerRulesRemoveSiteButton: "Desativar todas as regras deste site",
        urlCleanerRulesRestoreSiteButton: "Ativar todas as regras deste site",
        urlCleanerRemovedFormat: "Removidos %@",
        switcherSearchPin: "Fixar busca com S",
        switcherSearchPinCaption: "S inicia uma busca e fixa o alternador aberto, assim digitar não produz mais caracteres especiais quando o atalho usa ⌥, e uma busca que comece com Q ou W não fecha a janela nem encerra o app por engano.",
        invertVerticalScroll: "Inverter rolagem vertical",
        invertHorizontalScroll: "Inverter rolagem horizontal",
        scrollHorizontalName: "Rolar na horizontal segurando uma tecla",
        zoomSection: "Zoom",
        zoomControlNote: "Control + rolagem amplia o conteúdo do app em vez da tela do macOS.",
        pinchZoom: "Zoom por pinça",
        scrollHorizontalModifierLabel: "Tecla modificadora",
        scrollHorizontalCommandKey: "Command",
        scrollHorizontalCaption: "Mantenha apenas a tecla escolhida pressionada para rolar a roda vertical do mouse na horizontal. Outras combinações de teclas não são alteradas.",
        switcherShowShortcutHints: "Mostrar dicas de atalhos",
        switcherShowShortcutHintsCaption: "Exibe os atalhos de apps e janelas abaixo dos ícones.",
        uninstallerHomebrewPackageFormat: "%@ também será removido do Homebrew.",
        uninstallerHomebrewCheckFailed: "Não foi possível verificar se o Homebrew gerencia este aplicativo. Atualize para tentar novamente ou desinstale pelo Homebrew.",
        shelfEdgeToggle: "Abrir perto de uma borda da tela",
        shelfEdgeCaption: "Ao arrastar um arquivo para perto da borda da tela, a área espia para dentro. Solte ali, ou puxe de volta e ela recua.",
        focusFollowsMouseName: "Foco ao passar o mouse",
        focusFollowsMouseCaption: "Coloca em foco a janela sob o ponteiro.",
        focusFollowsMouseDelay: "Atraso ao passar o mouse",
        focusFollowsMouseRaise: "Trazer a janela para frente",
        focusFollowsMouseWaitForStop: "Esperar o ponteiro parar",
        switcherMinimizedPlacementLabel: "Janelas minimizadas",
        switcherTreatHiddenAppsLikeMinimized: "Tratar apps ocultos como janelas minimizadas",
        switcherMinimizedPlacementNormal: "Ordem normal",
        switcherMinimizedPlacementEnd: "Colocar no final",
        switcherMinimizedPlacementHidden: "Ocultar",
        switcherShowFullscreenWindows: "Mostrar janelas em tela cheia",
        switcherScreenPlacementLabel: "Mostrar em",
        switcherScreenPlacementPointer: "Tela com o ponteiro",
        switcherScreenPlacementMenuBar: "Tela com a barra de menus",
        switcherScreenPlacementActiveWindow: "Tela com a janela ativa",
        switcherScreenPlacementCaption: "Em qual tela o alternador abre quando há mais de uma conectada.",
        switcherCurrentDisplayOnly: "Mostrar só a tela atual",
        switcherCurrentDisplayOnlyCaption: "Mostra apenas as janelas da tela sob o cursor. Se essa tela não tiver janelas, o alternador não abre.",
        smoothScrollResponseLabel: "Resposta",
        smoothScrollCoastLabel: "Inércia",
        mouseAccelerationName: "Desativar aceleração do mouse",
        mouseAccelerationCaption: "Remove a aceleração do cursor para os mouses conectados. A configuração anterior volta ao desligar esta opção ou sair do Vorssaint.",
        linearScrollName: "Rolagem linear",
        linearScrollCaption: "Cada passo da rodinha do mouse rola a mesma distância, não importa a velocidade do giro. O trackpad não muda.",
        linearScrollLinesLabel: "Linhas por passo",
        scrollSpeedName: "Rolar mais rápido segurando uma tecla",
        scrollSpeedCaption: "Mantenha apenas a tecla escolhida pressionada ao rolar a roda do mouse para multiplicar a distância. O trackpad não muda.",
        scrollSpeedMultiplierLabel: "Velocidade",
        shelfClearOnClose: "Limpar ao fechar",
        shelfClearOnCloseCaption: "Esvazia a área somente quando você clica no botão de fechar. Ocultar automaticamente e encolher preservam os itens.",
        shelfShortcutFinderSelection: "Adicionar a seleção do Finder com o atalho",
        shelfShortcutFinderSelectionCaption: "Com o Finder em primeiro plano, o atalho abre a área temporária já com os arquivos selecionados. Sem seleção, ela abre como sempre.",
        spacesOrderName: "Manter os Espaços em ordem fixa",
        spacesOrderCaption: "Impede que o macOS reorganize os Espaços pelo uso mais recente, para que fiquem na ordem que você definiu. A configuração anterior volta ao desligar esta opção. O Dock pode reiniciar uma vez para aplicar a mudança.",
        quitAppsName: "Encerrar apps",
        quitAppsCaption: "Lista seus apps abertos para encerrar um por um, todos de uma vez ou todos exceto o da frente. Sempre mostra a lista antes de encerrar qualquer um."
    )
}

// MARK: - English (US)

extension Strings {
    static let enUS = Strings(
        statusIdleTooltip: "Vorssaint: normal sleep",
        statusActiveUntil: "Vorssaint: awake until",
        statusActiveIndefinite: "Vorssaint: awake indefinitely",
        menuEnableAwake: "Enable keep awake",
        menuDisableAwake: "Disable keep awake",
        menuActivateFor: "Activate for…",
        menuSettings: "Settings…",
        menuAbout: "About Vorssaint",
        menuQuit: "Quit Vorssaint",
        menuHide: "Hide Vorssaint",
        menuHideOthers: "Hide Others",
        menuShowAll: "Show All",
        menuEdit: "Edit",
        menuUndo: "Undo",
        menuRedo: "Redo",
        actionClear: "Clear",
        actionRemove: "Remove",
        actionBack: "Back",
        actionSearch: "Search",
        actionMute: "Mute",
        actionUnmute: "Unmute",
        actionPlay: "Play",
        actionPause: "Pause",
        menuCut: "Cut",
        menuCopy: "Copy",
        menuPaste: "Paste",
        menuSelectAll: "Select All",
        menuWindow: "Window",
        menuMinimize: "Minimize",
        menuZoom: "Zoom",
        menuClose: "Close",

        minutes15: "15 minutes",
        minutes30: "30 minutes",
        hour1: "1 hour",
        hours2: "2 hours",
        hours4: "4 hours",
        hours8: "8 hours",
        indefinitely: "Indefinitely",
        indefinite: "Indefinite",

        panelSettings: "Settings",
        panelQuit: "Quit",
        panelHotkeyHint: "Shortcut toggles",

        keepAwakeTitle: "Keep awake",
        keepAwakeEndsIn: "Ends in",
        keepAwakeUntilDisabled: "Active until you turn it off",
        keepAwakeNormalRules: "The Mac follows its normal energy rules",
        keepAwakeUntilLabel: "Until",
        keepAwakeUntilStart: "Start",
        keepAwakeOptions: "Options",
        keepAwakeMouseJiggle: "Move pointer slightly",
        keepAwakeMouseJiggleCaption: "During a session, moves the pointer a little at the chosen interval.",
        keepAwakeMouseJiggleInterval: "Interval",
        keepAwakeActiveIconLabel: "Active icon",
        keepAwakeActiveIconVorssaint: "Vorssaint",
        keepAwakeActiveIconCoffee: "Coffee",
        keepAwakeActiveIconEye: "Eye",
        keepAwakeActiveIconMoon: "Moon",
        keepAwakeActiveIconLight: "Lightbulb",
        keepAwakeIconTintLabel: "Active icon color",
        keepAwakeIconTintOrange: "Orange",
        keepAwakeIconTintGreen: "Green",
        keepAwakeIconTintBlue: "Blue",
        keepAwakeIconTintPurple: "Purple",
        keepAwakeIconTintPink: "Pink",
        keepAwakeIconTintNone: "No color",
        durationLabel: "Duration",
        clamshellTitle: "Keep going with the lid closed",
        clamshellOnCaption: "Sleep fully disabled. Mind the power",
        clamshellNeedsSession: "Applied whenever “Keep awake” is active",
        clamshellReady: "Ready. Toggles without a password",
        clamshellNeedsPassword: "Will ask for the administrator password once",

        systemSection: "System",
        temperatures: "Temperatures",
        cpuLabel: "CPU",
        gpuLabel: "GPU",
        batteryLabel: "Battery",
        usageSection: "Hardware usage",
        memorySection: "Memory",
        memoryPressure: "Pressure",
        memorySwapUsed: "Swap used",
        memoryCompressed: "Compressed",
        memoryCachedFiles: "Cached files",
        pressureNormal: "Normal",
        pressureWarning: "Caution",
        pressureCritical: "Critical",
        monitorUnavailable: "Sensors unavailable on this Mac",
        energyAppsTitle: "Apps using significant energy",
        energyAppsIdle: "No significant energy use",

        notifySessionEndedTitle: "Session ended",
        notifySessionEndedBody: "Time is up. The Mac will sleep normally again.",
        notifyBatteryTitle: "Vorssaint disabled",
        notifyBatteryBody: "Low battery. Normal sleep was restored to protect the charge.",
        adminPromptClamshellOn: "Vorssaint needs your password to keep the Mac going with the lid closed.",
        adminPromptClamshellOff: "Vorssaint needs your password to restore the Mac’s normal sleep.",
        adminPromptRecover: "Vorssaint quit while the Mac’s sleep was disabled. Enter the password to restore normal sleep.",
        adminPromptUpdate: "Vorssaint needs your password to install the update.",
        adminPromptSudoersInstall: "Vorssaint will create a restricted rule (pmset disablesleep only) to toggle closed-lid mode without asking for a password. This is the only time the password is needed.",
        adminPromptSudoersRemove: "Vorssaint will remove the password-free closed-lid rule.",

        settingsTitle: "Vorssaint Settings",
        tabGeneral: "General",
        tabEnergy: "Energy",
        tabMouse: "Mouse & Trackpad",
        tabSwitcher: "Switcher",
        tabAdvanced: "Advanced",
        tabAbout: "About",
        tabReleaseNotes: "What’s New",
        releaseNotesOnUpdateToggle: "Show what’s new after updating",
        minimalWindowPreviews: "Minimal previews",
        minimalWindowPreviewsCaption: "Hide titles, buttons and decorative details in Dock and switcher previews. The selection stays visible.",
        previewSizeLabel: "Preview size",
        previewSizeNormal: "Normal",
        previewSizeLarge: "Large",
        previewSizeXLarge: "Extra large",
        settingsGroupFeatures: "Features",
        advancedResetSection: "Permissions",
        advancedResetDescription: "Removes every permission you granted Vorssaint (Accessibility, Screen Recording, Full Disk Access and others), the login item and the closed-lid rule. Useful to start fresh or before uninstalling. The app stays installed.",
        advancedClearButton: "Clear all permissions",
        advancedCleared: "Permissions cleared.",
        advancedClearFailed: "Some permissions or the closed-lid rule could not be removed. Try again and allow the password request if it appears.",
        advancedClearConfirmTitle: "Clear all permissions?",
        advancedClearConfirmBody: "Features that need permissions will stop working until you grant them again. Your settings are kept.",
        advancedUninstallSection: "Uninstall",
        advancedUninstallDescription: "Does all of the above, then removes the preferences and moves Vorssaint to the Trash, leaving nothing behind. The app quits when done. You can reinstall anytime.",
        advancedUninstallButton: "Uninstall Vorssaint completely",
        advancedUninstallConfirmTitle: "Uninstall Vorssaint?",
        advancedUninstallConfirmBody: "Vorssaint will clear its permissions, remove its preferences and move to the Trash, then quit. This can’t be undone from the app, but it stays in the Trash until you empty it.",
        advancedUninstallFailedTitle: "Uninstall stopped",
        advancedUninstallFailedBody: "Vorssaint could not put back a system setting it changed: sleep, fan speed, mouse acceleration or Space order. Nothing was removed. Try again and allow the password request if it appears.",

        launchAtLogin: "Launch at login",
        languageLabel: "Language",
        menuBarSection: "Menu bar",
        showCountdown: "Show remaining time next to the icon",
        globalHotkeySection: "Global shortcut",
        hotkeyToggle: "Enable shortcut for “Keep awake”",
        hotkeyCaption: "Works in any app, no extra permissions.",

        sessionSection: "Session",
        defaultDurationLabel: "Default duration",
        keepAwakeAutoStart: "Keep Awake when Vorssaint opens",
        keepAwakeAutoStartCaption: "Starts a session with the default duration.",
        batteryProtectionSection: "Battery protection",
        batteryDisableBelow: "Disable when battery drops below",
        batteryNever: "Never",
        batteryProtectionCaption: "Keeps a forgotten session from draining the MacBook battery.",
        clamshellSection: "Closed lid",
        configuring: "Configuring…",
        sudoersFailed: "Couldn’t turn on closed-lid mode. Try again.",
        clamshellExplanation: "“Keep going with the lid closed” fully disables sleep while “Keep awake” is active and is reverted automatically when the session ends or the app quits. Prefer using it plugged in.",
        dimScreenOnLidCloseTitle: "Dim the display to zero",
        dimScreenOnLidCloseCaption: "Dims the display when the lid closes and brings the brightness back when it opens.",

        scrollSection: "Scrolling",
        invertMouseScroll: "Invert mouse scrolling",
        invertMouseScrollCaption: "Reverses the mouse wheel direction.",
        scrollTrackpadNote: "The trackpad is untouched: it keeps macOS natural scrolling.",
        scrollActiveNow: "Inverting mouse scrolling right now",
        mouseNavigationActiveNow: "Side buttons active right now",
        smoothScrollName: "Smooth scrolling",
        smoothScrollCaption: "Turns each mouse wheel step into a short, gentle glide. The trackpad is not affected.",
        smoothScrollStepLabel: "Scrolling speed",
        mouseNavigationSection: "Navigation",
        mouseNavigationEnable: "Use side buttons for Back and Forward",
        mouseNavigationCaption: "Turns the mouse Back and Forward buttons into navigation commands in Finder, browsers and compatible apps.",
        middleClickSection: "Trackpad middle click",
        middleClickEnable: "Three-finger click acts as middle click",
        middleClickEnableCaption: "Pressing the trackpad with three fingers works like a mouse wheel click: open links in a new tab, close tabs and everything else the middle button does.",
        middleClickDragConflict: "macOS three-finger drag is turned on and uses three fingers, so click with four fingers for the middle click. To use three, turn three-finger drag off in System Settings under Accessibility, Pointer Control, Trackpad Options.",
        middleClickNoTrackpad: "Can’t read trackpad touches. Connect a supported trackpad.",
        middleClickTapPicker: "A light tap also clicks",
        middleClickTapOff: "Off",
        middleClickTapThreeFingers: "3 fingers",
        middleClickTapFourFingers: "4 fingers",
        middleClickTapCaption: "A light tap with that many fingers, without pressing, also fires the middle click. Sliding never counts. If the macOS three-finger tap is assigned to Look Up, turn it off so both do not fire together.",
        quickToolsTab: "Quick panel",
        quickToolShortcutToggle: "Global shortcut",
        ocrName: "Copy text from screen",
        ocrCaption: "Select an area of the screen and the recognized text is copied, ready to paste.",
        ocrCopied: "Text copied",
        copiedToClipboard: "Copied to clipboard",
        ocrNoText: "No text found",
        qrScanName: "Scan QR code",
        qrScanCaption: "Select an area of the screen. A QR code in it is shown so you can copy it or open the link.",
        qrScanNone: "No QR code found",
        colorPickerName: "Color picker",
        colorPickerCaption: "Grab the color of any pixel on screen and copy it in your favorite format.",
        colorPickerFormatLabel: "Copied format",
        colorPickerBareHexToggle: "Copy without the # prefix",
        colorPickerPickNow: "Pick color",
        micMuteName: "Mute microphone",
        micUnmuteName: "Unmute microphone",
        micMuteCaption: "Tries to engage each available mute switch and set each adjustable input volume to zero. A warning means an input may still be live. Siri and some apps may still hear you.",
        micMuteFollowCallAppsToggle: "Allow call apps to unmute the microphone",
        micMuteFollowCallAppsCaption: "If a microphone reopens while an app is recording from it, Vorssaint restores all microphones it muted. An automatic gain change can also trigger this.",
        micMutedHUD: "Mic Mute on",
        micUnmutedHUD: "Mic Mute off",
        micMutePartialHUD: "Couldn’t confirm mute on every microphone",
        micUnmutePartialHUD: "Couldn’t confirm every microphone was restored",
        micRestoreExhaustedHUD: "Automatic restore could not be confirmed. Check the microphone’s mute switch and adjust its input volume in the mixer.",
        micManualRestore: "Some microphone settings could not be verified. Check the mute switch and each channel’s input level. Use the mixer or Sound settings as needed.",
        micManualRestoreChecked: "I’ve checked the microphone",
        micMuteMenuBarToggle: "Show in the menu bar while Mic Mute is on",
        micMuteMenuBarCaption: "The red mic in the menu bar indicates that Mic Mute is on. It does not guarantee that all apps stop capturing audio.",
        pastePlainName: "Paste as plain text",
        pastePlainCaption: "Pastes what you copied without colors, fonts or formatting. The original stays on the clipboard.",
        launcherName: "Quick panel",
        launcherCaption: "A floating panel with your favorite tools, summoned by a shortcut from anywhere.",
        launcherOpenNow: "Open quick panel",
        launcherEditHint: "Use the tune button to choose, hide and drag the tools around.",
        launcherEmptyState: "All tools are hidden. Use the tune button to add them back.",
        launcherAddSection: "Add back",
        launcherKeysHint: "Arrows navigate, Enter opens, 1 to 9 open directly",

        switcherSection: "Window switcher",
        switcherEnable: "Use the Vorssaint switcher",
        switcherEnableCaption: "Switch between apps and windows, including minimized windows and multiple windows from the same app.",
        switcherUsageHint: "Hold the shortcut to navigate; release to activate the window. Shift or ← goes back; W closes the window; Q quits the app; Esc cancels.",
        switcherNoWindows: "No open windows",
        switcherIconRowMode: "Show %@ with large icons",
        switcherIconRowModeCaption: "Shows one icon per app with that app’s window previews above it.",
        switcherSimpleModeCaption: "Shows app icons and window titles, without previews or screen capture by the switcher.",
        switcherShortcutHintApps: "Apps",
        switcherShortcutHintWindows: "Windows",
        switcherWindowShortcutCaption: "Opens a switcher for the frontmost app’s windows. While the switcher is open, jumps between the selected app’s windows.",
        switcherTakeOverSystemShortcuts: "Replace macOS ⌘Tab and ⌘`",
        switcherTakeOverSystemShortcutsCaption: "Disables the matching macOS app and window shortcuts only while Vorssaint’s switcher is active. All running apps stay reachable.",
        switcherAppearanceDelay: "Appearance delay",
        switcherAppearanceDelayCaption: "How long the shortcut must be held before the switcher appears.",
        switcherMaxColumns: "Maximum columns",
        switcherMaxColumnsCaption: "Wraps onto more rows after this many items. Useful on ultrawide displays.",
        switcherMaxColumnsAuto: "Auto",
        switcherInstantSelection: "Instant selection",
        switcherInstantSelectionCaption: "Moves the highlight and scroll position immediately as you browse apps and windows.",
        switcherIgnoreHoverSelection: "Ignore hover selection",
        switcherIgnoreHoverSelectionCaption: "Moving the pointer over apps and windows leaves the highlight where it is. Clicking still opens one.",
        switcherMergeTabs: "Show one entry per app",
        switcherMergeTabsCaption: "Collapses all of an app’s windows into one entry in the switcher, instead of one entry per window.",
        switcherWindowlessApps: "Apps with no open window",
        switcherWindowlessAppsCaption: "Chooses which running apps with no window at all show up in the switcher.",
        switcherWindowlessAppsOff: "Do not show",
        switcherWindowlessAppsFinder: "Finder only",
        switcherWindowlessAppsAll: "All apps",
        switcherWindowlessAppsLockedFormat: "All running apps stay reachable while “%@” is on. Turn it off to choose.",
        switcherNoOpenWindow: "No open window",
        switcherOtherDesktop: "Other desktop",
        dockPreviewName: "Dock Preview",
        dockPreviewEnable: "Preview windows from the Dock",
        dockPreviewEnableCaption: "Hover over an open app in the Dock to see its windows, then click the one you want.",
        dockPreviewCurrentSpaceOnlyCaption: "When off, shows windows from all desktops. Choosing a window on another desktop takes you there.",
        dockPreviewBackgroundOpacity: "Panel background",
        dockPreviewBackgroundOpacityCaption: "Turn it down to see more of what sits behind the panel.",
        dockPreviewBackgroundOpacityGlassCaption: "Liquid Glass is on, so the panel’s transparency is set in System Settings > Appearance.",
        dockPreviewOpenDelay: "Open delay",
        dockPreviewOpenDelayCaption: "How long the pointer has to rest on an icon before its panel opens.",
        dockPreviewQuitAppOnClose: "Quit the app with the × button",
        dockPreviewQuitAppOnCloseCaption: "In Dock Preview, × quits the whole app instead of closing only that window.",
        dockPreviewKeepDockVisible: "Keep Dock visible (experimental)",
        dockPreviewKeepDockVisibleCaption: "Pauses auto-hide while the preview is open and restores it when you leave. May resize windows. If the app is interrupted, reopen it to restore the Dock.",
        dockPreviewOrderByCreation: "Order windows by creation time",
        dockPreviewOrderByCreationCaption: "Show older windows first instead of the ones you used most recently.",
        dockClickMinimize: "Click the Dock icon to minimize",
        dockClickMinimizeCaption: "The active app’s windows minimize when you click its Dock icon. Click again to bring them back.",
        dockClickCycleWindows: "Click the Dock icon to cycle windows",
        dockClickCycleWindowsCaption: "Click an active app’s Dock icon to rotate through its windows, like ⌘`.",
        dockPreviewActiveNow: "Active in the Dock",
        dockPreviewDockUnavailable: "Could not read Dock items.",
        dockPreviewAutohideBeta: "Beta. You may run into some bugs.",
        dockPreviewOpenWindow: "Open window",
        dockPreviewCloseWindow: "Close window",
        dockPreviewMinimizeWindow: "Minimize window",
        dockPreviewRestoreWindow: "Restore window",
        dockPreviewPinPanel: "Pin preview",
        dockPreviewUnpinPanel: "Unpin preview",
        dockPreviewPinned: "Pinned",
        dockPreviewClosePanel: "Close preview",
        dockPreviewPreviousWindow: "Previous window",
        dockPreviewNextWindow: "Next window",

        cutPasteName: "Cut & paste",
        cutPasteEnable: "Cut & paste files in Finder",
        cutPasteEnableCaption: "Use ⌘X to cut and ⌘V to move files and folders in Finder.",
        cutPasteShowHUD: "Show floating panel",
        cutPasteShowHUDCaption: "Display a floating indicator with the cut files while Finder is active.",
        cutPasteHowTitle: "How to use",
        cutPasteStep1: "Select items in Finder and press ⌘X to cut them.",
        cutPasteStep2: "Open the destination folder and press ⌘V to move them there.",
        cutPasteTextNote: "In text fields (like when renaming), ⌘X and ⌘V keep working as usual.",
        cutPasteActiveNow: "Ready to cut in Finder",
        cutPasteAutomationNote: "The first time, macOS asks for permission to control Finder.",
        cutReadyTitle: "Cut",
        cutReadyHint: "in the destination folder to move",
        cutCancel: "Cancel cut",
        cutDoneTitle: "Moved!",
        cutMovedSingular: "1 item moved",
        cutMovedPluralFormat: "%d items moved",
        cutSomeFailed: "Some items couldn’t be moved",
        cutMovingTitle: "Moving…",
        cutMovingCountFormat: "%d of %d",

        autoQuitName: "Quit on close",
        autoQuitEnable: "Quit an app when its last window closes",
        autoQuitEnableCaption: "Closing an app’s last window also quits it.",
        autoQuitActiveNow: "Active now",
        autoQuitHowTitle: "How it works",
        autoQuitStep1: "Close an app’s last window (⌘W or the red button).",
        autoQuitStep2: "The app quits on its own. “Save changes?” dialogs still appear.",
        autoQuitPredictableNote: "Apps that have not opened a window stay open. Menu bar apps stay open unless you explicitly allow them to quit.",
        autoQuitOngoingWorkNote: "Some apps close their last window while they keep working, such as a screen recorder once capture starts. Those are quit too, unless they are on the Exceptions list.",
        autoQuitExceptionsTitle: "Exceptions",
        autoQuitExceptionsCaption: "Apps on this list stay open even with no windows.",
        autoQuitExceptionsEmpty: "No exceptions",
        autoQuitAddApp: "Add app…",

        uninstallerName: "Uninstaller",
        uninstallerEnableCaption: "Removes an app together with the caches, preferences, logs and leftovers it leaves behind.",
        uninstallerStep1: "Drag an app onto Settings, or pick one from the list.",
        uninstallerStep2: "Review the files found and how much space they take.",
        uninstallerStep3: "Move what you want to the Trash. Nothing is deleted permanently.",
        uninstallerMenuItem: "Uninstall an app…",
        uninstallerDropTitle: "Drag an app here",
        uninstallerDropSubtitle: "or choose one to scan",
        uninstallerChoose: "Choose app…",
        uninstallerPickerTitle: "Choose app",
        uninstallerPickerSearch: "Search apps",
        uninstallerLastUsedFormat: "Last used: %@",
        uninstallerNeverUsed: "No recent use recorded",
        uninstallerSortName: "Name",
        uninstallerSortSize: "Size",
        uninstallerSizeUnavailable: "Size unavailable",
        uninstallerSortLastUsed: "Last used",
        uninstallerPickerEmpty: "No apps found",
        uninstallerEmptyNote: "Nothing is removed without your confirmation.",
        uninstallerFDANote: "Grant Full Disk Access for a more thorough scan.",
        uninstallerFDAGrant: "Grant access…",
        uninstallerFDAHint: "Turn Vorssaint on in the list. If it isn’t there, click + and pick Vorssaint from Applications. Access only applies after you reopen the app.",
        uninstallerFDARelaunch: "Relaunch now",
        uninstallerScanning: "Scanning files…",
        uninstallerRemoving: "Moving to the Trash…",
        uninstallerFoundTitle: "found",
        uninstallerSelectedFormat: "%d of %d selected",
        uninstallerSelectAll: "Select all",
        uninstallerRemove: "Move to Trash",
        uninstallerCancel: "Cancel",
        uninstallerConfirmationExpired: "This confirmation is no longer valid. Review the current items and confirm again.",
        uninstallerDoneTitle: "Done!",
        uninstallerFreedFormat: "%@ removed",
        uninstallerSomeFailed: "Some items couldn’t be moved to the Trash.",
        uninstallerFailedNeedsFDA: "Sandboxed app data can only be moved with Full Disk Access. The administrator password does not stand in for it.",
        uninstallerFailedMoreFormat: "and %d more",
        uninstallerAnother: "Uninstall another",
        uninstallerCatApp: "Application",
        uninstallerCatSupport: "Support",
        uninstallerCatCaches: "Caches",
        uninstallerCatPreferences: "Preferences",
        uninstallerCatContainers: "Containers",
        uninstallerCatLogs: "Logs",
        uninstallerCatState: "Saved state",
        uninstallerCatOther: "Other",
        uninstallerCommandBarBrowseTitle: "Uninstall Application",
        uninstallerCommandBarToggle: "Show in Command Bar",
        uninstallerCommandBarCaption: "Choose and uninstall apps in the Command Bar.",
        uninstallerWatchTrashToggle: "Offer cleanup when an app is moved to the Trash",
        uninstallerWatchTrashCaption: "Opens the Uninstaller when you delete an app in Finder. Needs Full Disk Access.",
        uninstallerConfirmTrashCleanup: "If you moved this app to the Trash to uninstall it, confirm to move its selected data to the Trash too. If the app is updating, cancel to keep its data.",
        uninstallerTrashUnavailable: "Cleanup requires moving the last installed copy from an Applications folder to the Trash. Data is kept while the app is installed or updating.",
        uninstallerCommandBarFinderTitle: "Uninstall app selected in Finder",
        uninstallerSelectionUnavailable: "Select an app that can be removed in Finder, or choose another from the list.",
        uninstallerRefusedNotApp: "Only apps can be uninstalled.",
        uninstallerRefusedSystemFormat: "%@ can’t be uninstalled because it’s part of macOS.",
        uninstallerRefusedSharedFormat: "%@ can’t be uninstalled here because it shares files with macOS or other apps.",
        uninstallerRefusedNestedFormat: "%@ can’t be uninstalled on its own because it’s part of another app.",
        uninstallerRefusedSelfFormat: "Vorssaint can’t uninstall itself here. Use Settings › %@ instead.",
        uninstallerRefusedLinkFormat: "%@ can’t be uninstalled because it’s a link to an app stored elsewhere.",
        uninstallerRefusedUnidentifiedFormat: "%@ can’t be uninstalled because it can’t be identified as an app.",
        uninstallerPickerHiddenNote: "Apps that are part of macOS or made by Apple aren’t listed.",

        urlCleanerName: "Clean URL",
        urlCleanerEnable: "Clean URLs as you copy them",
        urlCleanerEnableCaption: "Removes tracking parameters from a link the moment it reaches the clipboard.",
        urlCleanerActiveNow: "Active now",
        urlCleanerManualTitle: "Clean now",
        urlCleanerInputPlaceholder: "Paste a URL",
        urlCleanerOutputPlaceholder: "The clean URL appears here",
        urlCleanerPasteButton: "Paste",
        urlCleanerCopyButton: "Copy",
        urlCleanerClearButton: "Clear field",
        urlCleanerNoURL: "Paste a valid URL.",
        urlCleanerNoChange: "Nothing to clean.",
        urlCleanerCleaned: "URL cleaned.",
        urlCleanerCopied: "Copied.",
        urlCleanerLocalNote: "Local. No network.",

        homebrewName: "Homebrew",
        homebrewEnableCaption: "Search, install and remove formulae and casks.",
        homebrewMissingTitle: "Homebrew not found",
        homebrewMissingBody: "Vorssaint can open the official Homebrew installer in your terminal. It shows the steps and asks for your password if needed.",
        homebrewInstallHomebrew: "Install Homebrew",
        homebrewInstallHomebrewCaption: "When the installer finishes, come back here and click Refresh.",
        homebrewInstallHomebrewOpened: "Installer opened in your terminal.",
        homebrewShellSetupTitle: "Finish terminal setup",
        homebrewShellSetupBody: "Homebrew is installed, but your terminal may not find the brew command yet. Vorssaint can open the setup command in your terminal.",
        homebrewShellSetupButton: "Set up terminal",
        homebrewShellSetupOpened: "Command opened in your terminal. Then come back here and click Refresh.",
        homebrewRefresh: "Refresh",
        homebrewCheckPackages: "Check packages",
        homebrewTrustTitle: "Tap not trusted yet",
        homebrewTrustCaption: "Homebrew now asks for your confirmation before using third party taps. Trust %@ to continue.",
        homebrewTrustButton: "Trust and continue",
        homebrewSearchPlaceholder: "Search packages",
        homebrewKeyboardHint: "Space or Return closes the macOS panel. Use the search button.",
        homebrewSearchButton: "Search",
        homebrewSearchResults: "Results",
        homebrewInstalled: "Installed",
        homebrewAll: "All",
        homebrewFormulas: "Formulae",
        homebrewCasks: "Casks",
        homebrewNoPackages: "No packages found",
        homebrewDependencies: "Dependencies",
        homebrewGroupDependencies: "Group dependencies",
        homebrewOrphans: "No longer needed",
        homebrewOrphansNote: "Installed as dependencies, but no installed package needs them any more.",
        homebrewDependencyUpdatesFormat: "Dependency updates: %d",
        homebrewNoSelection: "Select an installed package or search for a new one.",
        homebrewDetailsTitle: "Package details",
        homebrewInstall: "Install",
        homebrewUninstall: "Uninstall",
        homebrewUpgrade: "Update",
        homebrewUpgradeAll: "Update all",
        homebrewUpdateHomebrew: "Update Homebrew",
        homebrewAllPackages: "packages",
        homebrewOpenTerminal: "Open terminal",
        homebrewCancelOperation: "Cancel",
        homebrewClearLog: "Clear log",
        homebrewLastLogView: "View last log",
        homebrewLastLogHide: "Hide last log",
        homebrewLogTitle: "Log",
        homebrewVersion: "Version",
        homebrewDescription: "Type",
        homebrewHomepage: "Open website",
        homebrewPopularity: "Popularity",
        homebrewPopularityFormat: "%@ installs in %@ days",
        homebrewInstalledBadge: "Installed",
        homebrewNotInstalledBadge: "Not installed",
        homebrewUpdates: "Updates",
        homebrewUpdateAvailableBadge: "Update available",
        homebrewLatestVersion: "Latest",
        homebrewConfirmInstallTitle: "Install with Homebrew?",
        homebrewConfirmInstallBodyFormat: "Homebrew will download and install %@. Dependencies may also be installed.",
        homebrewConfirmUninstallTitle: "Uninstall with Homebrew?",
        homebrewConfirmUninstallBodyFormat: "Homebrew will uninstall %@. Configuration files may remain on the system.",
        homebrewConfirmUpgradeTitle: "Update with Homebrew?",
        homebrewConfirmUpgradeBodyFormat: "Homebrew will download and apply the latest version of %@. Dependencies may also be updated.",
        homebrewConfirmUpgradeAllTitle: "Update all with Homebrew?",
        homebrewConfirmUpgradeAllBody: "Homebrew will download and apply the latest versions for packages with updates available. Dependencies may also be updated.",
        homebrewConfirmUpdateHomebrewTitle: "Update Homebrew?",
        homebrewConfirmUpdateHomebrewBody: "Homebrew will fetch the latest information and then reload your packages.",
        homebrewTerminalFallback: "This operation needs your terminal to ask for the administrator password. Vorssaint does not capture passwords.",
        homebrewLoading: "Loading…",
        homebrewSearchEmpty: "No results",
        homebrewOperationInstallFormat: "Installing %@",
        homebrewOperationUninstallFormat: "Uninstalling %@",
        homebrewOperationUpgradeFormat: "Updating %@",
        homebrewOperationUpgradeAll: "Updating packages",
        homebrewOperationUpdateHomebrew: "Updating Homebrew",
        homebrewOperationInstalledFormat: "%@ installed.",
        homebrewOperationUninstalledFormat: "%@ uninstalled.",
        homebrewOperationUpgradedFormat: "%@ updated.",
        homebrewOperationUpgradedAll: "Packages updated.",
        homebrewOperationUpdatedHomebrew: "Homebrew updated.",
        homebrewOperationFailedFormat: "Could not finish %@.",
        homebrewOperationCancelled: "Operation cancelled.",
        homebrewOperationPreparing: "Preparing…",
        homebrewOperationDownloading: "Downloading files…",
        homebrewOperationInstalling: "Installing files…",
        homebrewOperationUninstalling: "Removing files…",
        homebrewOperationUpgrading: "Updating files…",
        homebrewOperationFinalizing: "Finishing…",
        homebrewOperationRefreshing: "Refreshing list…",
        homebrewOperationTerminal: "Continue in your terminal.",
        homebrewOperationElapsedFormat: "%@ elapsed",
        homebrewOperationShowDetails: "Show details",
        homebrewOperationHideDetails: "Hide details",
        homebrewOperationTechnicalLog: "Technical details",
        homebrewOperationProgressUnknown: "Homebrew has not reported a percentage yet.",

        mediaName: "Media",
        mediaEnableCaption: "Compress videos, convert and process images, make GIFs and extract text locally.",
        mediaLocalNote: "Local. No network.",
        mediaToolVideo: "Video",
        mediaToolGIF: "GIF",
        mediaToolImage: "Image",
        mediaToolText: "Text",
        mediaSelectFile: "Choose file",
        mediaDropHint: "Drop a file here or click to choose one.",
        mediaOutput: "Output",
        mediaOutputAutomatic: "Automatic",
        mediaChooseOutput: "Destination",
        mediaStartVideo: "Compress video",
        mediaStartGIF: "Make GIF",
        mediaStartImage: "Process image",
        mediaStartConvertPDF: "Convert to PDF",
        mediaStartText: "Extract text",
        mediaCancel: "Cancel",
        mediaStartTime: "Start",
        mediaEndTime: "End",
        mediaQuality: "Compression",
        mediaCompressionLow: "Low",
        mediaCompressionMedium: "Medium",
        mediaCompressionHigh: "High",
        mediaCompressionLowDescription: "High quality, large file size",
        mediaCompressionMediumDescription: "Balanced quality and file size",
        mediaCompressionHighDescription: "Low quality, small file size",
        mediaMaxSize: "Size",
        mediaSizingResolution: "Resolution",
        mediaSizingFileSize: "File size",
        mediaTargetSize: "Target size",
        mediaTargetSizeHint: "Resolution adapts to stay under the limit.",
        mediaErrorTargetTooSmall: "Target size too small for this clip. Trim it or raise the limit.",
        mediaMegabytesSuffix: " MB",
        mediaWidth: "Width",
        mediaFPS: "FPS",
        mediaKeepAudio: "Keep audio",
        mediaCodec: "Codec",
        mediaFormat: "Format",
        mediaStripMetadata: "Remove metadata",
        mediaLoopGIF: "Loop GIF",
        mediaOCRMode: "OCR",
        mediaOCRAccurate: "Accurate",
        mediaOCRFast: "Fast",
        mediaLanguageCorrection: "Language correction",
        mediaTextOutputNote: "Extracted text can be copied and saved as TXT.",
        mediaRunning: "Processing",
        mediaCompleted: "Done",
        mediaCancelled: "Cancelled.",
        mediaOpenInFinder: "Show",
        mediaCopyText: "Copy text",
        mediaRunAgain: "Run again",
        mediaEmptyText: "No text found.",
        mediaResultSavedFormat: "Saved as %@",
        mediaResultSizeFormat: "%@ to %@",
        mediaResultGrewCaption: "The converted file came out larger than the original.",
        mediaErrorNoFile: "Choose a file first.",
        mediaErrorNoVideo: "This file has no video track.",
        mediaErrorSameOutput: "Choose a destination different from the original file.",
        mediaErrorUnsupported: "Format not supported by macOS.",

        shelfName: "Shelf",
        shelfEnable: "Temporary area for dragging files",
        shelfEnableCaption: "A floating spot to gather files, images and text, then drag them anywhere later.",
        shelfHowTitle: "How to use",
        shelfStep1: "Open it with the shortcut, or by shaking the mouse during a drag.",
        shelfStep2: "Drop files, images, links or text onto it to hold them.",
        shelfStep3: "Drag each item back out to any app when you need it.",
        shelfShakeToggle: "Open by shaking the mouse while dragging",
        shelfShakeCaption: "Shake the pointer quickly while holding an item to summon it near the cursor.",
        shelfShiftToggle: "Open by pressing Shift while dragging",
        shelfShiftCaption: "Press Shift while holding an item to summon the shelf near the cursor.",
        shelfDropZoneToggle: "Keep dragged files in the menu bar",
        shelfDropZoneCaption: "While you drag a file, the shelf appears below the menu bar icon. Whatever you drop is kept right there, in a button you shrink and open with a click that goes away once the shelf is empty.",
        shelfDropZoneCaptionTopCenter: "While you drag a file, the shelf appears as a badge at the top center of the screen. Whatever you drop is kept right there, in a badge you open with a click that goes away once the shelf is empty.",
        shelfDropZoneLabel: "Drop here",
        shelfDockPlacement: "Position",
        shelfDockMenuBar: "Below the menu bar icon",
        shelfDockTopCenter: "Top center of the screen",
        shelfDockIslandNote: "The Dynamic Island keeps the top center while it is on.",
        shelfCollapse: "Collapse",
        shelfBehaviorTitle: "After use",
        shelfCloseAfterDrop: "Close after dropping into another app",
        shelfCloseAfterDropCaption: "Closes the shelf when the destination accepts the items. The pin in the panel keeps it open.",
        shelfRemoveAfterDrop: "Remove items after dropping",
        shelfRemoveAfterDropCaption: "Items accepted by another app leave the shelf. Turn this off to keep a copy there. Pinned items always stay.",
        shelfExclusionsTitle: "Automatic exceptions",
        shelfExclusionsEmpty: "No apps added.",
        shelfExclusionsCaption: "Shake and the menu bar drop zone stay off for drags started in these apps. The shortcut and Open now still work.",
        shelfPin: "Keep open",
        shelfUnpin: "Allow closing after use",
        extraBrightnessName: "Extra brightness",
        extraBrightnessCaption: "Uses the display’s HDR headroom to go past the maximum brightness. Uses more battery and the Mac can run warm.",
        extraBrightnessLevelLabel: "Intensity",
        extraBrightnessUnsupported: "Available only on XDR displays, such as the ones on the 14 and 16 inch MacBook Pro.",
        shelfHotkeyLabel: "Shortcut",
        shelfOpenNow: "Open now",
        shelfNoPermission: "Requires no permissions.",
        shelfMenuItem: "Open shelf",
        shelfTitle: "Shelf",
        shelfEmpty: "Drag items here",
        shelfClearAll: "Clear all",
        shelfRemoveSelected: "Remove selected",
        shelfSelectedFormat: "%d selected",
        shelfHint: "Click to select. Drag out to use or right-click for more actions.",
        shelfItemImage: "Image",
        shelfTooltipItemsFormat: "%d items",
        shelfTooltipItemsFew: "%d items",
        shelfTooltipImageSingular: "%d image",
        shelfTooltipImageFew: "%d images",
        shelfTooltipImagePlural: "%d images",
        shelfTooltipFileSingular: "%d file",
        shelfTooltipFileFew: "%d files",
        shelfTooltipFilePlural: "%d files",
        shelfTooltipNoteSingular: "%d note",
        shelfTooltipNoteFew: "%d notes",
        shelfTooltipNotePlural: "%d notes",
        shelfTooltipLinkSingular: "%d link",
        shelfTooltipLinkFew: "%d links",
        shelfTooltipLinkPlural: "%d links",
        shelfActionOpen: "Open",
        shelfActionOpenWith: "Open With",
        shelfActionShare: "Share",
        shelfActionPin: "Pin",
        shelfActionUnpin: "Unpin",

        breakdownMeasuring: "Measuring…",

        mixerSection: "Volume mixer",
        mixerEmpty: "Apps that use audio show up here",
        mixerUnavailable: "Available on macOS 14.4 and later",
        mixerPermissionBody: "To adjust per-app volume, allow “Screen & System Audio Recording” in System Settings. Audio is never recorded.",
        mixerResetTooltip: "Reset to 100%",
        mixerOutputDefault: "Default",
        mixerOutputCurrent: "current",
        mixerOutputUnavailable: "Output unavailable",
        mixerOutputFallback: "Using default until this device returns.",
        mixerBypassedCaption: "This app manages its own audio.",
        mixerOtherAudioName: "Other / System audio",
        mixerOutputTooltip: "Choose output",
        mixerAirPlayChooseSpeaker: "Choose AirPlay speaker…",
        mixerSystemOutputTitle: "Output",
        mixerSystemOutputNoDevices: "No outputs found",
        mixerSystemOutputTooltip: "Choose system output",
        mixerSystemOutputErrorFormat: "Could not switch: %@",
        mixerLowerOnHeadphonesDisconnect: "Lower volume when headphones disconnect",
        mixerLowerOnHeadphonesDisconnectCaption: "Adjusts output when wired or Bluetooth headphones disconnect.",
        mixerHeadphonesDisconnectVolume: "Volume after disconnect",
        preciseVolumeRollerEnable: "Use finer volume steps",
        preciseVolumeRollerCaption: "Turns volume wheels and keys into smaller system volume steps.",
        preciseVolumeRollerTapFailed: "Could not listen for volume keys.",
        soundOutputSwitcherTitle: "Output switcher",
        soundOutputSwitcherEnable: "Switch outputs with shortcut",
        soundOutputSwitcherCaption: "Choose outputs and use the shortcut to move to the next available one.",
        soundOutputSwitcherDevices: "Outputs in cycle",
        soundOutputSwitcherNoAvailableSelection: "Select at least one available output.",
        mixerInputTitle: "Microphone",
        mixerInputNoDevices: "No microphones found",
        mixerInputUnavailable: "Microphone unavailable",
        mixerInputFallback: "Using default until this microphone returns.",
        mixerInputTooltip: "Choose microphone",
        mixerInputErrorFormat: "Could not switch: %@",
        mixerVisibleApps: "Apps in the list",
        mixerAllShown: "All",
        mixerHiddenCountLabel: "Hidden",
        mixerHideFromList: "Hide from the list",
        audioPrioritySection: "Audio priority",
        audioPriorityOutputEnable: "Automatically switch to the highest-priority output",
        audioPriorityInputEnable: "Automatically switch to the highest-priority microphone",
        audioPriorityOutputList: "Output priority",
        audioPriorityInputList: "Microphone priority",
        audioPriorityMoveUp: "Move up",
        audioPriorityMoveDown: "Move down",
        audioPriorityUnavailable: "Unavailable",
        audioPriorityRemove: "Remove",
        audioPriorityCurrent: "Current",
        audioPriorityCaption: "Devices are selected in priority order. When a higher-priority device connects, it becomes active. When the active one disconnects, the next available takes over.",

        updatesSection: "Updates",
        autoCheckToggle: "Check for updates automatically",
        includeBetaUpdatesToggle: "Receive beta updates",
        includeBetaUpdatesCaption: "Beta versions include features in development and may contain bugs or incomplete behavior.",
        betaBadgeLabel: "Beta",
        checkNowButton: "Check now",
        updateChecking: "Checking…",
        updateUpToDate: "You’re on the latest version.",
        updateAvailablePrefix: "Update available:",
        updateInstallButton: "Download and install",
        updateDownloading: "Downloading update…",
        updateInstalling: "Installing and restarting…",
        updateFailedPrefix: "Couldn’t check:",
        updateLastChecked: "Last checked:",
        updateNotifyTitle: "Vorssaint update",
        updateInstallFailedBody: "The update was downloaded but could not be applied. Download the latest version from the GitHub releases page and drag the app over the current one.",
        updateNeedsApplicationsTitle: "Move Vorssaint to Applications",
        updateNeedsApplicationsBody: "The app is running from a place that cannot be updated, such as the disk image or a temporary system location. Drag Vorssaint to the Applications folder, open it from there and try again.",
        menuCheckUpdates: "Check for updates…",

        permissionRequired: "Permission required",
        permissionAccessibility: "Accessibility",
        permissionScreenRecording: "Screen Recording",
        permissionGranted: "Granted",
        permissionMissing: "Not granted",
        permissionOpenSettings: "Open System Settings…",
        permissionRequest: "Grant access",
        permissionRestartNote: "macOS may ask to reopen the app after granting.",
        secureInputTitle: "Secure input is on",
        secureInputHeldFormat: "%@ was the active app when it turned on and may be holding it, so Vorssaint cannot type for you. Dismiss its password field, or quit it, to release it.",
        secureInputUnattributed: "The app holding it cannot be named, so Vorssaint cannot type for you. Dismiss any open password field, or log out and back in, to clear it.",
        secureInputUnidentified: "The app holding it could not be identified, so Vorssaint cannot type for you.",
        secureInputRevealFormat: "Show %@",
        secureInputSwitcherHeldFormat: "%@ was the active app when it turned on and may be holding it. Until it turns off, macOS hides your keystrokes from the switcher and ⌘Tab opens the macOS switcher instead. Dismiss its password field, or quit it, to release it.",
        secureInputSwitcherUnattributed: "The app holding it cannot be named. Until it turns off, macOS hides your keystrokes from the switcher and ⌘Tab opens the macOS switcher instead. Dismiss any open password field, or log out and back in, to clear it.",
        secureInputSwitcherUnidentified: "The app holding it could not be identified. Until it turns off, macOS hides your keystrokes from the switcher and ⌘Tab opens the macOS switcher instead.",

        aboutDescription: "A utility hub for your Mac.\nEnergy, system monitor, scrolling and a window switcher, right in the menu bar.",
        versionPrefix: "Version",
        reviewIntro: "Review introduction",
        reviewHighlights: "Review highlights",
        viewOnGitHub: "View on GitHub",

        obContinue: "Continue",
        obBack: "Back",
        obSkipStep: "Skip this step",
        obStart: "Open Vorssaint",
        obStepWelcomeTitle: "Welcome to Vorssaint",
        obStepWelcomeBody: "A discreet menu bar utility that makes everyday macOS more practical.",
        obWelcomeBullet1Title: "Energy under control",
        obWelcomeBullet1Body: "Keep the Mac awake for as long as you want, even with the lid closed.",
        obWelcomeBullet2Title: "A clear view of the system",
        obWelcomeBullet2Body: "CPU, GPU and battery temperatures, hardware usage and memory pressure in real time.",
        obWelcomeBullet3Title: "Mouse and windows, your way",
        obWelcomeBullet3Body: "Reversed mouse scrolling and a window switcher with thumbnails.",
        obLanguageLabel: "Language",
        obStepAccessibilityTitle: "Accessibility",
        obStepAccessibilityBody: "Needed to invert mouse scrolling and for the window switcher to respond to the keyboard.",
        obAccessibilityWhy: "The app only watches the mouse wheel and the switcher shortcut. Nothing is recorded or sent anywhere.",
        obStepRecordingTitle: "Screen Recording",
        obStepRecordingBody: "Lets the switcher show real window thumbnails instead of icons only.",
        obRecordingWhy: "Thumbnails are generated on the fly, stay in memory and never leave your Mac. Without it, the switcher still works with icons.",
        obStepMonitorTitle: "System monitor",
        obStepMonitorBody: "The panel shows CPU, GPU and battery temperatures, hardware usage and memory pressure.",
        obMonitorNoPermission: "No permission needed. Sensors are read straight from the system.",
        obStepOptionalTitle: "Optional features",
        obStepOptionalBody: "Turn on what you want to use now. Everything can be changed later in Settings.",
        obStepStatusTitle: "Checkup",
        obStepStatusBody: "Make sure everything is ready for the features you want.",
        obStatusRecheck: "Check again",
        obStepDoneTitle: "All set!",
        obStepDoneBody: "Vorssaint is already looking after your Mac.",
        obDoneHint: "Look for the black hole in the menu bar, at the top right of the screen.",
        obWhatsNewTitle: "What’s new in this version",
        obWhatsNewFallback: "This update includes the latest fixes and improvements.",
        obLanguageUpdateTitle: "Now in your language",
        obLanguageUpdateBody: "Vorssaint now speaks several languages. Choose the one you’d like to use; you can change it anytime in Settings.",
        obPurposeTitle: "What brought you here?",
        obPurposeBody: "Choose a ready setup or select exactly what you want to use.",
        obPurposeSkip: "You can add or remove features later in Settings.",

        tabMonitor: "Monitor",
        monitorMenuBarSection: "In the menu bar",
        monitorMenuBarPreview: "Menu bar preview",
        monitorMenuBarCaption: "Choose what appears next to the icon in the menu bar.",
        monitorCombineTemperatures: "Combine usage and temperature",
        monitorCombineTemperaturesCaption: "When usage and temperature for the same item are enabled, show them in one block.",
        monitorSeparateMenuBarMetrics: "Separate metrics into their own items",
        monitorSeparateMenuBarMetricsCaption: "Separates active blocks in the menu bar and keeps usage and temperature together when combine is on.",
        monitorNetworkUploadFirst: "Upload above download",
        monitorShowCPU: "CPU",
        monitorShowMemory: "Memory",
        monitorShowNetwork: "Network",
        monitorShowPowerLabel: "Power",
        monitorIntervalLabel: "Update every",
        monitorInterval1: "1 second",
        monitorInterval2: "2 seconds",
        monitorInterval5: "5 seconds",
        monitorPanelSection: "In the panel",
        panelNavigationMode: "Navigate panel by sections",
        panelNavigationCaption: "Shows one section at a time. Choose List to see everything in one continuous scroll.",
        panelFooterSections: "Sections",
        panelFooterList: "List",
        betaBadge: "BETA",
        betaFeatureWarning: "Beta. You may run into some bugs.",

        networkSection: "Network",
        networkIPAddresses: "IP addresses",
        networkLocalIP: "Local IPv4",
        networkDownload: "Download",
        networkUpload: "Upload",
        networkThisSession: "This session",
        networkMeasuring: "Measuring…",
        networkApps: "Apps using network",
        networkAppsIdle: "No apps using network now",

        diskSection: "Disks",
        diskUsed: "used",
        diskFree: "free",
        diskMenuBarStyleLabel: "Disk display",
        diskMenuBarUsedPercentage: "Used percentage",
        diskMenuBarAvailableSpace: "Available space",
        diskMenuBarUsedSpace: "Used space",
        diskAvailable: "available",
        diskPurgeable: "purgeable",
        diskInternal: "Internal",
        diskExternal: "External",
        diskSelect: "Select disk",
        diskRead: "Read",
        diskWrite: "Write",
        diskSMARTStatus: "Status",
        diskSMARTUnavailable: "SMART unavailable for this disk",
        diskTotalRead: "Total read",
        diskTotalWritten: "Total written",
        diskTemperature: "Temperature",
        diskHealth: "Health",
        diskPowerCycles: "Power cycles",
        diskPowerOnHours: "Power on hours",
        diskUnsafeShutdowns: "Unsafe shutdowns",
        diskMediaErrors: "Media errors",
        diskEject: "Eject",
        diskEjectAll: "Eject all",
        diskEjecting: "Ejecting…",
        diskReadyToRemove: "Ready to remove",
        diskEjectFailed: "Could not eject",
        diskProtectionCaption: "Eject before unplugging.",
        diskNoExternal: "No external disk ready to eject.",
        diskOpenInFinder: "Open",
        diskStorageSettings: "Storage",
        diskNoDisks: "No mounted disks found.",

        powerSection: "Power",
        powerSystem: "System",
        powerAdapter: "Adapter",
        powerBattery: "Battery",
        powerCharging: "Charging",
        powerOnBattery: "On battery",
        powerPluggedIn: "Plugged in",
        powerUnavailable: "Power metrics unavailable on this Mac",
        powerAdapterMaxFormat: "%@ max",
        monitorShowGPU: "GPU",
        monitorShowCPUTemperature: "CPU temperature",
        monitorShowGPUTemperature: "GPU temperature",
        monitorShowBatteryTemperature: "Battery temperature",
        monitorShowPeripheralBattery: "Peripheral battery",
        peripheralBatteryNoDevices: "No devices found",
        monitorGraphsSection: "Graphs",

        updateBannerTitle: "Update available",
        updateBannerAction: "Update",
        obStepMenuBarTitle: "Metrics in the menu bar",
        obStepMenuBarBody: "Pick what to show next to the icon. The preview above updates live.",
        obStepMenuBarNote: "New: Network and Power blocks and graphs in the panel. Fine-tune it all later in Settings › Monitor.",
        monitorMenuBarPresetLabel: "Style",
        menuBarPresetReadable: "Readable",
        menuBarPresetDense: "Dense",
        menuBarSpacingLabel: "Menu bar spacing",
        menuBarSpacingStandard: "Standard",
        menuBarSpacingCompact: "Compact",
        menuBarHideIconToggle: "Hide the app icon while metrics are shown",
        menuBarHideIconCaption: "The icon returns by itself when metrics leave the bar and when there is something to signal (an update ready, “Keep awake” running or the microphone muted).",
        monitorLabelStyleLabel: "Labels",
        menuBarLabelStyleCompact: "Compact",
        menuBarLabelStyleClassic: "Classic",
        monitorMemoryStyleLabel: "Show memory as",
        monitorMemoryPressureDot: "Pressure dot",
        memoryStyleDot: "Dot",
        memoryStylePercent: "%",
        memoryStyleBoth: "Both",
        systemUptime: "Up for",
        batteryCharge: "Charge",
        powerHealth: "Battery health",
        powerCycles: "Cycles",
        speedTestRun: "Speed test",
        speedTestAgain: "Test again",
        speedTestLatency: "Latency",
        speedTestTesting: "Testing…",
        speedTestFailed: "Test failed",

        monitorShowInPanel: "Show in panel",
        disclosureExpanded: "Expanded",
        disclosureCollapsed: "Collapsed",
        panelHideItem: "Hide from panel",
        panelShowItem: "Show in panel",
        panelHiddenItem: "Hidden",
        monitorItemUptime: "Uptime",
        monitorItemNetSpeed: "Live speed",
        monitorItemNetTotals: "Session totals",
        monitorItemNetTest: "Speed test",
        monitorItemDiskUsage: "Disk usage",
        monitorItemDiskActivity: "Live activity",
        monitorItemDiskSMART: "SMART",
        monitorItemDiskProtection: "External protection",
        monitorItemDiskTools: "Tools",
        monitorPanelConfigHint: "Open a block to choose what it shows.",
        monitorOrderHint: "Drag to reorder the panel sections and use the eye to show or hide each one.",
        obStepPanelTitle: "What’s in the panel",
        obStepPanelBody: "Open each block and pick exactly what shows when you click the icon.",
        obStepPanelNavigationTitle: "Section-based panel",
        obStepPanelNavigationBody: "The panel can now show one section at a time. You can switch between Sections and List in Settings.",

        cleaningMenuItem: "Cleaning Mode",
        utilitiesSection: "Utilities",
        quickControlsSection: "Controls",
        panelCategoryWindows: "Windows",
        panelCategoryInput: "Mouse and keyboard",
        panelCategoryFiles: "Files",
        windowMaximizeName: "Maximize windows",
        windowMaximizeCaption: "The green button maximizes without creating another Space.",
        windowMaximizeActiveNow: "Green button override active",
        windowMaximizeNeedsAccessibility: "Needs Accessibility to work.",
        keyDebounceName: "Debounce",
        keyDebounceEnable: "Filter duplicate keys",
        keyDebounceCaption: "Filters very fast duplicate key presses.",
        keyDebounceActiveNow: "Filter active",
        keyDebounceGlobalWindow: "Global window",
        keyDebouncePerKeySection: "Specific keys",
        keyDebouncePerKeyCaption: "Per-key values override the global window. Use 0 ms to stop filtering a key.",
        keyDebounceKeyLabel: "Key",
        keyDebounceWindowLabel: "Window",
        keyDebounceAddKey: "Add key",
        keyDebounceNoOverrides: "No specific keys configured.",
        keyDebounceRemoveKey: "Remove key",
        cleaningPanelCaption: "Locks the keyboard so you can clean safely.",
        cleaningOverlayTitle: "Keyboard locked for cleaning",
        cleaningOverlaySubtitle: "Press Escape 5 times to unlock",
        cleaningOverlayUnlock: "Unlock",
        cleaningOverlayMouseHint: "Your mouse and trackpad still work",
        cleaningKeepScreenVisibleToggle: "Keep screen visible",
        cleaningKeepScreenVisibleCaption: "Shows a discreet indicator in the corner of the screen instead of blacking out content.",
        cleaningStartNow: "Lock keyboard now",
        cleaningNeedsAxTitle: "Accessibility needed",
        cleaningNeedsAxBody: "To lock the keyboard safely, Vorssaint needs Accessibility permission. Grant it in System Settings and try again.",

        tabSupport: "Support",
        shortcutsPageCaption: "Edit every global shortcut from the features installed on this Mac. Inactive shortcuts stay saved but do not run.",
        shortcutsPageTitle: "Keyboard shortcuts",
        settingsSearchPlaceholder: "Search settings",
        donateHeading: "Help Vorssaint keep growing",
        donateMessage: "Vorssaint stays free and local, with no ads or usage tracking. If it helps you, Buy Me a Coffee is the only way to help fund its development.",
        donateButton: "Support on Buy Me a Coffee",
        donateThanks: "Thank you for being here. 🖤",
        supportIntroTitle: "Help Vorssaint keep growing",
        supportIntroMessage: "Vorssaint stays free and local, with no ads or usage tracking. If it helps you, Buy Me a Coffee is the only way to help fund its development.",
        supportIntroStarButton: "Star Vorssaint on GitHub",
        supportIntroStarMessage: "Financial support is never expected. A star on GitHub helps more people discover Vorssaint and makes a real difference to its development.",
        supportIntroStarHint: "A star on GitHub also helps more people find Vorssaint, and it means a lot.",
        supportIntroCoffeeButton: "Support on Buy Me a Coffee",
        supportIntroLaterButton: "Not now",
        supportIntroDoneButton: "Done",
        discordIntroTitle: "The Vorssaint Discord community is just getting started",
        discordIntroMessage: "The Vorssaint community is new and still being built. Join early to meet other users and help build a welcoming space around the app.",
        discordIntroJoinButton: "Join the Discord community",
        communityIntroTitle: "See it before everyone else",
        communityIntroMessage: "People who already followed me on X saw several changes in this update before anyone else. I post previews of what is coming and show how it works, so you already know the basics before the update ships. Follow along and see what comes next!",
        communityIntroFollowButton: "Follow @vorssaint on X",
        homebrewOfficialIntroTitle: "Now in the official Homebrew catalog",
        homebrewOfficialIntroMessage: "Vorssaint can now be installed directly from the official Homebrew catalog.",
        homebrewOfficialIntroInstallLabel: "New installation",
        homebrewOfficialIntroMigrationTitle: "Used the old tap?",
        homebrewOfficialIntroMigrationMessage: "Remove the tap once. The app and your settings stay in place.",
        homebrewOfficialIntroCopyButton: "Copy command",
        updateShowcaseTitle: "What’s new in 3.1.4",
        updateShowcaseMessage: "Take a quick look at the main improvements in this update.",
        updateShowcaseUnavailable: "The video could not load right now. You can still continue.",
        updateShowcaseRestart: "Restart",
        showMenuBarIcon: "Show menu bar icon",
        menuBarIconStillHiddenTitle: "The icon is still hidden",
        menuBarIconStillHiddenBody: "The icon was rebuilt, but macOS did not give it a visible spot. The menu bar is probably out of room: remove some menu bar icons (or close apps with long menus) and try again.",
        menuBarIconManagerHintFormat: "%@ is open and may be keeping the icon in its hidden section. Look for Vorssaint there, or set %@ to always show Vorssaint.",
        menuBarIconDisallowedBody: "macOS is keeping Vorssaint out of the menu bar. Open System Settings > Menu Bar, find Vorssaint in the app list and turn on “Allow in the Menu Bar”. The icon appears as soon as the switch is on.",
        shortcutRecording: "Press the new shortcut",
        shortcutReset: "Reset",
        shortcutNone: "None",
        shortcutClear: "Remove shortcut",
        shortcutInvalid: "Use at least Control, Option or Command with a key.",
        shortcutPressKeys: "Press keys",
        shortcutEscapeHint: "Escape cancels.",
        shortcutDeleteHint: "Delete clears.",
        shortcutNotCaptured: "Nothing was captured. macOS or another app already uses that combination. Try another one.",
        shortcutConflictFormat: "This shortcut is already used by %@.",
        shortcutTakeOverOffer: "macOS uses %@ for one of its own shortcuts.",
        shortcutTakeOverAction: "Take over while Vorssaint runs",
        shortcutTakeOverCaption: "macOS gets the key back whenever Vorssaint is not running or this feature is off.",
        shortcutTakeOverDismiss: "Don’t take over",
        shortcutUnavailable: "macOS rejected this shortcut. Choose another one.",
        shelfShortcutToggle: "Shelf shortcut",
        switcherUsageHintFormat: "Hold %@ to navigate; release to activate the window. Shift or ← goes back; W closes the window; Q quits the app; Esc cancels.",
        musicBlockSection: "Media keys",
        musicBlockTitle: "Stop Music from opening on its own",
        musicBlockCaption: "Blocks the music app opening after a detected media key. Requires Accessibility access. Headphone commands without a detected key are left alone.",
        musicBlockUnavailable: "This protection is unavailable right now. Turn it off and on to try again.",
        musicBlockReplacementLabel: "Open instead",
        musicBlockReplacementNone: "None",
        musicBlockReplacementBlocked: "Music and iTunes are the apps being blocked, so they can’t open instead. Choose another app.",
        musicBlockChooseApp: "Choose app…",
        musicBlockPlayReplacement: "Play after opening replacement",
        cleanerName: "Cleaner",
        cleanerIntroTitle: "Clean up your Mac",
        cleanerIntroCaption: "Scans for leftovers from uninstalled apps, caches, logs and the Trash. You review everything first and removed items go to the Trash.",
        cleanerScan: "Scan",
        cleanerScanning: "Scanning…",
        cleanerCleaning: "Cleaning…",
        cleanerCatLeftovers: "Leftovers from uninstalled apps",
        cleanerCatLoginItems: "Orphaned startup items",
        cleanerCatCaches: "Caches",
        cleanerCatLogs: "Logs",
        cleanerCatDeveloper: "Developer junk",
        cleanerCatTrash: "Trash",
        cleanerLeftoversNote: "Found by analysis and left unchecked. Check the path before ticking.",
        cleanerLoginItemsNote: "Items that need administrator approval stay in place. After an item is removed, you may need to restart your Mac to refresh the list.",
        cleanerTrashNote: "Emptying the Trash is permanent.",
        cleanerCatDeviceBackups: "iPhone backups",
        cleanerDeviceBackupsCaption: "Old iPhone and iPad backups take a big slice of the storage macOS calls Other. Remove only the ones you no longer need; a new backup is made when you plug the device in again.",
        cleanerCatScreenshots: "Forgotten screenshots",
        cleanerScreenshotsCaptionFormat: "Screenshots you have not opened in %d days that still have the name and folder macOS gave them. Ones you renamed or moved never show up here.",
        cleanerScreenshotsSettingCaption: "The scan lists the screenshots you have not opened for this long, unchecked, with their total size.",
        cleanerScreenshotsAfterFormat: "After %d days",
        cleanerNothingFound: "Nothing to clean. Your Mac is tidy.",
        cleanerClean: "Clean",
        cleanerDoneNote: "Items went to the Trash and can be recovered from there.",
        cleanerAgain: "Scan again",
        cleanerRevealInFinder: "Reveal in Finder",
        cleanerPanelCaption: "App leftovers, caches and logs",
        cleanerSafeSection: "Safe cleanup",
        cleanerOptionalSection: "Optional, review first",
        cleanerCatOtherCaches: "Other caches",
        cleanerCachesCaption: "Temporary files apps rebuild on their own.",
        cleanerLogsCaption: "Old diagnostic logs.",
        cleanerDeveloperCaption: "Xcode build and simulator leftovers.",
        cleanerLoginItemsCaption: "Startup entries left by apps that no longer exist.",
        cleanerLeftoversCaption: "Files left behind by apps you uninstalled.",
        cleanerOtherCachesCaption: "Safe to remove, nothing breaks. Apps may open slower once and downloaded content, like offline music, downloads again.",
        cleanerCleanSizeFormat: "Clean %@",
        cleanerScheduleTitle: "Automatic cleanup",
        cleanerScheduleOff: "Off",
        cleanerScheduleDaily: "Daily",
        cleanerScheduleWeekly: "Weekly",
        cleanerScheduleCaption: "Cleans only the safe part on its own at the chosen time and sends everything to the Trash.",
        cleanerScheduleLastFormat: "The last automatic cleanup freed %@.",
        cleanerAutoNotificationFormat: "%@ freed and sent to the Trash.",
        cleanerScheduleNextFormat: "Next cleanup %@.",
        cleanerScheduleRanFormat: "Last automatic cleanup %@.",
        cleanerScheduleNotifyToggle: "Notify when done",
        cleanerNotifDenied: "Vorssaint notifications are turned off in the system.",
        cleanerNotifOpenSettings: "Open Notification Settings…",
        launchAtLoginNeedsApplications: "The app is running from a place that cannot open at login. Drag Vorssaint to the Applications folder, open it from there and turn this on again.",
        launchAtLoginNeedsApproval: "The login item is registered, but macOS still needs your approval. In System Settings, allow Vorssaint to open at login and to run in the background.",
        ocrRemoveLineBreaksToggle: "Remove line breaks",
        ocrRemoveLineBreaksCaption: "Removes line breaks so copied text pastes as one paragraph.",
        ocrQRToggle: "Read QR codes",
        ocrQRCaption: "If the area has a QR code, its content is shown to copy or open.",
        ocrQRCopied: "QR code copied",
        qrResultTitle: "QR code",
        qrResultCopy: "Copy",
        qrResultOpen: "Open link",
        highlightsTitle: "New in this update",
        highlightsTitleClipboardRedesign: "Redesigned clipboard",
        highlightsTitleWindowLayout: "Window Layout",
        highlightsTitleQuitProtection: "Quit and close protection",
        highlightsTitleRecorderBlur: "Recording privacy blur",
        highlightsCaptionDockPreview: "Dock Preview now works with Dock magnification turned on",
        highlightsCaptionScreenshot: "The screenshot tool gained a pixel loupe and QR code reading",
        highlightsCaptionSnippetLibrary: "A searchable snippet menu types any snippet right at your cursor",
        highlightsCaptionCapturePalette: "One shortcut now opens a floating palette for screenshots, recordings, screen text and colors with nearby controls.",
        highlightsCaptionClipboardRedesign: "Clipboard history now opens as a compact palette with uncluttered rows and an on-demand preview for reading or editing the full item.",
        highlightsCaptionWindowLayout: "Position windows with the directional ring using a shortcut and pointer, or drag to screen edges to snap with custom gaps.",
        highlightsCaptionQuitProtection: "Avoid quitting apps or closing windows by accident with a hold, a double press or an extra modifier, customizable per app.",
        highlightsCaptionRecorderBlur: "Hide private details, passwords and sensitive areas anywhere across your recorded video before sharing or exporting.",
        highlightsConfigure: "Set up",
        highlightsTry: "Try it",
        highlightsSeeAll: "See all changes",
        switcherCurrentSpaceOnly: "Show only the current desktop",
        switcherCurrentSpaceOnlyCaption: "Lists windows from the current desktop. Fullscreen windows from other desktops also appear while “Show fullscreen windows” is on.",
        shelfFileMissing: "The file no longer exists",
        previewSizeSmall: "Small",
        mixerSoundEffectsOutputTitle: "System sounds",
        mixerSoundEffectsOutputTooltip: "Choose where alerts and sound effects play",
        monitorOpenActivityMonitor: "Open Activity Monitor",
        dockClickHide: "Click the Dock icon to hide the app",
        dockClickHideCaption: "The active app hides when you click its Dock icon. Click again to bring it back.",
        monitorMemoryMetricLabel: "Measure memory as",
        memoryMetricUsed: "Memory Used",
        memoryMetricApp: "App Memory",
        keepAwakeRightClickToggle: "Right-click the menu bar icon to toggle Keep Awake",
        keepAwakeRightClickToggleCaption: "Replaces the right-click context menu.",
        urlCleanerRulesTitle: "Cleaning rules",
        urlCleanerRulesCaption: "A site attaches these parameters to its own share links to track where the link came from. Switched on, a name is removed when a link is cleaned; switched off, it stays. Names you add can be deleted.",
        urlCleanerRulesCoverageCaption: "The list covers a site’s different share paths (the web page, the app, a live room), which is why it is long; a real link usually carries only two to four of them.",
        urlCleanerRulesAllSites: "All sites",
        urlCleanerRulesCountSingular: "1 parameter",
        urlCleanerRulesCountPluralFormat: "%d parameters",
        urlCleanerRulesAddSite: "Add a site",
        urlCleanerRulesParameterPlaceholder: "Parameter name",
        urlCleanerRulesMatchCaption: "Write the name to the left of the = , like utm_source. A name that matches takes that one parameter out of the link and leaves the rest as it was.",
        urlCleanerRulesAddButton: "Add",
        urlCleanerRulesRemoveButton: "Delete name",
        urlCleanerRulesRemoveSiteButton: "Turn off every rule for this site",
        urlCleanerRulesRestoreSiteButton: "Turn on every rule for this site",
        urlCleanerRemovedFormat: "Removed %@",
        switcherSearchPin: "Pin search with S",
        switcherSearchPinCaption: "S starts a search and pins the switcher open, so typing no longer produces special characters when your shortcut uses ⌥, and a search starting with Q or W no longer closes the window or quits the app by mistake.",
        invertVerticalScroll: "Invert vertical scrolling",
        invertHorizontalScroll: "Invert horizontal scrolling",
        scrollHorizontalName: "Scroll sideways while holding a key",
        zoomSection: "Zoom",
        zoomControlNote: "Control + scroll performs app zoom instead of macOS screen zoom.",
        pinchZoom: "Pinch Zoom",
        scrollHorizontalModifierLabel: "Modifier key",
        scrollHorizontalCommandKey: "Command",
        scrollHorizontalCaption: "Hold only the selected modifier to scroll the vertical mouse wheel horizontally. Other key combinations are unchanged.",
        switcherShowShortcutHints: "Show shortcut hints",
        switcherShowShortcutHintsCaption: "Shows the app and window shortcuts below the icons.",
        uninstallerHomebrewPackageFormat: "%@ will also be removed from Homebrew.",
        uninstallerHomebrewCheckFailed: "Could not verify whether Homebrew manages this app. Refresh to try again, or uninstall it from Homebrew.",
        shelfEdgeToggle: "Open near a screen edge",
        shelfEdgeCaption: "Drag a file toward the screen edge to peek the shelf in. Drop it there, or pull back and it retreats.",
        focusFollowsMouseName: "Focus follows mouse",
        focusFollowsMouseCaption: "Focuses the window under the pointer.",
        focusFollowsMouseDelay: "Hover delay",
        focusFollowsMouseRaise: "Bring the window to the front",
        focusFollowsMouseWaitForStop: "Wait for the pointer to stop",
        switcherMinimizedPlacementLabel: "Minimized windows",
        switcherTreatHiddenAppsLikeMinimized: "Treat hidden apps like minimized windows",
        switcherMinimizedPlacementNormal: "Normal ordering",
        switcherMinimizedPlacementEnd: "Place at end",
        switcherMinimizedPlacementHidden: "Hide",
        switcherShowFullscreenWindows: "Show fullscreen windows",
        switcherScreenPlacementLabel: "Show on",
        switcherScreenPlacementPointer: "Display with the pointer",
        switcherScreenPlacementMenuBar: "Display with the menu bar",
        switcherScreenPlacementActiveWindow: "Display with the active window",
        switcherScreenPlacementCaption: "Which display the switcher opens on when more than one is connected.",
        switcherCurrentDisplayOnly: "Show only the current display",
        switcherCurrentDisplayOnlyCaption: "Lists only windows on the display under the pointer. If that display has no windows, the switcher does not open.",
        smoothScrollResponseLabel: "Response",
        smoothScrollCoastLabel: "Coast",
        mouseAccelerationName: "Disable mouse acceleration",
        mouseAccelerationCaption: "Removes pointer acceleration for connected mice. Your previous setting returns when this is turned off or Vorssaint quits.",
        linearScrollName: "Linear scrolling",
        linearScrollCaption: "Every notch of the mouse wheel scrolls the same distance, no matter how fast it spins. The trackpad is not affected.",
        linearScrollLinesLabel: "Lines per step",
        scrollSpeedName: "Scroll faster while holding a key",
        scrollSpeedCaption: "Hold only the selected modifier while scrolling the mouse wheel to multiply scroll distance. The trackpad is not affected.",
        scrollSpeedMultiplierLabel: "Speed",
        shelfClearOnClose: "Clear when closed",
        shelfClearOnCloseCaption: "Empties the shelf only when you click its close button. Automatic hiding and collapsing keep the items.",
        shelfShortcutFinderSelection: "Add the Finder selection with the shortcut",
        shelfShortcutFinderSelectionCaption: "With Finder in front, the shortcut opens the shelf with the selected files already in it. With nothing selected, it opens as usual.",
        spacesOrderName: "Keep Spaces in a fixed order",
        spacesOrderCaption: "Stops macOS from rearranging Spaces by most recent use, so they stay in the order you set. Your previous setting returns when this is turned off. The Dock may restart once to apply the change.",
        quitAppsName: "Quit apps",
        quitAppsCaption: "Lists your open apps to quit one by one, all at once, or all but the one in front. Always shows the list before anything quits."
    )
}
