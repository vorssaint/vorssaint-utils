// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

/// Settings > Mouse > Mouse button shortcuts: the switch, one row per mapped
/// button with its recorded combination, and a capture flow that asks for a
/// real press instead of making the user guess button numbers. The Spaces and
/// Mission Control drag (issue #1012) and sideways scrolling while a button is
/// held (issue #4736) live at the bottom of the same card, because they hand a
/// button a job the same way and borrow the same capture.
struct MouseButtonShortcutsSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var permissions = Permissions.shared
    @ObservedObject private var service = MouseButtonShortcutService.shared
    @AppStorage(DefaultsKey.mouseButtonShortcutsEnabled) private var enabled = false
    @AppStorage(DefaultsKey.mouseSpacesGestureEnabled) private var spacesEnabled = false
    @AppStorage(DefaultsKey.mouseSpacesGestureButton) private var spacesButton = 0
    @AppStorage(DefaultsKey.mouseSpacesGestureFollowsDrag) private var spacesFollowsDrag = false
    @AppStorage(DefaultsKey.mouseSidewaysScrollEnabled) private var sidewaysEnabled = false
    @AppStorage(DefaultsKey.mouseSidewaysScrollButton) private var sidewaysButton = 0

    @State private var mappings = MouseButtonShortcutSupport.decode(
        UserDefaults.standard.dictionary(forKey: DefaultsKey.mouseButtonShortcuts) as? [String: String])
    /// A button that was just captured and is waiting for its first key
    /// combination. Nothing persists until the combination lands, so backing
    /// out leaves no half-made row behind.
    @State private var pendingButton: Int64?
    @State private var capturing = false
    @State private var captureFeedback: String?
    @State private var recordingButton: Int64?
    /// The recorder's complaint and the row it belongs to; it stays visible
    /// until that row records again, the same way the shortcut rows behave.
    @State private var recordError: String?
    @State private var recordErrorButton: Int64?
    @State private var spacesCapturing = false
    @State private var spacesFeedback: String?
    @State private var sidewaysCapturing = false
    @State private var sidewaysFeedback: String?

    private var text: MouseButtonFeatureStrings { FeatureStrings.mouseButtons(l10n.language) }

    var body: some View {
        SettingsCard(title: text.pageTitle) {
            SettingsRow(symbol: "computermouse.fill", title: text.enableLabel, caption: text.enableCaption) {
                Toggle(text.enableLabel, isOn: $enabled)
                    .labelsHidden()
                    .onChange(of: enabled) { _, on in
                        if !on { stopCapture() }
                        MouseButtonShortcutService.shared.syncWithPreferences()
                        if on, !permissions.accessibility {
                            permissions.requestAccessibility()
                        }
                    }
            }
            if enabled {
                VStack(alignment: .leading, spacing: 10) {
                    if mappings.isEmpty, pendingButton == nil {
                        Text(text.emptyCaption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(MouseButtonShortcutSupport.sortedButtons(mappings), id: \.self) { button in
                        mappingRow(button, shortcut: mappings[button])
                    }
                    if let pendingButton {
                        mappingRow(pendingButton, shortcut: nil)
                    }
                    captureRow
                }
                .padding(.leading, settingsRowTextInset)
            }
            Divider()
            SettingsRow(symbol: "rectangle.3.group", title: text.spacesEnableLabel,
                        caption: text.spacesEnableCaption) {
                Toggle(text.spacesEnableLabel, isOn: $spacesEnabled)
                    .labelsHidden()
                    .onChange(of: spacesEnabled) { _, on in
                        if !on {
                            stopSpacesCapture()
                            // The row is gone while this switch is off, so a kept
                            // binding could only act invisibly: it would refuse
                            // the button to shortcut capture, then come back dead
                            // under a shortcut recorded meanwhile.
                            spacesButton = 0
                        }
                        MouseButtonShortcutService.shared.syncWithPreferences()
                        if on, !permissions.accessibility {
                            permissions.requestAccessibility()
                        }
                    }
            }
            if spacesEnabled {
                VStack(alignment: .leading, spacing: 10) {
                    spacesRow
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(text.spacesFollowsDragLabel)
                            Text(text.spacesFollowsDragCaption)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 12)
                        Toggle(text.spacesFollowsDragLabel, isOn: $spacesFollowsDrag)
                            .labelsHidden()
                    }
                    if !spacesCommandsAreReachable {
                        Text(text.spacesShortcutsOffNote)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.leading, settingsRowTextInset)
            }
            Divider()
            SettingsRow(symbol: "arrow.left.and.right", title: text.sidewaysEnableLabel,
                        caption: text.sidewaysEnableCaption) {
                Toggle(text.sidewaysEnableLabel, isOn: $sidewaysEnabled)
                    .labelsHidden()
                    .onChange(of: sidewaysEnabled) { _, on in
                        if !on {
                            stopSidewaysCapture()
                            // Same reason as the drag: a hidden binding would
                            // keep refusing its button to the other captures.
                            sidewaysButton = 0
                        }
                        MouseButtonShortcutService.shared.syncWithPreferences()
                        if on, !permissions.accessibility {
                            permissions.requestAccessibility()
                        }
                    }
            }
            if sidewaysEnabled {
                sidewaysRow
                    .padding(.leading, settingsRowTextInset)
            }
            // One exception list for one tap: the service checks these apps
            // before every button branch, so the list must be reachable while
            // any switch keeps that check deciding.
            if enabled || spacesEnabled || sidewaysEnabled {
                MouseExceptionsList(scope: .buttonShortcuts)
            }
        }
        .settingsSectionAnchor(.mouseButtonShortcuts, cornerRadius: 16)
        .onDisappear {
            stopCapture()
            stopSpacesCapture()
            stopSidewaysCapture()
        }
    }

    // MARK: - Rows

    private func mappingRow(_ button: Int64, shortcut: GlobalShortcut?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(MouseButtonShortcutSupport.buttonName(for: button, strings: text))
                Spacer()
                ShortcutRecorderButton(shortcut: shortcut ?? GlobalShortcut.keepAwakeDefault,
                                       isEnabled: true,
                                       waitingTitle: l10n.s.shortcutPressKeys,
                                       emptyTitle: shortcut == nil ? text.setShortcutButton : nil,
                                       notCapturedAction: { setRecordError(l10n.s.shortcutNotCaptured, button) },
                                       recordingChanged: { recording in
                                           recordingButton = recording ? button : nil
                                           if recording { setRecordError(nil, button) }
                                       },
                                       invalidAction: { setRecordError(l10n.s.shortcutInvalid, button) },
                                       captureAction: { save(button: button, shortcut: $0) })
                    .frame(width: 108)
                Button {
                    remove(button)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(text.removeButton)
                .accessibilityLabel(text.removeButton)
            }
            if let recordError, recordErrorButton == button {
                Text(recordError)
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if recordingButton == button {
                Text(ShortcutRecordingCaption.text(l10n.s, canClear: false))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if shortcut != nil, RadialMenuSupport.claimsMouseButton(button) {
                Text(text.rowWheelNote)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private var captureRow: some View {
        if capturing {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    if service.isRunning {
                        Image(systemName: "circle.dashed")
                            .foregroundStyle(.secondary)
                        Text(text.captureWaiting)
                    } else {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                        Text(text.captureBlind)
                    }
                    Spacer()
                    Button(text.captureCancel) { stopCapture() }
                }
                if let captureFeedback {
                    Text(captureFeedback)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Text(text.captureHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .onReceive(service.$lastInputSeen) { seen in
                handleCapture(seen)
            }
        } else {
            Button {
                startCapture()
            } label: {
                Label(text.addButton, systemImage: "plus")
            }
        }
    }

    @ViewBuilder
    private var spacesRow: some View {
        heldButtonRow(capturing: spacesCapturing, feedback: spacesFeedback, button: spacesButton,
                      cancel: stopSpacesCapture,
                      remove: { spacesButton = 0 },
                      pick: startSpacesCapture)
            .onReceive(service.$lastInputSeen) { seen in
                handleSpacesCapture(seen)
            }
    }

    @ViewBuilder
    private var sidewaysRow: some View {
        heldButtonRow(capturing: sidewaysCapturing, feedback: sidewaysFeedback, button: sidewaysButton,
                      cancel: stopSidewaysCapture,
                      remove: { sidewaysButton = 0 },
                      pick: startSidewaysCapture)
            .onReceive(service.$lastInputSeen) { seen in
                handleSidewaysCapture(seen)
            }
    }

    /// The bound button, the capture in progress, or the invitation to pick
    /// one. The same capture the shortcut rows use, so the button is named by
    /// pressing it rather than by counting.
    @ViewBuilder
    private func heldButtonRow(capturing: Bool, feedback: String?, button: Int,
                               cancel: @escaping () -> Void,
                               remove: @escaping () -> Void,
                               pick: @escaping () -> Void) -> some View {
        if capturing {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    if service.isRunning {
                        Image(systemName: "circle.dashed")
                            .foregroundStyle(.secondary)
                        Text(text.spacesCaptureWaiting)
                    } else {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                        Text(text.captureBlind)
                    }
                    Spacer()
                    Button(text.captureCancel, action: cancel)
                }
                if let feedback {
                    Text(feedback)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        } else if button != 0 {
            HStack(spacing: 8) {
                Text(MouseButtonShortcutSupport.buttonName(for: Int64(button), strings: text))
                Spacer()
                Button {
                    remove()
                    MouseButtonShortcutService.shared.syncWithPreferences()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(text.removeButton)
                .accessibilityLabel(text.removeButton)
            }
        } else {
            Button(action: pick) {
                Label(text.spacesPickButton, systemImage: "plus")
            }
        }
    }

    /// Whether the system still has a combination registered for any of the
    /// four commands the drag asks for. With all four switched off there is
    /// nothing left to press, which is worth saying out loud.
    private var spacesCommandsAreReachable: Bool {
        SpaceWindowBridge.spaceShortcut(.left) != nil
            || SpaceWindowBridge.spaceShortcut(.right) != nil
            || SpaceWindowBridge.overviewShortcut(.missionControl) != nil
            || SpaceWindowBridge.overviewShortcut(.appExpose) != nil
    }

    // MARK: - Capture

    private func startCapture() {
        stopSpacesCapture()
        stopSidewaysCapture()
        captureFeedback = nil
        capturing = true
        MouseButtonShortcutService.shared.setCapturing(true)
        if !permissions.accessibility {
            permissions.requestAccessibility()
        }
    }

    private func stopCapture() {
        guard capturing else { return }
        capturing = false
        captureFeedback = nil
        MouseButtonShortcutService.shared.setCapturing(false)
    }

    private func handleCapture(_ seen: Int64?) {
        guard capturing, let seen else { return }
        if !MouseButtonShortcutSupport.canMap(seen) {
            captureFeedback = text.captureUnsupported
        } else if RadialMenuSupport.claimsMouseButton(seen) {
            captureFeedback = text.captureWheel
        } else if mappings[seen] != nil || pendingButton == seen
                    || (spacesEnabled && Int64(spacesButton) == seen)
                    || (sidewaysEnabled && Int64(sidewaysButton) == seen) {
            captureFeedback = text.captureExists
        } else {
            pendingButton = seen
            recordError = nil
            stopCapture()
        }
    }

    private func startSpacesCapture() {
        stopCapture()
        stopSidewaysCapture()
        spacesFeedback = nil
        spacesCapturing = true
        MouseButtonShortcutService.shared.setCapturing(true, forHeldButton: true)
        if !permissions.accessibility {
            permissions.requestAccessibility()
        }
    }

    private func stopSpacesCapture() {
        guard spacesCapturing else { return }
        spacesCapturing = false
        spacesFeedback = nil
        MouseButtonShortcutService.shared.setCapturing(false)
    }

    /// The drag needs a button that can be held and moved, and one no other
    /// mouse feature is already answering for. A refusal explains itself
    /// instead of leaving the press looking ignored.
    private func handleSpacesCapture(_ seen: Int64?) {
        guard spacesCapturing, let seen else { return }
        if !MouseSpacesGestureSupport.canBind(seen) {
            spacesFeedback = text.spacesCaptureUnsupported
        } else if RadialMenuSupport.claimsMouseButton(seen) {
            spacesFeedback = text.captureWheel
        } else if mappings[seen] != nil || pendingButton == seen {
            spacesFeedback = text.spacesCaptureExists
        } else if sidewaysEnabled && Int64(sidewaysButton) == seen {
            spacesFeedback = text.heldButtonTaken
        } else {
            // Set before the capture ends, so the sync that ends it already
            // sees the new button.
            spacesButton = Int(seen)
            stopSpacesCapture()
        }
    }

    private func startSidewaysCapture() {
        stopCapture()
        stopSpacesCapture()
        sidewaysFeedback = nil
        sidewaysCapturing = true
        MouseButtonShortcutService.shared.setCapturing(true, forHeldButton: true)
        if !permissions.accessibility {
            permissions.requestAccessibility()
        }
    }

    private func stopSidewaysCapture() {
        guard sidewaysCapturing else { return }
        sidewaysCapturing = false
        sidewaysFeedback = nil
        MouseButtonShortcutService.shared.setCapturing(false)
    }

    /// Same rules as the drag's capture: a button that can be held, and one
    /// no other mouse feature is answering for.
    private func handleSidewaysCapture(_ seen: Int64?) {
        guard sidewaysCapturing, let seen else { return }
        if !MouseSpacesGestureSupport.canBind(seen) {
            sidewaysFeedback = text.sidewaysCaptureUnsupported
        } else if RadialMenuSupport.claimsMouseButton(seen) {
            sidewaysFeedback = text.captureWheel
        } else if mappings[seen] != nil || pendingButton == seen {
            sidewaysFeedback = text.spacesCaptureExists
        } else if spacesEnabled && Int64(spacesButton) == seen {
            sidewaysFeedback = text.heldButtonTaken
        } else {
            sidewaysButton = Int(seen)
            stopSidewaysCapture()
        }
    }

    // MARK: - Persistence

    private func setRecordError(_ message: String?, _ button: Int64) {
        recordError = message
        recordErrorButton = message == nil ? nil : button
    }

    private func save(button: Int64, shortcut: GlobalShortcut) {
        mappings[button] = shortcut
        if pendingButton == button { pendingButton = nil }
        setRecordError(nil, button)
        persist()
    }

    private func remove(_ button: Int64) {
        if recordErrorButton == button { setRecordError(nil, button) }
        if pendingButton == button {
            pendingButton = nil
            return
        }
        mappings.removeValue(forKey: button)
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(MouseButtonShortcutSupport.encode(mappings),
                                  forKey: DefaultsKey.mouseButtonShortcuts)
        MouseButtonShortcutService.shared.syncWithPreferences()
    }
}
