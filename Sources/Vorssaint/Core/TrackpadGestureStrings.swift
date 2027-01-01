// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct TrackpadGestureStrings {
    let pageTitle: String
    let pageDescription: String
    let hubDescription: String
    let enableToggle: String
    let enableCaption: String
    let activeNow: String
    let touchDeviceMissing: String
    let fingersSegmentFormat: String
    let useFingerCountToggle: String
    let reservedByMacOS: String
    let actionNone: String
    let customShortcut: String
    let recordShortcutTitle: String
    let clearShortcut: String
    let sensitivityTitle: String
    let sensitivityLow: String
    let sensitivityMedium: String
    let sensitivityHigh: String
    let advancedSection: String
    let resetDefaults: String
    let openTrackpadSettings: String

    // Continuous gestures
    let continuousSectionTitle: String
    let continuousSectionCaption: String
    let continuousHorizontal: String
    let continuousVertical: String
    let continuousVerticalSplit: String
    let continuousLeftHalf: String
    let continuousRightHalf: String
    let continuousWholePad: String
    let continuousActionSwitcher: String
    let continuousActionVolume: String
    let continuousActionBrightness: String
    let overriddenByContinuous: String

    // Gestures
    let swipeLeft: String
    let swipeRight: String
    let swipeUp: String
    let swipeDown: String
    let pinchIn: String
    let pinchOut: String
    let singleTap: String
    let doubleTap: String
    let longTap: String

    // Action categories
    let categoryAppsWindows: String
    let categorySpaces: String
    let categoryNavigation: String
    let categoryToolsMedia: String

    // Actions
    let actionNextApp: String
    let actionPreviousApp: String
    let actionNextWindowOfApp: String
    let actionMissionControl: String
    let actionAppExpose: String
    let actionShowDesktop: String
    let actionMinimizeWindow: String
    let actionToggleFullscreen: String
    let actionCloseWindow: String
    let actionSpaceLeft: String
    let actionSpaceRight: String
    let actionNavigateBack: String
    let actionNavigateForward: String
    let actionPreviousTab: String
    let actionNextTab: String
    let actionNewTab: String
    let actionReopenClosedTab: String
    let actionCommandBar: String
    let actionRadialMenu: String
    let actionScreenshot: String
    let actionClipboardHistory: String
    let actionPlayPause: String
    let actionVolumeUp: String
    let actionVolumeDown: String
    let actionMuteAudio: String
    let actionMicMute: String

    // Conflicts
    let conflictThreeFingerDrag: String
    let conflictThreeFingerSwipe: String
    let conflictFourFingerSwipe: String
    let conflictMiddleClickTapFormat: String
    let conflictRadialMenuTap: String

    func fingersLabel(_ fingers: TrackpadFingerCount) -> String {
        String(format: fingersSegmentFormat, fingers.rawValue)
    }

    func gestureTitle(_ kind: TrackpadGestureKind) -> String {
        switch kind {
        case .swipeLeft: return swipeLeft
        case .swipeRight: return swipeRight
        case .swipeUp: return swipeUp
        case .swipeDown: return swipeDown
        case .pinchIn: return pinchIn
        case .pinchOut: return pinchOut
        case .singleTap: return singleTap
        case .doubleTap: return doubleTap
        case .longTap: return longTap
        }
    }

    func categoryTitle(_ category: TrackpadGestureActionCategory) -> String {
        switch category {
        case .appsAndWindows: return categoryAppsWindows
        case .spaces: return categorySpaces
        case .navigation: return categoryNavigation
        case .toolsAndMedia: return categoryToolsMedia
        }
    }

    func actionTitle(_ action: TrackpadGestureAction) -> String {
        switch action {
        case .none: return actionNone
        case .nextApp: return actionNextApp
        case .previousApp: return actionPreviousApp
        case .nextWindowOfApp: return actionNextWindowOfApp
        case .missionControl: return actionMissionControl
        case .appExpose: return actionAppExpose
        case .showDesktop: return actionShowDesktop
        case .minimizeWindow: return actionMinimizeWindow
        case .toggleFullscreen: return actionToggleFullscreen
        case .closeWindow: return actionCloseWindow
        case .spaceLeft: return actionSpaceLeft
        case .spaceRight: return actionSpaceRight
        case .navigateBack: return actionNavigateBack
        case .navigateForward: return actionNavigateForward
        case .previousTab: return actionPreviousTab
        case .nextTab: return actionNextTab
        case .newTab: return actionNewTab
        case .reopenClosedTab: return actionReopenClosedTab
        case .commandBar: return actionCommandBar
        case .radialMenu: return actionRadialMenu
        case .screenshot: return actionScreenshot
        case .clipboardHistory: return actionClipboardHistory
        case .playPause: return actionPlayPause
        case .volumeUp: return actionVolumeUp
        case .volumeDown: return actionVolumeDown
        case .muteAudio: return actionMuteAudio
        case .micMute: return actionMicMute
        case .shortcut(let shortcut): return shortcut.displayString
        }
    }

    func sensitivityTitle(_ sensitivity: TrackpadGestureSensitivity) -> String {
        switch sensitivity {
        case .low: return sensitivityLow
        case .medium: return sensitivityMedium
        case .high: return sensitivityHigh
        }
    }

    func continuousActionTitle(_ action: TrackpadContinuousAction) -> String {
        switch action {
        case .none: return actionNone
        case .switcher: return continuousActionSwitcher
        case .volume: return continuousActionVolume
        case .brightness: return continuousActionBrightness
        }
    }

    func conflictMessage(_ conflict: TrackpadGestureConflict) -> String {
        switch conflict {
        case .systemThreeFingerDrag: return conflictThreeFingerDrag
        case .systemThreeFingerSwipe: return conflictThreeFingerSwipe
        case .systemFourFingerSwipe: return conflictFourFingerSwipe
        case .middleClickTap(let fingers): return String(format: conflictMiddleClickTapFormat, fingers)
        case .radialMenuTap: return conflictRadialMenuTap
        }
    }
}

extension FeatureStrings {
    static func trackpadGestures(_ language: AppLanguage) -> TrackpadGestureStrings {
        switch language {
        case .ru: return .ru
        default: return .enUS
        }
    }
}

extension TrackpadGestureStrings {
    static let enUS = TrackpadGestureStrings(
        pageTitle: "Trackpad Gestures",
        pageDescription: "Assign actions or shortcuts to 2, 3, and 4-finger trackpad gestures anywhere on screen.",
        hubDescription: "Switch apps, run tools, or trigger shortcuts with 2, 3, and 4-finger trackpad gestures.",
        enableToggle: "Enable Trackpad Gestures",
        enableCaption: "Works globally anywhere on screen, including over the desktop and fullscreen apps.",
        activeNow: "Listening to trackpad",
        touchDeviceMissing: "No Apple multitouch trackpad was detected.",
        fingersSegmentFormat: "%d fingers",
        useFingerCountToggle: "Use this finger count",
        reservedByMacOS: "Reserved by macOS scrolling & zooming",
        actionNone: "None",
        customShortcut: "Custom shortcut…",
        recordShortcutTitle: "Press shortcut",
        clearShortcut: "Clear",
        sensitivityTitle: "Gesture sensitivity",
        sensitivityLow: "Low",
        sensitivityMedium: "Medium",
        sensitivityHigh: "High",
        advancedSection: "Advanced",
        resetDefaults: "Reset defaults",
        openTrackpadSettings: "Open Trackpad Settings",
        continuousSectionTitle: "Continuous drag gestures",
        continuousSectionCaption: "Hold and slide continuously along the trackpad; Switcher commits when you lift your fingers.",
        continuousHorizontal: "Horizontal drag (left / right)",
        continuousVertical: "Vertical drag (up / down)",
        continuousVerticalSplit: "Split left and right halves of trackpad",
        continuousLeftHalf: "Left half",
        continuousRightHalf: "Right half",
        continuousWholePad: "Whole trackpad",
        continuousActionSwitcher: "App Switcher (Alt+Tab)",
        continuousActionVolume: "Volume",
        continuousActionBrightness: "Brightness",
        overriddenByContinuous: "Controlled by continuous drag",
        swipeLeft: "Swipe left",
        swipeRight: "Swipe right",
        swipeUp: "Swipe up",
        swipeDown: "Swipe down",
        pinchIn: "Pinch in",
        pinchOut: "Pinch out",
        singleTap: "Single tap",
        doubleTap: "Double tap",
        longTap: "Long tap",
        categoryAppsWindows: "Apps & Windows",
        categorySpaces: "Spaces",
        categoryNavigation: "Navigation & Tabs",
        categoryToolsMedia: "Vorssaint & Media",
        actionNextApp: "Next app",
        actionPreviousApp: "Previous app",
        actionNextWindowOfApp: "Next window of current app",
        actionMissionControl: "Mission Control",
        actionAppExpose: "App Exposé",
        actionShowDesktop: "Show Desktop",
        actionMinimizeWindow: "Minimize window",
        actionToggleFullscreen: "Toggle full screen",
        actionCloseWindow: "Close window",
        actionSpaceLeft: "Previous Space",
        actionSpaceRight: "Next Space",
        actionNavigateBack: "Back",
        actionNavigateForward: "Forward",
        actionPreviousTab: "Previous tab",
        actionNextTab: "Next tab",
        actionNewTab: "New tab",
        actionReopenClosedTab: "Reopen closed tab",
        actionCommandBar: "Command Bar",
        actionRadialMenu: "Radial Menu",
        actionScreenshot: "Screenshot",
        actionClipboardHistory: "Clipboard History",
        actionPlayPause: "Play / Pause",
        actionVolumeUp: "Volume up",
        actionVolumeDown: "Volume down",
        actionMuteAudio: "Mute audio",
        actionMicMute: "Mute microphone",
        conflictThreeFingerDrag: "macOS Three-Finger Drag is enabled in Accessibility settings and may trigger alongside 3-finger gestures.",
        conflictThreeFingerSwipe: "macOS has 3-finger swipes assigned in System Settings › Trackpad. Switch them to 4 fingers or turn them off to avoid double actions.",
        conflictFourFingerSwipe: "macOS has 4-finger swipes assigned in System Settings › Trackpad. Turn them off or move them to 3 fingers to avoid double actions.",
        conflictMiddleClickTapFormat: "Middle Click also uses a %d-finger tap. Both may fire together unless one is changed.",
        conflictRadialMenuTap: "Radial Menu also uses a 4-finger tap. Both may fire together unless one is changed."
    )

    static let ru = TrackpadGestureStrings(
        pageTitle: "Жесты трекпада",
        pageDescription: "Назначьте действия или сочетания клавиш на жесты 2, 3 и 4 пальцами в любой части экрана.",
        hubDescription: "Переключайте приложения, запускайте инструменты и сочетания клавиш жестами 2, 3 и 4 пальцами.",
        enableToggle: "Включить жесты трекпада",
        enableCaption: "Работает глобально в любой части экрана, включая рабочий стол и полноэкранные приложения.",
        activeNow: "Жесты активны",
        touchDeviceMissing: "Трекпад Apple с поддержкой мультитач не обнаружен.",
        fingersSegmentFormat: "%d пальца",
        useFingerCountToggle: "Использовать жесты для этого числа пальцев",
        reservedByMacOS: "Зарезервировано macOS для прокрутки и масштаба",
        actionNone: "Нет",
        customShortcut: "Своё сочетание клавиш…",
        recordShortcutTitle: "Нажмите сочетание",
        clearShortcut: "Очистить",
        sensitivityTitle: "Чувствительность жестов",
        sensitivityLow: "Низкая",
        sensitivityMedium: "Средняя",
        sensitivityHigh: "Высокая",
        advancedSection: "Дополнительно",
        resetDefaults: "Сбросить по умолчанию",
        openTrackpadSettings: "Настройки трекпада macOS",
        continuousSectionTitle: "Непрерывное проведение",
        continuousSectionCaption: "Ведите пальцами по трекпаду — Switcher двигает выбор в реальном времени и открывает приложение при отпускании.",
        continuousHorizontal: "Горизонтальное проведение (влево / вправо)",
        continuousVertical: "Вертикальное проведение (вверх / вниз)",
        continuousVerticalSplit: "Разделить левую и правую половины трекпада",
        continuousLeftHalf: "Левая часть",
        continuousRightHalf: "Правая часть",
        continuousWholePad: "Весь трекпад",
        continuousActionSwitcher: "Переключатель приложений (Alt+Tab)",
        continuousActionVolume: "Громкость",
        continuousActionBrightness: "Яркость",
        overriddenByContinuous: "Управляется непрерывным проведением",
        swipeLeft: "Свайп влево",
        swipeRight: "Свайп вправо",
        swipeUp: "Свайп вверх",
        swipeDown: "Свайп вниз",
        pinchIn: "Сведение (Pinch in)",
        pinchOut: "Разведение (Pinch out)",
        singleTap: "Одиночный тап",
        doubleTap: "Двойной тап",
        longTap: "Долгий тап",
        categoryAppsWindows: "Приложения и окна",
        categorySpaces: "Рабочие столы",
        categoryNavigation: "Навигация и вкладки",
        categoryToolsMedia: "Vorssaint и медиа",
        actionNextApp: "Следующее приложение",
        actionPreviousApp: "Предыдущее приложение",
        actionNextWindowOfApp: "Следующее окно приложения",
        actionMissionControl: "Mission Control",
        actionAppExpose: "App Exposé",
        actionShowDesktop: "Показать рабочий стол",
        actionMinimizeWindow: "Свернуть окно",
        actionToggleFullscreen: "На весь экран",
        actionCloseWindow: "Закрыть окно",
        actionSpaceLeft: "Предыдущий рабочий стол",
        actionSpaceRight: "Следующий рабочий стол",
        actionNavigateBack: "Назад",
        actionNavigateForward: "Вперёд",
        actionPreviousTab: "Предыдущая вкладка",
        actionNextTab: "Следующая вкладка",
        actionNewTab: "Новая вкладка",
        actionReopenClosedTab: "Открыть закрытую вкладку",
        actionCommandBar: "Command Bar",
        actionRadialMenu: "Радиальное меню",
        actionScreenshot: "Скриншот",
        actionClipboardHistory: "История буфера обмена",
        actionPlayPause: "Воспроизведение / Пауза",
        actionVolumeUp: "Громче",
        actionVolumeDown: "Тише",
        actionMuteAudio: "Выключить звук",
        actionMicMute: "Выключить микрофон",
        conflictThreeFingerDrag: "В macOS включено «Перетаскивание тремя пальцами» (Универсальный доступ) — оно может срабатывать одновременно с жестами 3 пальцами.",
        conflictThreeFingerSwipe: "В Системных настройках › Трекпад назначены свайпы 3 пальцами. Переведите их на 4 пальца или отключите, чтобы не было двойных срабатываний.",
        conflictFourFingerSwipe: "В Системных настройках › Трекпад назначены свайпы 4 пальцами. Отключите их или переведите на 3 пальца, чтобы не было двойных срабатываний.",
        conflictMiddleClickTapFormat: "«Средняя кнопка мыши» тоже использует тап %d пальцами — оба действия могут сработать одновременно.",
        conflictRadialMenuTap: "«Радиальное меню» тоже использует тап 4 пальцами — оба действия могут сработать одновременно."
    )
}
