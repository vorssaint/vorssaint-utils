// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings page for Icon Changer: pick or drop an app and a custom icon,
/// preview and apply it, and manage customized apps that persist across updates.
struct IconChangerView: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = IconChangerService.shared
    @AppStorage(DefaultsKey.iconChangerAutoReapply) private var autoReapply = true
    @AppStorage(DefaultsKey.iconChangerRefreshDock) private var refreshDock = false

    @State private var selectedAppURL: URL?
    @State private var selectedAppMeta: IconChangerSupport.BundleMetadata?
    @State private var selectedAppIsSystemProtected = false
    @State private var selectedSourceImage: NSImage?
    @State private var selectedPreviewImage: NSImage?
    @State private var roundCorners = false

    @State private var appDropTargeted = false
    @State private var iconDropTargeted = false
    @State private var rowDropTargetID: UUID?
    @State private var showingAppPicker = false
    @State private var showingIconImporter = false
    @State private var changingIconForRule: IconChangerSupport.IconRule?
    @State private var pendingRestore: IconChangerSupport.IconRule?

    private var text: IconChangerStrings { FeatureStrings.iconChanger(l10n.language) }

    private static let allowedIconTypes: [UTType] = [
        .image, .icns, .png, .jpeg, .heic, .tiff, .gif, .pdf, .svg, .applicationBundle,
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerSection
                if let notice = service.lastNotice {
                    noticeBanner(notice)
                }
                composerCard
                customizedAppsCard
                persistenceCard
            }
            .padding(22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            service.refreshStatuses()
        }
        .onDisappear {
            service.clearNotice()
        }
        .sheet(isPresented: $showingAppPicker) {
            AppPickerView(
                canBrowseApplications: true,
                onCancel: { showingAppPicker = false },
                onSelect: { url in
                    showingAppPicker = false
                    selectApp(url)
                }
            )
        }
        .fileImporter(
            isPresented: $showingIconImporter,
            allowedContentTypes: Self.allowedIconTypes
        ) { result in
            guard let url = try? result.get() else {
                changingIconForRule = nil
                return
            }
            if let rule = changingIconForRule {
                changingIconForRule = nil
                service.applyCustomIcon(
                    imageURL: url,
                    toAppAt: URL(fileURLWithPath: rule.appPath, isDirectory: true),
                    roundCorners: rule.roundCorners
                )
            } else {
                selectIconURL(url)
            }
        }
        .alert(
            pendingRestore.map { String(format: text.restoreConfirmTitleFormat, $0.appName) } ?? "",
            isPresented: Binding(get: { pendingRestore != nil }, set: { if !$0 { pendingRestore = nil } }),
            presenting: pendingRestore
        ) { rule in
            Button(l10n.s.uninstallerCancel, role: .cancel) { pendingRestore = nil }
            Button(text.restoreButton, role: .destructive) {
                pendingRestore = nil
                service.restoreOriginalIcon(for: rule.id)
            }
        } message: { _ in
            Text(text.restoreConfirmMessage)
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 10) {
            Image(systemName: AppFeature.iconChanger.symbolName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 30, height: 30)
                .background(Color.accentColor.opacity(0.12),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(text.pageTitle)
                    .font(.title3.weight(.semibold))
                Text(text.composerCaption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
        }
    }

    private func noticeBanner(_ notice: IconChangerService.Notice) -> some View {
        let color: Color = {
            switch notice.kind {
            case .info: return .accentColor
            case .warning: return .orange
            case .error: return .red
            }
        }()
        let symbol: String = {
            switch notice.kind {
            case .info: return "checkmark.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .error: return "xmark.octagon.fill"
            }
        }()
        return HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            Text(notice.message)
                .font(.caption)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button {
                service.clearNotice()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.s.actionClear)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(color.opacity(0.25), lineWidth: 1)
        )
    }

    // MARK: - Composer Card

    private var composerCard: some View {
        SettingsCard(title: text.composerTitle) {
            HStack(spacing: 14) {
                appDropSlot
                Image(systemName: "arrow.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.tertiary)
                iconDropSlot
            }

            if selectedAppIsSystemProtected {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(.orange)
                    Text(text.systemAppWarning)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }

            HStack(spacing: 12) {
                Toggle(text.roundCornersToggle, isOn: $roundCorners)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .onChange(of: roundCorners) { _, _ in
                        rebuildPreview()
                    }
                Spacer(minLength: 8)
                Button {
                    applySelected()
                } label: {
                    if service.isWorking {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(text.applyingLabel)
                        }
                    } else {
                        Label(text.applyButton, systemImage: "checkmark.circle")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canApply || service.isWorking)
            }
            .padding(.top, 4)
        }
    }

    private var appDropSlot: some View {
        VStack(spacing: 10) {
            if let appURL = selectedAppURL {
                let currentIcon = NSWorkspace.shared.icon(forFile: appURL.path)
                Image(nsImage: currentIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 56, height: 56)
                VStack(spacing: 2) {
                    Text(selectedAppMeta?.appName ?? appURL.deletingPathExtension().lastPathComponent)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    if let version = selectedAppMeta?.version {
                        Text(version)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 8) {
                    Button(text.chooseAppButton) { showingAppPicker = true }
                        .controlSize(.small)
                    Button {
                        clearSelectedApp()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(l10n.s.actionClear)
                }
            } else {
                Image(systemName: "app.dashed")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(appDropTargeted ? Color.accentColor : .secondary)
                VStack(spacing: 2) {
                    Text(text.dropAppTitle)
                        .font(.system(size: 12, weight: .semibold))
                    Text(text.dropAppSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Button(text.chooseAppButton) { showingAppPicker = true }
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 146)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(appDropTargeted ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    style: StrokeStyle(lineWidth: 1.5, dash: selectedAppURL == nil ? [6, 5] : [])
                )
                .foregroundStyle(appDropTargeted ? Color.accentColor : Color.secondary.opacity(0.3))
        )
        .onDrop(of: [.fileURL], isTargeted: $appDropTargeted) { providers in
            handleDroppedURL(from: providers) { url in
                selectApp(url)
            }
        }
    }

    private var iconDropSlot: some View {
        VStack(spacing: 10) {
            if let preview = selectedPreviewImage ?? selectedSourceImage {
                Image(nsImage: preview)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                HStack(spacing: 6) {
                    Button(text.chooseIconButton) {
                        changingIconForRule = nil
                        showingIconImporter = true
                    }
                    .controlSize(.small)
                    Button(text.pasteIconButton) { pasteIconFromClipboard() }
                        .controlSize(.small)
                    Button {
                        selectedSourceImage = nil
                        selectedPreviewImage = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(l10n.s.actionClear)
                }
            } else {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(iconDropTargeted ? Color.accentColor : .secondary)
                VStack(spacing: 2) {
                    Text(text.dropIconTitle)
                        .font(.system(size: 12, weight: .semibold))
                    Text(text.dropIconSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                HStack(spacing: 6) {
                    Button(text.chooseIconButton) {
                        changingIconForRule = nil
                        showingIconImporter = true
                    }
                    .controlSize(.small)
                    Button(text.pasteIconButton) { pasteIconFromClipboard() }
                        .controlSize(.small)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 146)
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(iconDropTargeted ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    style: StrokeStyle(lineWidth: 1.5, dash: selectedSourceImage == nil ? [6, 5] : [])
                )
                .foregroundStyle(iconDropTargeted ? Color.accentColor : Color.secondary.opacity(0.3))
        )
        .onDrop(of: [.fileURL, .image], isTargeted: $iconDropTargeted) { providers in
            handleDroppedIcon(from: providers)
        }
    }

    // MARK: - Customized Apps List

    private var customizedAppsCard: some View {
        SettingsCard {
            HStack(spacing: 8) {
                Text(text.customizedAppsTitle)
                    .font(.headline)
                if !service.rules.isEmpty {
                    Text("\(service.rules.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                Spacer(minLength: 8)
                if !service.rules.isEmpty {
                    Button(text.reapplyAllButton) {
                        service.verifyAllRules(force: true, notifyUser: true)
                    }
                    .controlSize(.small)
                    .disabled(service.isWorking)

                    Button(text.refreshDockButton) {
                        service.refreshDock()
                    }
                    .controlSize(.small)
                    .help(text.refreshDockHelp)
                    .disabled(service.isWorking)
                }
            }

            if service.rules.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text(text.emptyTitle)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(text.emptyCaption)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(service.rules.enumerated()), id: \.element.id) { index, rule in
                        if index > 0 {
                            Divider().padding(.vertical, 8)
                        }
                        ruleRow(rule)
                    }
                }
            }
        }
    }

    private func ruleRow(_ rule: IconChangerSupport.IconRule) -> some View {
        let status = service.statuses[rule.id] ?? .active
        let isTargeted = rowDropTargetID == rule.id
        return HStack(spacing: 12) {
            Group {
                if let customIcon = service.cachedPreviewImage(for: rule) {
                    Image(nsImage: customIcon)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: rule.appPath))
                        .resizable()
                        .interpolation(.high)
                }
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.appName)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    if let version = rule.appliedBundleVersion {
                        Text(version)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                    statusBadge(for: rule, status: status)
                }
                Text((rule.appPath as NSString).abbreviatingWithTildeInPath)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if status == .permissionDenied {
                    Button(text.openAppManagementButton) {
                        Permissions.shared.openAppManagementSettings()
                    }
                    .controlSize(.small)
                }
                Button(text.changeIconButton) {
                    changingIconForRule = rule
                    showingIconImporter = true
                }
                .controlSize(.small)
                .disabled(service.isWorking)

                Button {
                    service.verifyRule(id: rule.id, force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .controlSize(.small)
                .help(text.reapplyButton)
                .accessibilityLabel(text.reapplyButton)
                .disabled(service.isWorking)

                Button(role: .destructive) {
                    pendingRestore = rule
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .controlSize(.small)
                .help(text.restoreButton)
                .accessibilityLabel(text.restoreButton)
                .disabled(service.isWorking)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.10) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(isTargeted ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
        .onDrop(of: [.fileURL], isTargeted: Binding(
            get: { rowDropTargetID == rule.id },
            set: { active in rowDropTargetID = active ? rule.id : (rowDropTargetID == rule.id ? nil : rowDropTargetID) }
        )) { providers in
            handleDroppedURL(from: providers) { url in
                service.applyCustomIcon(
                    imageURL: url,
                    toAppAt: URL(fileURLWithPath: rule.appPath, isDirectory: true),
                    roundCorners: rule.roundCorners
                )
            }
        }
    }

    @ViewBuilder
    private func statusBadge(for rule: IconChangerSupport.IconRule,
                             status: IconChangerSupport.RuleStatus) -> some View {
        let (label, color): (String, Color) = {
            switch status {
            case .active:
                if rule.reapplyCount == 1 {
                    return (text.statusKeptOne, .green)
                } else if rule.reapplyCount > 1 {
                    return (String(format: text.statusKeptFormat, rule.reapplyCount), .green)
                }
                return (text.statusActive, .green)
            case .needsReapply:
                return (text.statusNeedsReapply, .orange)
            case .appMissing:
                return (text.statusAppMissing, .secondary)
            case .systemProtected:
                return (text.statusPermissionNeeded, .orange)
            case .permissionDenied:
                return (text.statusPermissionNeeded, .red)
            case .iconFileMissing:
                return (text.statusIconMissing, .red)
            }
        }()
        Text(label)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.12), in: Capsule())
    }

    // MARK: - Persistence Card

    private var persistenceCard: some View {
        SettingsCard(title: text.behaviorTitle) {
            SettingsRow(
                symbol: "arrow.triangle.2.circlepath",
                title: text.autoReapplyTitle,
                caption: text.autoReapplyCaption
            ) {
                Toggle("", isOn: $autoReapply)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: autoReapply) { _, _ in
                        IconChangerService.shared.syncWithPreferences()
                    }
            }

            Divider()

            SettingsRow(
                symbol: "dock.rectangle",
                title: text.refreshDockToggleTitle,
                caption: text.refreshDockToggleCaption
            ) {
                Toggle("", isOn: $refreshDock)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }
        }
    }

    // MARK: - Selection Helpers

    private var canApply: Bool {
        selectedAppURL != nil && !selectedAppIsSystemProtected && selectedSourceImage != nil
    }

    private func clearSelectedApp() {
        selectedAppURL = nil
        selectedAppMeta = nil
        selectedAppIsSystemProtected = false
    }

    private func selectApp(_ url: URL) {
        service.clearNotice()
        let result = IconChangerSupport.validateAppBundle(at: url)
        switch result {
        case .success(let meta):
            selectedAppURL = URL(fileURLWithPath: meta.appPath, isDirectory: true)
            selectedAppMeta = meta
            selectedAppIsSystemProtected = false
        case .failure(.systemProtected):
            selectedAppURL = url.standardizedFileURL
            selectedAppMeta = nil
            selectedAppIsSystemProtected = true
        case .failure(.notAnApp):
            service.reportNotice(kind: .error, message: text.errorNotAnApp)
        }
    }

    private func selectIconURL(_ url: URL) {
        service.clearNotice()
        guard let image = IconChangerSupport.loadSourceImage(from: url) else {
            selectedSourceImage = nil
            selectedPreviewImage = nil
            service.reportNotice(kind: .error, message: text.errorInvalidImage)
            return
        }
        selectedSourceImage = image
        rebuildPreview()
    }

    private func pasteIconFromClipboard() {
        service.clearNotice()
        let pb = NSPasteboard.general
        if let image = NSImage(pasteboard: pb), image.size.width > 0 && image.size.height > 0 {
            selectedSourceImage = image
            rebuildPreview()
            return
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first,
           let image = IconChangerSupport.loadSourceImage(from: first) {
            selectedSourceImage = image
            rebuildPreview()
            return
        }
        NSSound.beep()
        service.reportNotice(kind: .warning, message: text.errorNoClipboardImage)
    }

    private func rebuildPreview() {
        guard let source = selectedSourceImage else {
            selectedPreviewImage = nil
            return
        }
        if let data = IconChangerSupport.prepareIconPNGData(from: source, roundCorners: roundCorners, pixelSize: 256),
           let rendered = NSImage(data: data) {
            selectedPreviewImage = rendered
        } else {
            selectedPreviewImage = source
        }
    }

    private func applySelected() {
        guard let appURL = selectedAppURL, let sourceImage = selectedSourceImage else { return }
        service.applyCustomIcon(nsImage: sourceImage, toAppAt: appURL, roundCorners: roundCorners)
    }

    private func handleDroppedURL(from providers: [NSItemProvider], onURL: @escaping (URL) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) })
        else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let direct = item as? URL {
                url = direct
            } else {
                url = nil
            }
            guard let url else { return }
            DispatchQueue.main.async {
                onURL(url)
            }
        }
        return true
    }

    private func handleDroppedIcon(from providers: [NSItemProvider]) -> Bool {
        if handleDroppedURL(from: providers, onURL: { url in selectIconURL(url) }) {
            return true
        }
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) })
        else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
            guard let data, let image = NSImage(data: data) else { return }
            DispatchQueue.main.async {
                self.selectedSourceImage = image
                self.rebuildPreview()
            }
        }
        return true
    }
}
