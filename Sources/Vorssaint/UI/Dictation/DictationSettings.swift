// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct DictationSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var dictation = DictationService.shared
    @AppStorage(DefaultsKey.dictationShortcutEnabled) private var shortcutEnabled = true
    @AppStorage(DefaultsKey.dictationModelVariant) private var modelVariant =
        DictationSupport.ModelChoice.baseEn.rawValue
    @AppStorage(DefaultsKey.dictationActivationMode) private var activationModeRaw =
        DictationSupport.ActivationMode.hold.rawValue
    @AppStorage(DefaultsKey.dictationAutomaticPunctuation) private var automaticPunctuation = true

    private var strings: DictationFeatureStrings { FeatureStrings.dictation(l10n.language) }

    var body: some View {
        Form {
            Section {
                Text(strings.settingsIntro)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle(strings.shortcutToggle, isOn: $shortcutEnabled)
                    .onChange(of: shortcutEnabled) { _, _ in
                        DictationService.shared.syncWithPreferences()
                    }
                ShortcutPreferenceRow(role: .dictation, isEnabled: shortcutEnabled) {
                    DictationService.shared.syncWithPreferences()
                }
                if shortcutEnabled, dictation.shortcutRegistrationFailed {
                    Text(l10n.s.shortcutUnavailable)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text(strings.shortcutSection)
            }

            Section {
                Text(strings.activationCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker(selection: $activationModeRaw) {
                    Text(strings.activationHold)
                        .tag(DictationSupport.ActivationMode.hold.rawValue)
                    Text(strings.activationToggle)
                        .tag(DictationSupport.ActivationMode.toggle.rawValue)
                } label: {
                    Text(strings.activationSection)
                }
                .pickerStyle(.inline)
                .onChange(of: activationModeRaw) { _, _ in
                    DictationService.shared.syncWithPreferences()
                }

                Text(activationModeRaw == DictationSupport.ActivationMode.toggle.rawValue
                     ? strings.activationToggleDetail
                     : strings.activationHoldDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(strings.activationSection)
            }

            Section {
                Toggle(strings.automaticPunctuation, isOn: $automaticPunctuation)
                Text(strings.automaticPunctuationCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text(strings.transcriptSection)
            }

            Section {
                Text(strings.modelEnglishCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(DictationSupport.ModelChoice.englishOnly) { choice in
                    modelRow(choice)
                }
            } header: {
                Text(strings.modelEnglishSection)
            }

            Section {
                Text(strings.modelMultilingualCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                ForEach(DictationSupport.ModelChoice.multilingual) { choice in
                    modelRow(choice)
                }

                if case .loading = dictation.modelState {
                    Label(strings.modelLoading, systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button(strings.clearModels, role: .destructive) {
                    DictationService.shared.clearDownloadedModels()
                }
                .disabled(dictation.modelState.isBusy || dictation.downloadedVariants.isEmpty)
            } header: {
                Text(strings.modelMultilingualSection)
            }

            Section {
                PermissionRow(kind: .microphone)
                PermissionRow(kind: .accessibility)
                Text(strings.privacyNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Text(strings.permissionsSection)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            DictationService.shared.refreshDownloadedVariants()
        }
    }

    @ViewBuilder
    private func modelRow(_ choice: DictationSupport.ModelChoice) -> some View {
        let selected = dictation.selectedVariant == choice
        let downloaded = dictation.isModelDownloaded(choice)
        let downloading = dictation.activeDownloadVariant == choice
            || (selected && dictation.modelState.isDownloading)
        let showEnglishMismatch = selected
            && !choice.isMultilingual
            && DictationSupport.whisperLanguageCode(for: l10n.language) != "en"

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(dictation.title(for: choice, strings: strings))
                            .font(.body.weight(.semibold))
                        Text(choice.approximateDownloadSize)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        badge(for: choice)
                        if selected {
                            Text(strings.modelInUse)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.accentColor.opacity(0.16)))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    Text(dictation.detail(for: choice, strings: strings))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Label(
                        downloaded ? strings.modelDownloaded : strings.modelNotDownloaded,
                        systemImage: downloaded ? "checkmark.circle.fill" : "arrow.down.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(downloaded ? Color.secondary : Color.orange)

                    if showEnglishMismatch {
                        Text(strings.modelEnglishOnlyWarning)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 6) {
                    if downloading {
                        ProgressView(value: dictation.downloadProgress)
                            .frame(width: 96)
                        Text(strings.downloadingModel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if !downloaded {
                        Button(strings.downloadModel) {
                            modelVariant = choice.rawValue
                            DictationService.shared.selectModel(choice, loadIfPresent: false)
                            DictationService.shared.prepareModel(choice, download: true)
                        }
                        .disabled(dictation.modelState.isBusy)
                    }

                    if downloaded {
                        Button(selected ? strings.modelInUse : strings.modelUse) {
                            modelVariant = choice.rawValue
                            DictationService.shared.selectModel(choice)
                        }
                        .disabled(selected || dictation.modelState.isBusy)
                    }
                }
            }

            if downloading {
                Text(strings.modelDownloading)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func badge(for choice: DictationSupport.ModelChoice) -> some View {
        if choice == .baseEn {
            Text(strings.modelRecommendedBadge)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.green.opacity(0.16)))
                .foregroundStyle(Color.green)
        } else if !choice.isMultilingual {
            Text(strings.modelEnglishBadge)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.orange.opacity(0.16)))
                .foregroundStyle(Color.orange)
        } else {
            Text(strings.modelMultilingualBadge)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.primary.opacity(0.08)))
                .foregroundStyle(.secondary)
        }
    }
}

private extension DictationSupport.ModelState {
    var isDownloading: Bool {
        if case .downloading = self { return true }
        return false
    }
}
