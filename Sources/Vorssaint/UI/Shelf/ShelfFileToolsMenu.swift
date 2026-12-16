// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The File Tools submenu of a shelf tile's context menu.
enum ShelfFileToolsMenu {
    /// What a chosen row runs. The files are copied when the menu is built,
    /// because the tile's resolved files are gone once the menu closes.
    final class Request: NSObject {
        let tool: ShelfFileTool
        let title: String
        let urls: [URL]

        init(tool: ShelfFileTool, title: String, urls: [URL]) {
            self.tool = tool
            self.title = title
            self.urls = urls
        }
    }

    static func item(for urls: [URL], target: AnyObject, run: Selector, cancel: Selector) -> NSMenuItem? {
        let service = ShelfFileToolsService.shared
        let tools = ShelfFileToolsSupport.tools(for: urls)
        guard service.isAvailable, !tools.isEmpty else { return nil }
        let strings = ShelfFileToolsStrings.localized(L10n.shared.language)
        let item = NSMenuItem(title: strings.menuTitle, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: AppFeature.shelfFileTools.symbolName, accessibilityDescription: nil)
        let submenu = NSMenu(title: strings.menuTitle)
        item.submenu = submenu
        if service.isRunning {
            let running = NSMenuItem(title: L10n.shared.s.mediaRunning, action: nil, keyEquivalent: "")
            running.isEnabled = false
            submenu.addItem(running)
            let stop = NSMenuItem(title: L10n.shared.s.mediaCancel, action: cancel, keyEquivalent: "")
            stop.target = target
            submenu.addItem(stop)
            return item
        }
        var resize: NSMenu?
        for tool in tools {
            let title = title(for: tool, strings: strings)
            let row = NSMenuItem(title: title, action: run, keyEquivalent: "")
            row.target = target
            row.representedObject = Request(tool: tool, title: title, urls: urls)
            if case let .resize(side) = tool {
                if resize == nil {
                    let group = NSMenuItem(title: strings.resize, action: nil, keyEquivalent: "")
                    group.submenu = NSMenu(title: strings.resize)
                    submenu.addItem(group)
                    resize = group.submenu
                }
                row.title = "\(side) px"
                resize?.addItem(row)
                continue
            }
            if tool == .compress || tool == .archiveZIP, !submenu.items.isEmpty { submenu.addItem(.separator()) }
            submenu.addItem(row)
        }
        return item
    }

    static func title(for tool: ShelfFileTool, strings: ShelfFileToolsStrings) -> String {
        let s = L10n.shared.s
        switch tool {
        case let .convert(ext): return String(format: strings.convertFormat, formatName(ext))
        case .compress: return strings.compress
        case let .resize(side): return "\(strings.resize) · \(side) px"
        case let .rotate(clockwise): return clockwise ? strings.rotateRight : strings.rotateLeft
        case .stripMetadata: return s.mediaStripMetadata
        case .readQRCode: return strings.readQRCode
        case .combineIntoPDF: return strings.combinePDF
        case .mergePDFs: return strings.mergePDFs
        case .splitPDF: return strings.splitPages
        case let .exportPages(ext): return String(format: strings.pagesAsImagesFormat, formatName(ext))
        case .makeGIF: return s.mediaStartGIF
        case .removeAudio: return strings.removeAudio
        case .extractAudio: return strings.extractAudio
        case .joinVideos: return strings.joinVideos
        case .archiveZIP: return strings.archiveZIP
        }
    }

    private static func formatName(_ fileExtension: String) -> String {
        fileExtension == "jpg" ? "JPEG" : fileExtension.uppercased()
    }
}
