// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

// A separate process publishes the accessibility hierarchy seen in an Electron
// Chat question. Only its own native AXPress handlers can change its answers.
private final class ChoiceButton: NSAccessibilityElement {
    var press: (() -> Void)?
    override func accessibilityPerformPress() -> Bool {
        guard isAccessibilityEnabled(), let press else { return false }
        press()
        return true
    }
}

private final class ChoiceField: NSAccessibilityElement {
    var onEdit: ((String) -> Void)?

    override func setAccessibilityValue(_ value: Any?) {
        super.setAccessibilityValue(value)
        if let text = value as? String { onEdit?(text) }
    }

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        if selector == #selector(setAccessibilityValue(_:)) { return true }
        return super.isAccessibilitySelectorAllowed(selector)
    }
}

private final class Fixture: NSObject, NSApplicationDelegate {
    private let panel = NSPanel(contentRect: NSRect(x: 24, y: 24, width: 240, height: 80),
                                styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
    private let root = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 80))
    private var form: NSAccessibilityElement?
    private var buttons: [String: ChoiceButton] = [:]
    private var send: ChoiceButton?
    private var nextPage: ChoiceButton?
    private var page = 0
    private var renderGeneration = 0
    private var selected = Set<String>()
    private var customText = ""
    private var ignoredCustomNext = false
    private var omittedHiddenTree = false
    private let questions = ["Quel bootloader pour un hyperviseur PVE 9 en UEFI ?", "Which test environment?",
                             "Which test channel?", "Which test question can be skipped?", "Which other test answer?",
                             "Which test colors also need a note?", "Which final test colors?"]
    private let choices = [["systemd-boot", "GRUB", "UKI direct (EFI stub)", "Peu importe"],
                           ["Staging", "Local"], ["Stable", "Beta", "Local", "Later"], ["Try now", "Try later"],
                           ["Tea", "Coffee"], ["Red", "Blue", "Green"], ["Red", "Blue", "Green"]]
    private let url = URL(string: "https://claude.ai/chat/204c3d51-d035-45b0-9925-6df15f99b429")!
    private var events: [[String: Any]] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A regular background app can be hidden through NSRunningApplication,
        // just like Claude Desktop. This panel never requests activation.
        NSApp.setActivationPolicy(.regular)
        panel.title = "Vorssaint accessibility fixture"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.contentView = root
        panel.representedURL = url
        panel.setAccessibilityDocument(url.absoluteString)
        root.setAccessibilityElement(true)
        root.setAccessibilityRole(.init(rawValue: "AXWebArea"))
        root.setAccessibilityURL(url)
        root.setAccessibilityLabel("Vorssaint QCM fixture")
        render()
        panel.orderBack(nil)
        record("ready")
        Timer.scheduledTimer(withTimeInterval: 110, repeats: false) { _ in NSApp.terminate(nil) }
    }

    func applicationDidHide(_ notification: Notification) {
        guard page == 0, !omittedHiddenTree else { return }
        // Hidden Chromium sometimes stops enumerating a web area's children
        // while its previously observed form and its parent links are still live.
        omittedHiddenTree = true
        root.setAccessibilityChildren([])
        record("tree unavailable")
        NSAccessibility.post(element: root, notification: .layoutChanged)
    }

    private func element(_ role: String, _ label: String, parent: AnyObject) -> NSAccessibilityElement {
        let node = NSAccessibilityElement()
        configure(node, role: role, label: label, parent: parent)
        return node
    }

    private func configure(_ node: NSAccessibilityElement, role: String, label: String, parent: AnyObject) {
        node.setAccessibilityElement(true)
        node.setAccessibilityRole(.init(rawValue: role))
        node.setAccessibilityLabel(label)
        node.setAccessibilityParent(parent)
        node.setAccessibilityFrame(NSRect(x: 24, y: 24, width: 240, height: 20))
        node.setAccessibilityEnabled(true)
    }

    private func button(_ title: String, parent: AnyObject, action: @escaping () -> Void) -> ChoiceButton {
        let node = ChoiceButton()
        configure(node, role: "AXButton", label: title, parent: parent)
        let generation = renderGeneration
        node.press = { [weak self] in
            guard let self else { return }
            guard self.renderGeneration == generation else { self.record("obsolete control press"); return }
            action()
        }
        return node
    }

    private func field(_ role: String, _ label: String, parent: AnyObject, value: String = "", change: @escaping (String) -> Void) -> ChoiceField {
        let node = ChoiceField()
        configure(node, role: role, label: label, parent: parent)
        node.setAccessibilityValue(value)
        node.setAccessibilityPlaceholderValue(label)
        node.onEdit = change
        return node
    }

    private func composer() -> ChoiceField {
        field("AXTextArea", "Message", parent: root) { [weak self] text in self?.record("unexpected composer edit", value: text) }
    }

    private func render(resetSelection: Bool = true) {
        renderGeneration += 1
        buttons.removeAll()
        send = nil
        nextPage = nil
        form = nil
        if resetSelection {
            selected = page == 4 ? ["Tea"] : []
            customText = page == 1 ? "An earlier custom draft" : ""
            if page == 1 { waitForDocumentSwitch() }
            if page == 2 {
                onTrigger("select-beta") { [weak self] in
                    guard let self else { return }
                    self.selected = ["Beta"]
                    self.updateSelection()
                    self.record("native draft selected", value: "Beta")
                }
            }
        }
        let composer = composer()
        guard page < questions.count else {
            root.setAccessibilityChildren([composer])
            return
        }
        let instruction = page >= 5 ? "Choose one or more options." : "Choose one of the \(choices[page].count) options."
        let heading = page == 0
            ? "\(questions[page]) Choisissez l’une des 4 options. Question 1 sur \(questions.count)"
            : "\(questions[page]) \(instruction) Question \(page + 1) of \(questions.count)"
        let group = element("AXGroup", heading, parent: root)
        form = group
        // Chat's actual web accessibility hierarchy wraps the question and list,
        // while the page counter is a separate, direct static-text child.
        let titleGroup = element("AXGroup", "", parent: group)
        let title = element("AXStaticText", questions[page], parent: titleGroup)
        title.setAccessibilityValue(questions[page])
        titleGroup.setAccessibilityChildren([title])
        let counterText = page == 0 ? "1 sur \(questions.count)" : "\(page + 1) of \(questions.count)"
        let counter = element("AXStaticText", counterText, parent: group)
        counter.setAccessibilityValue(counterText)
        let choiceGroup = element("AXGroup", "", parent: group)
        choiceGroup.setAccessibilitySubrole(.init(rawValue: "AXApplicationGroup"))
        let list = element("AXList", "Answer choices", parent: choiceGroup)
        list.setAccessibilitySubrole(.init(rawValue: "AXContentList"))
        choiceGroup.setAccessibilityChildren([list])
        let options = choices[page].map { choice in
            let option = button(choice, parent: list) { [weak self] in self?.select(choice) }
            option.setAccessibilitySubrole(.init(rawValue: "AXToggle"))
            option.setAccessibilityValue(NSNumber(value: selected.contains(choice)))
            buttons[choice] = option
            return option
        }
        list.setAccessibilityChildren(options)
        let next = button(page == 0 ? "Question suivante" : "Next question", parent: group) { [weak self] in
            guard let self else { return }
            guard self.page == 0, self.selected == ["systemd-boot"] else {
                self.record("unexpected navigation")
                return
            }
            self.record("next")
            // The page is still visible, including its enabled forward
            // button, until Electron publishes the new render to AX.
            self.delayedCommit(for: 0, after: 4.25)
        }
        next.setAccessibilityEnabled(page != questions.count - 1)
        nextPage = next
        let footerGroup = element("AXGroup", "", parent: group)
        let footer = element("AXGroup", "", parent: footerGroup)
        footerGroup.setAccessibilityChildren([footer])
        let skip = button(page == 0 || page == 3 ? "Passer" : "Skip", parent: footer) { [weak self] in
            guard let self else { return }
            guard self.page == 3, self.selected.isEmpty, self.customText.isEmpty else {
                self.record("unexpected skip")
                return
            }
            self.record("skip")
            self.advance()
        }
        var footerItems: [NSAccessibilityElement] = customText.isEmpty ? [skip] : []
        if page == 0 {
            let earlySend = button("Envoyer", parent: footer) { [weak self] in self?.record("unexpected final send") }
            footerItems.append(earlySend)
        }
        if page == 1 || page == 4 || page == 5 {
            let other = field("AXTextField", "Autre chose", parent: footer, value: customText) { [weak self] text in
                guard let self else { return }
                self.customText = text
                self.record("edit", value: text)
                self.updateSelection()
                if self.page == 4, !text.isEmpty {
                    // The renderer acknowledges the text before it clears
                    // the previous single-choice radio.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                        guard let self, self.page == 4, self.selected == ["Tea"] else { return }
                        self.selected.removeAll()
                        self.form?.setAccessibilityParent(nil)
                        self.render(resetSelection: false)
                        self.updateSelection()
                        self.record("previous choice cleared", value: "Tea")
                        NSAccessibility.post(element: self.root, notification: .layoutChanged)
                    }
                }
            }
            footerItems.append(other)
        }
        if page == 2 || page >= 5 || (page == 4 && !customText.isEmpty) {
            let label = page == 4 ? "Suivant" : (page == questions.count - 1 ? "Submit" : "Continue")
            let commit = button(label, parent: footer) { [weak self] in
                guard let self else { return }
                if self.page == 4, !self.ignoredCustomNext {
                    self.ignoredCustomNext = true
                    self.record("stalled next")
                } else { self.commit() }
            }
            commit.setAccessibilityEnabled(false)
            send = commit
            footerItems.append(commit)
        }
        footer.setAccessibilityChildren(footerItems)
        group.setAccessibilityChildren([titleGroup, counter, next, choiceGroup, footerGroup])
        root.setAccessibilityChildren([group, composer])
        if page == 1, resetSelection {
            // Claude can publish page 2's heading and navigation while all
            // of its answer controls are still missing from the AX tree.
            let previous = button("Question précédente", parent: group) { [weak self] in self?.record("unexpected navigation") }
            let collapse = button("Réduire", parent: group) { [weak self] in self?.record("unexpected collapse") }
            group.setAccessibilityChildren([titleGroup, previous, counter, next, collapse])
            onTrigger("publish-choices") { [weak self] in self?.render(resetSelection: false) }
        }
    }

    private func select(_ choice: String) {
        guard choices[page].contains(choice) else { return }
        if omittedHiddenTree, page == 0, let form {
            root.setAccessibilityChildren([form, composer()])
            omittedHiddenTree = false
        }
        if page < 5 { selected = [choice] }
        else if !selected.insert(choice).inserted { selected.remove(choice) }
        record("select", value: choice)
        if page == 0 {
            // Electron can renew the question's accessibility objects between
            // the AX press and the selected state becoming visible.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) { [weak self] in
                guard let self, self.page == 0 else { return }
                self.renderGeneration += 1
                self.form?.setAccessibilityParent(nil)
                self.root.setAccessibilityChildren([self.composer()])
                NSAccessibility.post(element: self.root, notification: .layoutChanged)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.3) { [weak self] in
                guard let self, self.page == 0 else { return }
                self.render(resetSelection: false)
                self.record("selection shown", value: choice)
                NSAccessibility.post(element: self.root, notification: .layoutChanged)
            }
        } else {
            if page == 1, !customText.isEmpty {
                // Choosing a preset clears the previous Other answer as a
                // single native interaction in a new render.
                customText = ""
                form?.setAccessibilityParent(nil)
                render(resetSelection: false)
                record("native draft cleared")
            }
            updateSelection()
            if page == 1 {
                // In the alternative auto-advance layout, the action is handled
                // by selecting the option. No navigation press is needed.
                nextPage?.setAccessibilityEnabled(false)
                delayedCommit(for: 1, after: 3.5)
            }
        }
    }

    private func waitForDocumentSwitch() {
        onTrigger("switch-conversation") { [weak self] in
            guard let self else { return }
            let other = "https://claude.ai/chat/9122c92f-356d-426b-b024-222ccc2985c3"
            self.panel.setAccessibilityDocument(other)
            self.root.setAccessibilityChildren([])
            self.record("different conversation")
            self.onTrigger("restore-conversation") { [weak self] in
                guard let self else { return }
                self.panel.setAccessibilityDocument(self.url.absoluteString)
                self.form?.setAccessibilityParent(nil)
                self.customText = "Restored native draft"
                self.render(resetSelection: false)
                self.record("restored conversation")
            }
        }
    }

    private func onTrigger(_ filename: String, perform: @escaping () -> Void) {
        let expected = page
        let trigger = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(filename)
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            guard self?.page == expected else { timer.invalidate(); return }
            guard FileManager.default.fileExists(atPath: trigger.path) else { return }
            timer.invalidate()
            perform()
        }
    }

    private func delayedCommit(for expectedPage: Int, after delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.page == expectedPage else { return }
            self.commit()
        }
    }

    private func updateSelection() {
        for (label, node) in buttons { node.setAccessibilityValue(NSNumber(value: selected.contains(label))) }
        send?.setAccessibilityEnabled(!selected.isEmpty || !customText.isEmpty)
    }

    private func commit() {
        guard !selected.isEmpty || !customText.isEmpty else { return }
        let labels = choices[page].filter(selected.contains).joined(separator: ",")
        record("submit", value: [labels, customText].filter { !$0.isEmpty }.joined(separator: " | "))
        if page == questions.count - 1 {
            // The final send has reached the receiver before AX reports
            // completion. Another explicit request still must not send twice.
            DispatchQueue.main.asyncAfter(deadline: .now() + 11) { [weak self] in self?.advance() }
        } else { advance() }
    }

    private func advance() {
        page += 1
        render()
        NSAccessibility.post(element: root, notification: .layoutChanged)
    }

    private func record(_ action: String, value: String = "") {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        events.append(["page": page + 1, "action": action, "value": value,
                       "targetFrontmost": front == getpid(), "hidden": NSApp.isHidden,
                       "uptime": ProcessInfo.processInfo.systemUptime])
        let log = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("events.json")
        do { try JSONSerialization.data(withJSONObject: events).write(to: log, options: .atomic) }
        catch { fputs("Unable to record fixture actions\n", stderr); exit(1) }
    }
}

// A separate foreground app owns this window so returning focus exercises
// the same cross-process path as working in an editor while Claude is covered.
private final class CoverWindow: NSObject, NSApplicationDelegate {
    let directory: URL
    let window = NSWindow(contentRect: NSRect(x: 680, y: 120, width: 220, height: 80),
                          styleMask: [.titled], backing: .buffered, defer: false)
    init(directory: URL) { self.directory = directory }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Vorssaint focus fixture"
        window.isOpaque = true
        window.backgroundColor = .darkGray
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        FileManager.default.createFile(atPath: directory.appendingPathComponent("focus-ready").path, contents: nil)
        var covered = false
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [self] _ in
            guard !covered, let bounds = try? String(contentsOf: directory.appendingPathComponent("cover"), encoding: .utf8)
            else { return }
            let rect = NSRectFromString(bounds)
            guard !rect.isEmpty else { return }
            covered = true
            window.setFrame(rect, display: true)
            window.makeKeyAndOrderFront(nil)
            window.display()
        }
    }
}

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
        web.setAccessibilityChildren([composer])
        window.contentView = web
    }
}

@main private struct FixtureApp {
    static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--cover-window" {
            app.setActivationPolicy(.regular)
            let cover = CoverWindow(directory: URL(fileURLWithPath: CommandLine.arguments[2]))
            app.delegate = cover
            withExtendedLifetime(cover) { app.run() }
            return
        }
        if CommandLine.arguments.dropFirst() == ["--jump"] {
            let fixture = SessionWindows()
            app.delegate = fixture
            withExtendedLifetime(fixture) { app.run() }
            return
        }
        let fixture = Fixture()
        app.delegate = fixture
        withExtendedLifetime(fixture) { app.run() }
    }
}
