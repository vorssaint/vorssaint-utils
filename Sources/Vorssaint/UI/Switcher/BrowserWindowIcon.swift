// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import SwiftUI

struct BrowserWindowIcon<Content: View>: View {
    private struct Request: Equatable {
        let target: BrowserFaviconTarget
        let title: String
        let placement: BrowserWindowIcons.Placement
    }

    @AppStorage(DefaultsKey.browserFavicons) private var enabled = false
    @ObservedObject private var permissions = Permissions.shared
    @State private var activeRequest: Request?
    @State private var icon: NSImage?
    @State private var status: BrowserFaviconResult.Status?
    let window: SwitcherItem?
    let content: (NSImage?) -> Content

    var body: some View {
        let request = window.flatMap { window -> Request? in
            guard enabled, permissions.accessibility, let target = BrowserFaviconTarget(window) else { return nil }
            return Request(target: target, title: window.title, placement: .init(window))
        }
        let current = activeRequest == request
        content(current ? icon : nil)
            .help(current ? diagnostic : "")
            .task(id: request) { @MainActor in
                guard !Task.isCancelled else { return }
                if activeRequest != request {
                    activeRequest = request
                    icon = nil
                    status = nil
                }
                guard let request else { return }
                await BrowserWindowIcons.refresh(request.target, title: request.title, placement: request.placement) { result in
                    guard activeRequest == request else { return }
                    status = result.status
                    icon = result.image.map { NSImage(cgImage: $0, size: .zero) }
                }
            }
    }

    private var diagnostic: String {
        guard let status else { return "" }
        let text = FaviconHelp.strings(L10n.shared.language)
        let reason: String
        switch status {
        case .favicon: return text.favicon
        case .touchIcon: return text.touchIcon
        case .noPage: reason = text.noPage
        case .missing: reason = text.missing
        case .unavailable: reason = text.unavailable
        case .timeout: reason = text.timeout
        case .unreadable: reason = text.unreadable
        }
        return icon == nil ? reason : "\(text.previous) — \(reason)"
    }
}
