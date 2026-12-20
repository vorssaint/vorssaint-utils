// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

// MARK: - LocalLoadedModel

struct LocalLoadedModel: Equatable, Identifiable {
    let id: String
    let name: String
    let sizeBytes: Int64?
    let vramBytes: Int64?
}

// MARK: - LocalLLMRuntimeMonitor

enum LocalLLMRuntimeMonitor {

    // MARK: - isRunning

    /// Checks whether any running process matches the known binary names for the
    /// given local-LLM provider. Uses `proc_listallpids` / `proc_name` from Darwin
    /// (no Process/fork).
    static func isRunning(_ provider: AgentProvider) -> Bool {
        let names: [String]
        switch provider {
        case .lmstudio:
            names = ["LM Studio", "lms", "llmster"]
        case .ollama:
            names = ["ollama", "Ollama"]
        default:
            return false
        }

        var count = proc_listallpids(nil, 0)
        guard count > 0 else { return false }

        var pids = [pid_t](repeating: 0, count: Int(count))
        count = pids.withUnsafeMutableBufferPointer { ptr in
            proc_listallpids(ptr.baseAddress, Int32(ptr.count * MemoryLayout<pid_t>.size))
        }
        guard count > 0 else { return false }

        for pid in pids.prefix(Int(count)) {
            guard pid > 0 else { continue }
            var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            let len = proc_name(pid, &buf, UInt32(buf.count))
            guard len > 0 else { continue }
            let exeName = String(cString: buf)
            if names.contains(where: { $0.caseInsensitiveCompare(exeName) == .orderedSame }) {
                return true
            }
        }
        return false
    }

    // MARK: - loopbackURL

    /// Validates that `host` (after stripping optional scheme and path) resolves strictly to a
    /// loopback address, parses an optional `:port` suffix, and returns a normalised
    /// `http://127.0.0.1:<port><path>` URL.
    static func loopbackURL(host: String, defaultPort: Int, path: String) -> URL? {
        var raw = host.trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip scheme if present.
        for prefix in ["http://", "https://"] {
            if raw.lowercased().hasPrefix(prefix) {
                raw = String(raw.dropFirst(prefix.count))
                break
            }
        }

        // Split on first `/` to separate authority from any trailing path.
        var authority = raw
        if let slash = raw.firstIndex(of: "/") {
            authority = String(raw[raw.startIndex..<slash])
        }

        // Parse host and optional :port (handling bracketed IPv6 like [::1]:1234).
        var port = defaultPort
        let hostPart: String
        if authority.hasPrefix("[") {
            guard let closeBracket = authority.firstIndex(of: "]") else { return nil }
            hostPart = String(authority[authority.index(after: authority.startIndex)..<closeBracket])
            let afterBracket = authority[authority.index(after: closeBracket)...]
            if afterBracket.hasPrefix(":") {
                guard let p = Int(afterBracket.dropFirst()), (1...65_535).contains(p) else { return nil }
                port = p
            } else if !afterBracket.isEmpty {
                return nil
            }
        } else if authority.lowercased() == "::1" {
            hostPart = "::1"
        } else if authority.hasPrefix("::1:") {
            hostPart = "::1"
            guard let p = Int(authority.dropFirst(4)), (1...65_535).contains(p) else { return nil }
            port = p
        } else if let colon = authority.lastIndex(of: ":") {
            hostPart = String(authority[..<colon])
            let portStr = String(authority[authority.index(after: colon)...])
            guard let p = Int(portStr), (1...65_535).contains(p) else { return nil }
            port = p
        } else {
            hostPart = authority
        }

        // Validate host is strictly loopback and normalize to 127.0.0.1.
        let loopbackHosts: Set<String> = ["127.0.0.1", "localhost", "::1", "0.0.0.0"]
        guard loopbackHosts.contains(hostPart.lowercased()) else { return nil }
        return URL(string: "http://127.0.0.1:\(port)\(path)")
    }

    // MARK: - lmStudioModelsURL

    static func lmStudioModelsURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        let configURL = home
            .appendingPathComponent(".lmstudio", isDirectory: true)
            .appendingPathComponent(".internal", isDirectory: true)
            .appendingPathComponent("http-server-config.json")

        var host = "127.0.0.1"
        var port = 1234

        if let data = try? Data(contentsOf: configURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let iface = json["networkInterface"] as? String,
               !iface.isEmpty,
               ["127.0.0.1", "localhost", "::1", "0.0.0.0"].contains(iface.lowercased()) {
                host = iface
            }
            if let p = json["port"] as? Int, p >= 1, p <= 65_535 {
                port = p
            }
        }

        return loopbackURL(host: host, defaultPort: port, path: "/api/v1/models")
    }

    // MARK: - ollamaPSURL

    static func ollamaPSURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL? {
        let raw = environment["OLLAMA_HOST"] ?? "127.0.0.1:11434"
        return loopbackURL(host: raw, defaultPort: 11_434, path: "/api/ps")
    }

    // MARK: - parseLMStudioModels

    static func parseLMStudioModels(_ data: Data) -> [LocalLoadedModel] {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let models = json["models"] as? [[String: Any]]
        else { return [] }

        return models.compactMap { entry in
            // Only include entries that have a non-empty `loaded_instances` array.
            guard
                let instances = entry["loaded_instances"] as? [Any],
                !instances.isEmpty,
                let key = entry["key"] as? String
            else { return nil }

            let name = (entry["display_name"] as? String) ?? key
            var sizeBytes: Int64?
            if let raw = entry["size_bytes"] as? Int, raw > 0 {
                sizeBytes = Int64(raw)
            } else if let raw = entry["size_bytes"] as? Double, raw > 0 {
                sizeBytes = Int64(raw)
            }

            return LocalLoadedModel(id: key, name: name, sizeBytes: sizeBytes, vramBytes: nil)
        }
    }

    // MARK: - parseOllamaPS

    static func parseOllamaPS(_ data: Data) -> [LocalLoadedModel] {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let models = json["models"] as? [[String: Any]]
        else { return [] }

        return models.compactMap { entry in
            let raw = (entry["name"] as? String) ?? (entry["model"] as? String)
            guard let identifier = raw, !identifier.isEmpty else { return nil }

            var sizeBytes: Int64?
            if let raw = entry["size"] as? Int, raw > 0 {
                sizeBytes = Int64(raw)
            } else if let raw = entry["size"] as? Double, raw > 0 {
                sizeBytes = Int64(raw)
            }

            var vramBytes: Int64?
            if let raw = entry["size_vram"] as? Int, raw > 0 {
                vramBytes = Int64(raw)
            } else if let raw = entry["size_vram"] as? Double, raw > 0 {
                vramBytes = Int64(raw)
            }

            return LocalLoadedModel(id: identifier, name: identifier, sizeBytes: sizeBytes, vramBytes: vramBytes)
        }
    }

    // MARK: - fetchLoadedModels

    static func fetchLoadedModels(
        for providers: Set<AgentProvider>,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        completion: @escaping ([AgentProvider: [LocalLoadedModel]]) -> Void
    ) {
        let localProviders = providers.filter { $0.isLocal && isRunning($0) }

        guard !localProviders.isEmpty else {
            completion([:])
            return
        }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 1.0
        config.timeoutIntervalForResource = 1.5
        config.waitsForConnectivity = false

        let session = URLSession(configuration: config)
        let group = DispatchGroup()
        var results: [AgentProvider: [LocalLoadedModel]] = [:]
        let lock = NSLock()

        for provider in localProviders {
            let url: URL?
            switch provider {
            case .lmstudio:
                url = lmStudioModelsURL(home: home)
            case .ollama:
                url = ollamaPSURL()
            default:
                url = nil
            }

            guard let requestURL = url else {
                lock.lock()
                results[provider] = []
                lock.unlock()
                continue
            }

            group.enter()

            var request = URLRequest(url: requestURL)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            let task = session.dataTask(with: request) { data, _, _ in
                defer { group.leave() }

                let models: [LocalLoadedModel]
                if let data, provider == .lmstudio {
                    models = parseLMStudioModels(data)
                } else if let data, provider == .ollama {
                    models = parseOllamaPS(data)
                } else {
                    models = []
                }

                lock.lock()
                results[provider] = models
                lock.unlock()
            }
            task.resume()
        }

        group.notify(queue: .global()) {
            session.finishTasksAndInvalidate()
            completion(results)
        }
    }
}
