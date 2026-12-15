// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings page for Icon Changer: pick or drop an app and a custom icon,
/// preview and apply it, and manage customized apps that persist across updates.
struct IconChangerView: View {
    private typealias Support = IconChangerSupport
    private struct SelectedApp {
        let url: URL
        let metadata: Support.BundleMetadata?
        var icon: NSImage
        var isSystemProtected: Bool { metadata == nil }
    }

    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = IconChangerService.shared
    @AppStorage(DefaultsKey.iconChangerAutoReapply) private var autoReapply = true
    @AppStorage(DefaultsKey.iconChangerRefreshDock) private var refreshDock = false

    @State private var selectedApp: SelectedApp?
    @State private var selectedSourceImage: NSImage?
    @State private var selectedPreviewImage: NSImage?
    @State private var roundCorners = false
    @State private var runningAppsTick = 0

    @State private var appDropTargeted = false
    @State private var iconDropTargeted = false
    @State private var rowDropTargetID: UUID?
    @State private var showingAppPicker = false
    @State private var showingIconImporter = false
    @State private var changingIconForRule: Support.IconRule?
    @State private var pendingRestore: Support.IconRule?

    private var text: IconChangerStrings { FeatureStrings.iconChanger(l10n.language) }
    private static let allowedIconTypes: [UTType] = [
        .image, .icns, .png, .jpeg, .heic, .tiff, .gif, .pdf, .svg, .applicationBundle,
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerSection
                if let notice = service.lastNotice { noticeBanner(notice) }
                composerCard
                customizedAppsCard
                persistenceCard
            }
            .padding(22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { service.refreshStatuses() }
        .onDisappear { service.clearNotice() }
        .onChange(of: service.rules) { _, _ in refreshSelectedAppIcon() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in
            runningAppsTick &+= 1
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in
            runningAppsTick &+= 1
        }
        .sheet(isPresented: $showingAppPicker) {
            AppPickerView(canBrowseApplications: true,
                          onCancel: { showingAppPicker = false },
                          onSelect: { showingAppPicker = false; selectApp($0) })
        }
        .fileImporter(isPresented: $showingIconImporter, allowedContentTypes: Self.allowedIconTypes) { result in
            let targetRule = changingIconForRule
            changingIconForRule = nil
            guard let url = try? result.get() else { return }
            if let rule = targetRule {
                service.applyCustomIcon(imageURL: url, toAppAt: URL(fileURLWithPath: rule.appPath, isDirectory: true),
                                        roundCorners: rule.roundCorners)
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
        } message: { _ in Text(text.restoreConfirmMessage) }
    }

    // MARK: - Header & Notice

    private var headerSection: some View {
        HStack(spacing: 10) {
            Image(systemName: AppFeature.iconChanger.symbolName)
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.accentColor)
                .frame(width: 30, height: 30)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(text.pageTitle).font(.title3.weight(.semibold))
                Text(text.composerCaption).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
        }
    }

    private func noticeBanner(_ notice: IconChangerService.Notice) -> some View {
        let (color, symbol): (Color, String) = switch notice.kind {
        case .info: (.accentColor, "checkmark.circle.fill")
        case .warning: (.orange, "exclamationmark.triangle.fill")
        case .error: (.red, "xmark.octagon.fill")
        }
        return HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(notice.message).font(.caption).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let relaunchRuleID = notice.relaunchRuleID {
                Button(text.relaunchButton) { service.relaunchApp(for: relaunchRuleID) }.controlSize(.small)
            }
            Button { service.clearNotice() } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain).accessibilityLabel(l10n.s.actionClear)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(color.opacity(0.25), lineWidth: 1))
    }

    // MARK: - Composer Card

    private var composerCard: some View {
        let canApply = selectedApp?.isSystemProtected == false && selectedSourceImage != nil
        return SettingsCard(title: text.composerTitle) {
            HStack(spacing: 14) {
                appDropSlot
                Image(systemName: "arrow.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(.tertiary)
                iconDropSlot
            }

            if selectedApp?.isSystemProtected == true {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill").foregroundStyle(.orange)
                    Text(text.errorSystemApp).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }

            HStack(spacing: 12) {
                Toggle(text.roundCornersToggle, isOn: $roundCorners)
                    .toggleStyle(.checkbox).font(.caption)
                    .onChange(of: roundCorners) { _, _ in rebuildPreview() }
                Spacer(minLength: 8)
                Button {
                    if let app = selectedApp, !app.isSystemProtected, let img = selectedSourceImage {
                        service.applyCustomIcon(nsImage: img, toAppAt: app.url, roundCorners: roundCorners)
                    }
                } label: {
                    HStack(spacing: 6) {
                        if service.isWorking { ProgressView().controlSize(.small) }
                        else { Image(systemName: "checkmark.circle") }
                        Text(text.applyButton)
                    }
                }
                .buttonStyle(.borderedProminent).disabled(!canApply || service.isWorking)
            }
            .padding(.top, 4)
        }
    }

    private var appDropSlot: some View {
        dropSlot(isTargeted: appDropTargeted, hasValue: selectedApp != nil) {
            if let app = selectedApp {
                Image(nsImage: app.icon).resizable().interpolation(.high).frame(width: 56, height: 56)
                VStack(spacing: 2) {
                    Text(app.metadata?.appName ?? app.url.deletingPathExtension().lastPathComponent)
                        .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    if let version = app.metadata?.version {
                        Text(version).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } else {
                dropPlaceholder(symbol: "app.dashed", title: text.dropAppTitle, subtitle: text.dropAppSubtitle, isTargeted: appDropTargeted)
            }
            HStack(spacing: 8) {
                Button(text.chooseAppButton) { showingAppPicker = true }.controlSize(.small)
                if selectedApp != nil { clearSlotButton { selectedApp = nil } }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $appDropTargeted) { loadDroppedURL(from: $0) { selectApp($0) } }
    }

    private var iconDropSlot: some View {
        dropSlot(isTargeted: iconDropTargeted, hasValue: selectedSourceImage != nil) {
            if let preview = selectedPreviewImage ?? selectedSourceImage {
                Image(nsImage: preview).resizable().interpolation(.high).scaledToFit().frame(width: 56, height: 56)
            } else {
                dropPlaceholder(symbol: "photo.badge.plus", title: text.dropIconTitle, subtitle: text.dropIconSubtitle, isTargeted: iconDropTargeted)
            }
            HStack(spacing: 6) {
                Button(text.chooseIconButton) { changingIconForRule = nil; showingIconImporter = true }.controlSize(.small)
                Button(l10n.s.menuPaste) { pasteIconFromClipboard() }.controlSize(.small)
                if selectedSourceImage != nil { clearSlotButton { setSelectedImage(nil) } }
            }
        }
        .onDrop(of: [.fileURL, .image], isTargeted: $iconDropTargeted) {
            loadDroppedIcon(from: $0, onURL: selectIconURL, onImage: setSelectedImage)
        }
    }

    private func dropSlot<Content: View>(isTargeted: Bool, hasValue: Bool, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 10, content: content)
            .frame(maxWidth: .infinity).frame(minHeight: 146).padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color.primary.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: hasValue ? [] : [6, 5]))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary.opacity(0.3)))
    }

    private func dropPlaceholder(symbol: String, title: String, subtitle: String, isTargeted: Bool) -> some View {
        Group {
            Image(systemName: symbol).font(.system(size: 30, weight: .light))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
            VStack(spacing: 2) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(subtitle).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }

    private func clearSlotButton(action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
            .buttonStyle(.plain).accessibilityLabel(l10n.s.actionClear)
    }

    // MARK: - Customized Apps List

    private var customizedAppsCard: some View {
        _ = runningAppsTick
        let running = NSWorkspace.shared.runningApplications
        let runningBundles = Set(running.compactMap(\.bundleIdentifier))
        let runningPaths = Set(running.compactMap { $0.bundleURL?.standardizedFileURL.path })

        return SettingsCard {
            HStack(spacing: 8) {
                Text(text.customizedAppsTitle).font(.headline)
                if !service.rules.isEmpty {
                    Text("\(service.rules.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1).background(Color.primary.opacity(0.07), in: Capsule())
                    Spacer(minLength: 8)
                    Button(text.reapplyAllButton) { service.verifyAllRules(force: true, notifyUser: true) }
                        .controlSize(.small).disabled(service.isWorking)
                    Button(text.refreshDockButton) { service.refreshDock() }
                        .controlSize(.small).help(text.refreshDockHelp).disabled(service.isWorking)
                } else {
                    Spacer(minLength: 8)
                }
            }

            if service.rules.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "sparkles.rectangle.stack").font(.system(size: 26, weight: .light)).foregroundStyle(.tertiary)
                    Text(text.emptyTitle).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 18)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(service.rules.enumerated()), id: \.element.id) { index, rule in
                        if index > 0 { Divider().padding(.vertical, 8) }
                        let isRunning = rule.bundleID.map(runningBundles.contains) == true
                            || rule.allPaths.contains { runningPaths.contains(Support.normalizedPath($0)) }
                        ruleRow(rule, isRunning: isRunning)
                    }
                }
            }
        }
    }

    private func ruleRow(_ rule: Support.IconRule, isRunning: Bool) -> some View {
        let status = service.statuses[rule.id] ?? .active
        let isTargeted = rowDropTargetID == rule.id
        let preview = service.cachedPreviewImage(for: rule) ?? NSWorkspace.shared.icon(forFile: rule.appPath)
        return HStack(spacing: 12) {
            Image(nsImage: preview).resizable().interpolation(.high).scaledToFit().frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(rule.appName).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if let version = rule.appliedBundleVersion {
                        Text(version).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                    }
                    statusBadge(for: rule, status: status)
                }
                Text((rule.appPath as NSString).abbreviatingWithTildeInPath)
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if status == .permissionDenied {
                    Button(l10n.s.permissionOpenSettings) { Permissions.shared.openAppManagementSettings() }.controlSize(.small)
                }
                if isRunning {
                    Button(text.relaunchButton) { service.relaunchApp(for: rule.id) }.controlSize(.small).disabled(service.isWorking)
                }
                Button(text.changeIconButton) { changingIconForRule = rule; showingIconImporter = true }
                    .controlSize(.small).disabled(service.isWorking)
                Button { service.verifyRule(id: rule.id, force: true) } label: { Image(systemName: "arrow.clockwise") }
                    .controlSize(.small).help(text.reapplyButton).accessibilityLabel(text.reapplyButton).disabled(service.isWorking)
                Button(role: .destructive) { pendingRestore = rule } label: { Image(systemName: "arrow.uturn.backward") }
                    .controlSize(.small).help(text.restoreButton).accessibilityLabel(text.restoreButton).disabled(service.isWorking)
            }
        }
        .padding(.vertical, 4).padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isTargeted ? Color.accentColor.opacity(0.10) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isTargeted ? Color.accentColor : .clear, lineWidth: 1.5))
        .onDrop(of: [.fileURL, .image], isTargeted: Binding(
            get: { rowDropTargetID == rule.id },
            set: { rowDropTargetID = $0 ? rule.id : (rowDropTargetID == rule.id ? nil : rowDropTargetID) }
        )) { providers in
            let appURL = URL(fileURLWithPath: rule.appPath, isDirectory: true)
            return loadDroppedIcon(
                from: providers,
                onURL: { service.applyCustomIcon(imageURL: $0, toAppAt: appURL, roundCorners: rule.roundCorners) },
                onImage: { service.applyCustomIcon(nsImage: $0, toAppAt: appURL, roundCorners: rule.roundCorners) }
            )
        }
    }

    private func statusBadge(for rule: Support.IconRule, status: Support.RuleStatus) -> some View {
        let (label, color): (String, Color) = switch status {
        case .active where rule.reapplyCount == 1: (text.statusKeptOne, .green)
        case .active where rule.reapplyCount > 1: (String(format: text.statusKeptFormat, rule.reapplyCount), .green)
        case .active: (text.statusActive, .green)
        case .needsReapply: (text.statusNeedsReapply, .orange)
        case .appMissing: (text.statusAppMissing, .secondary)
        case .systemProtected: (text.statusPermissionNeeded, .orange)
        case .permissionDenied: (text.statusPermissionNeeded, .red)
        case .iconFileMissing: (text.statusIconMissing, .red)
        }
        return Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 1.5).background(color.opacity(0.12), in: Capsule())
    }

    // MARK: - Persistence Card

    private var persistenceCard: some View {
        SettingsCard(title: text.behaviorTitle) {
            SettingsRow(symbol: "arrow.triangle.2.circlepath", title: text.autoReapplyTitle, caption: text.autoReapplyCaption) {
                Toggle("", isOn: $autoReapply).labelsHidden().toggleStyle(.switch)
                    .onChange(of: autoReapply) { _, _ in IconChangerService.shared.syncWithPreferences() }
            }
            Divider()
            SettingsRow(symbol: "dock.rectangle", title: text.refreshDockToggleTitle, caption: text.refreshDockToggleCaption) {
                Toggle("", isOn: $refreshDock).labelsHidden().toggleStyle(.switch)
            }
        }
    }

    // MARK: - Selection & Drop Helpers

    private func selectApp(_ url: URL) {
        service.clearNotice()
        switch Support.validateAppBundle(at: url) {
        case .success(let meta):
            selectedApp = SelectedApp(url: URL(fileURLWithPath: meta.appPath, isDirectory: true),
                                      metadata: meta, icon: NSWorkspace.shared.icon(forFile: meta.appPath))
        case .failure(.systemProtected):
            let clean = url.standardizedFileURL
            selectedApp = SelectedApp(url: clean, metadata: nil, icon: NSWorkspace.shared.icon(forFile: clean.path))
        case .failure(.notAnApp):
            service.reportNotice(kind: .error, message: text.errorNotAnApp)
        }
    }

    private func refreshSelectedAppIcon() {
        guard var app = selectedApp, !app.isSystemProtected else { return }
        if let idx = Support.findExistingRuleIndex(in: service.rules, bundleID: app.metadata?.bundleID, appPath: app.url.path),
           let preview = service.cachedPreviewImage(for: service.rules[idx]) {
            app.icon = preview
        } else {
            app.icon = NSWorkspace.shared.icon(forFile: app.url.path)
        }
        selectedApp = app
    }

    private func selectIconURL(_ url: URL) {
        service.clearNotice()
        guard let image = Support.loadSourceImage(from: url) else {
            setSelectedImage(nil)
            service.reportNotice(kind: .error, message: text.errorInvalidImage)
            return
        }
        setSelectedImage(image)
    }

    private func pasteIconFromClipboard() {
        service.clearNotice()
        let pb = NSPasteboard.general
        if let image = NSImage(pasteboard: pb), image.size.width > 0, image.size.height > 0 { setSelectedImage(image); return }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first, let image = Support.loadSourceImage(from: first) { setSelectedImage(image); return }
        NSSound.beep()
        service.reportNotice(kind: .warning, message: text.errorNoClipboardImage)
    }

    private func setSelectedImage(_ image: NSImage?) {
        selectedSourceImage = image
        rebuildPreview()
    }

    private func rebuildPreview() {
        guard let source = selectedSourceImage else { selectedPreviewImage = nil; return }
        if let rep = Support.prepareIconBitmap(from: source, roundCorners: roundCorners, pixelSize: 128) {
            let img = NSImage(size: NSSize(width: rep.pixelsWide, height: rep.pixelsHigh))
            img.addRepresentation(rep)
            selectedPreviewImage = img
        } else {
            selectedPreviewImage = source
        }
    }

    private func loadDroppedURL(from providers: [NSItemProvider], onURL: @escaping (URL) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) })
        else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let url = (item as? Data).flatMap({ URL(dataRepresentation: $0, relativeTo: nil) }) ?? (item as? URL) else { return }
            DispatchQueue.main.async { onURL(url) }
        }
        return true
    }

    private func loadDroppedIcon(from providers: [NSItemProvider],
                                 onURL: @escaping (URL) -> Void,
                                 onImage: @escaping (NSImage) -> Void) -> Bool {
        if loadDroppedURL(from: providers, onURL: onURL) { return true }
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) })
        else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
            guard let image = data.flatMap(NSImage.init(data:)) else { return }
            DispatchQueue.main.async { onImage(image) }
        }
        return true
    }
}
