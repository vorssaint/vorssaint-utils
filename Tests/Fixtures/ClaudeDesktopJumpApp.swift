// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

private final class SessionWindows: NSObject, NSApplicationDelegate {
    let folder = Bundle.main.bundleURL.deletingLastPathComponent()
    var windows: [NSWindow] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        for index in 1...2 {
            let window = NSWindow(contentRect: NSRect(x: 60 * index, y: 60, width: 210, height: 70),
                                  styleMask: [.titled], backing: .buffered, defer: false)
            window.title = "Session fixture \(index)"
            configure(window, index: index)
            windows.append(window)
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        windows[1].makeKeyAndOrderFront(nil)
        FileManager.default.createFile(atPath: folder.appendingPathComponent("jump-ready").path, contents: nil)
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [self] timer in
            guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("switch").path) else { return }
            timer.invalidate()
            configure(windows[0], index: 3)
            windows[1].makeKeyAndOrderFront(nil)
            FileManager.default.createFile(atPath: folder.appendingPathComponent("switched").path, contents: nil)
        }
    }

    private func configure(_ window: NSWindow, index: Int) {
        let url = URL(string: "https://claude.ai/chat/204c3d51-d035-45b0-9925-6df15f99b42\(index)")!
        window.setAccessibilityDocument(url.absoluteString)
        window.representedURL = url
        let web = NSView()
        web.setAccessibilityElement(true)
        web.setAccessibilityRole(.init(rawValue: "AXWebArea"))
        web.setAccessibilityLabel("Test session \(index)")
        web.setAccessibilityURL(url)
        let composer = NSAccessibilityElement()
        composer.setAccessibilityElement(true)
        composer.setAccessibilityRole(.textArea)
        composer.setAccessibilityLabel("Message")
        composer.setAccessibilityParent(web)
        let status = NSAccessibilityElement()
        status.setAccessibilityElement(true)
        status.setAccessibilityParent(web)
        if index == 1 {
            status.setAccessibilityRole(.radioGroup)
            status.setAccessibilityLabel("Choose one")
            let choices = ["First", "Second"].map { label in
                let choice = NSAccessibilityElement()
                choice.setAccessibilityElement(true)
                choice.setAccessibilityRole(.radioButton)
                choice.setAccessibilityLabel(label)
                choice.setAccessibilityParent(status)
                return choice
            }
            status.setAccessibilityChildren(choices)
        } else {
            status.setAccessibilityRole(.button)
            status.setAccessibilityLabel("Stop generating")
        }
        web.setAccessibilityChildren([composer, status])
        window.contentView = web
    }
}

@main private struct FixtureApp {
    static func main() {
        let app = NSApplication.shared
        let fixture = SessionWindows()
        app.delegate = fixture
        withExtendedLifetime(fixture) { app.run() }
    }
}
