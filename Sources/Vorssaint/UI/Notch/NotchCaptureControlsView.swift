// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

private enum NotchCaptureControl: Hashable {
    case collapse, close, tool(ScreenCaptureTool), systemAudio, microphone, startAudio
}

/// The same selection model drives keyboard shortcuts and the screen overlay.
/// Only the controls change their destination; capture remains in its owner.
struct NotchCaptureControlsView: View {
    @ObservedObject var options: ScreenCaptureSelectionOptions
    let service: NotchService
    let layout: NotchCaptureControlsLayout
    @ObservedObject private var l10n = L10n.shared
    @FocusState private var focusedControl: NotchCaptureControl?

    var body: some View {
        VStack(spacing: NotchCaptureControlsLayout.sectionSpacing) {
            header
                .padding(.horizontal, NotchLayout.horizontalInset)
                .frame(height: layout.headerHeight)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: NotchCaptureControlsLayout.tileMinimumWidth),
                                                        spacing: NotchCaptureControlsLayout.buttonSpacing),
                                      count: layout.toolColumns),
                      spacing: NotchCaptureControlsLayout.buttonSpacing) {
                ForEach(options.displayedTools, id: \.self) { tool in
                    let title = tool.settingsTitle(l10n.s, language: l10n.language)
                    NotchActionTile(symbol: tool.systemImageName, title: title,
                                    titleLines: FeatureStrings.captureTitleLines(title, tool: tool, language: l10n.language),
                                    compactTitle: FeatureStrings.compactCaptureTitle(tool, l10n.language),
                                    active: options.selectedTool == tool) { options.select(tool) }
                        .focused($focusedControl, equals: .tool(tool))
                }
            }
            .padding(.horizontal, NotchCaptureControlsLayout.tileInset)
            if options.selectedTool.capturesAudio {
                NotchRecordingAudioOptions(options: options.recorderAudio,
                                           start: options.selectedTool == .audioRecording ? options.onStartAudio : nil,
                                           focusedControl: $focusedControl)
            }
        }
        .padding(.top, layout.headerTop)
        .foregroundStyle(.white)
        .onChange(of: focusedControl) {
            options.hasFocusedControl = focusedControl != nil
            service.scheduleCaptureControlsCollapse()
        }
        .onDisappear { options.hasFocusedControl = false }
    }

    /// Beside the camera the title and the buttons keep to their own side,
    /// as the open island's header does; otherwise one row holds both.
    @ViewBuilder private var header: some View {
        if layout.cameraGap > 0 {
            HStack(spacing: 0) {
                title
                    .padding(.trailing, NotchCaptureControlsLayout.cameraClearance)
                    .frame(width: layout.sideWidth, alignment: .leading)
                Color.clear.frame(width: layout.cameraGap)
                actions
                    .padding(.leading, NotchCaptureControlsLayout.cameraClearance)
                    .frame(width: layout.sideWidth, alignment: .trailing)
            }
        } else {
            HStack {
                title
                Spacer()
                actions.fixedSize()
            }
        }
    }

    /// The layout measures this title with the same font.
    private var title: some View {
        Text(FeatureStrings.screenshot(l10n.language).screenCaptureTitle)
            .font(Font(NotchCaptureControlsLayout.titleFont as CTFont))
            .lineLimit(1)
    }

    private var actions: some View {
        HStack(spacing: NotchCaptureControlsLayout.buttonSpacing) {
            if options.offersRepeatLastRegion {
                // A narrow side of the camera keeps only the key.
                ViewThatFits(in: .horizontal) {
                    Label("R", systemImage: "rectangle.dashed")
                        .padding(.horizontal, 8)
                    Text("R").frame(width: 28)
                }
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .frame(height: 26)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
            }
            NotchIconButton(symbol: "chevron.up", title: FeatureStrings.notch(l10n.language).collapse,
                            action: service.collapseCaptureControls)
                .focused($focusedControl, equals: .collapse)
            NotchIconButton(symbol: "xmark", title: l10n.s.menuClose, action: service.cancelCaptureControls)
                .focused($focusedControl, equals: .close)
        }
    }
}

private struct NotchRecordingAudioOptions: View {
    @ObservedObject var options: RecorderSelectionAudioOptions
    @ObservedObject private var l10n = L10n.shared
    let start: (() -> Void)?
    var focusedControl: FocusState<NotchCaptureControl?>.Binding
    var body: some View {
        let strings = FeatureStrings.recorder(l10n.language)
        VStack(spacing: NotchCaptureControlsLayout.buttonSpacing) {
            HStack(spacing: 16) {
                Toggle(isOn: $options.systemAudio) {
                    sourceLabel(strings.systemAudioTrackLabel)
                }
                .focused(focusedControl, equals: .systemAudio)
                Toggle(isOn: $options.microphone) {
                    sourceLabel(strings.microphoneTrackLabel)
                }
                .focused(focusedControl, equals: .microphone)
            }
            .frame(height: NotchCaptureControlsLayout.sourceRowHeight)
            if let start {
                Button(action: start) {
                    Label(strings.audioRecordButton, systemImage: "waveform")
                        .lineLimit(2)
                }
                .buttonStyle(.bordered)
                .disabled(!options.hasSource)
                .focused(focusedControl, equals: .startAudio)
                .frame(height: NotchCaptureControlsLayout.startRowHeight)
            }
        }
        .padding(.horizontal, NotchCaptureControlsLayout.tileInset)
        .toggleStyle(.switch)
        .tint(.green)
        .controlSize(.small)
    }

    private func sourceLabel(_ title: String) -> some View {
        Text(title)
            .lineLimit(2)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
