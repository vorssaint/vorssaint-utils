// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum CodexDesktopJump {
    static var applicationURL: URL? {
        let workspace = NSWorkspace.shared
        for id in AgentCodexServer.appIdentifiers {
            for app in workspace.urlsForApplications(withBundleIdentifier: id) {
                guard let bundle = Bundle(url: app), bundle.bundleIdentifier == id,
                      let types = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] else { continue }
                if types.contains(where: { ($0["CFBundleURLSchemes"] as? [String])?.contains("codex") == true }) { return app }
            }
        }
        return nil
    }

    static func open(threadID: String, completion: @escaping (Bool) -> Void = { _ in }) {
        guard let url = CodexInteractionProtocol.desktopURL(threadID: threadID), let app = applicationURL else { completion(false); return }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { running, error in
            DispatchQueue.main.async { completion(running != nil && error == nil) }
        }
    }
}
