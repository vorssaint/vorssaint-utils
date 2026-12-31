// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct PortManagerEntry: Identifiable, Equatable {
    let port: Int
    let protocolName: String
    let address: String
    let pid: Int32
    let processName: String
    let startedAt: UInt64?
    var source = PortManagerSource.other
    var id: String { "\(protocolName)-\(port)-\(pid)-\(address)" }
}

/// What started a listening program. The case order is the order the groups show in.
struct PortManagerSource: Hashable {
    enum Kind: Int, CaseIterable {
        case project, service, app, other
    }

    let kind: Kind
    /// Folder name, launchd label or app name. Empty for `other`.
    let name: String
    /// The project folder's path, which tells apart two folders with one name.
    var path = ""

    static let other = PortManagerSource(kind: .other, name: "")
}

struct PortManagerGroup: Identifiable, Equatable {
    let source: PortManagerSource
    var entries: [PortManagerEntry]
    var id: String { "\(source.kind)|\(source.name)|\(source.path)" }
}

/// A program a group stop will signal, with every port that goes with it.
struct PortManagerStopTarget: Equatable {
    let pid: Int32
    let name: String
    let startedAt: UInt64
    let ports: [Int]
}

enum PortManagerSortOrder: String, CaseIterable {
    case port, name, newest
}

enum PortManagerSupport {
    static func browserURL(for entry: PortManagerEntry) -> URL? {
        guard entry.protocolName == "TCP", (1...65535).contains(entry.port),
              let separator = entry.address.lastIndex(of: ":") else { return nil }
        let host = String(entry.address[..<separator])
        guard !host.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "http"
        // Wildcard binds are not destinations. Preserve the address family
        // when it is known, and a specific bind when localhost cannot reach it.
        switch host {
        case "*": components.host = "localhost"
        case "0.0.0.0": components.host = "127.0.0.1"
        case "[::]", "::": components.host = "[::1]"
        default: components.host = host
        }
        components.port = entry.port
        return components.url
    }
    /// The jobs `launchctl list` reports as running, by pid. Apps opened from
    /// the Finder are listed there too, as `application.…`; they are not services.
    static func parseServices(_ text: String) -> [Int32: String] {
        var services: [Int32: String] = [:]
        for line in text.split(separator: "\n") {
            let columns = line.split(separator: "\t")
            guard columns.count == 3, let pid = Int32(columns[0]),
                  !columns[2].hasPrefix("application.") else { continue }
            services[pid] = String(columns[2])
        }
        return services
    }

    /// The service a program belongs to: its own job, or the nearest ancestor's.
    static func service(for pid: Int32, services: [Int32: String],
                        parent: (Int32) -> Int32?) -> String? {
        var current = pid
        var visited = Set<Int32>()
        while current > 1, visited.insert(current).inserted {
            if let label = services[current] { return label }
            guard let next = parent(current) else { break }
            current = next
        }
        return nil
    }

    private static let projectManifests = [
        "package.json", "deno.json", "Package.swift", "Cargo.toml", "go.mod", "pyproject.toml",
        "requirements.txt", "Gemfile", "composer.json", "mix.exs", "pom.xml",
        "build.gradle", "build.gradle.kts"
    ]

    /// The repository holding the working directory, or failing that the closest
    /// folder with a build manifest. The home folder never counts, so a
    /// dotfiles repository there does not claim everything below it.
    static func projectFolder(containing directory: String, home: String,
                              fileExists: (String) -> Bool) -> String? {
        let installed = ["/Applications/", "/Library/", "/System/", "/usr/", "/opt/homebrew/",
                         home + "/Library/", home + "/Applications/"]
        guard directory.hasPrefix("/"), !installed.contains(where: (directory + "/").hasPrefix) else { return nil }
        var folder = (directory as NSString).standardizingPath
        var manifestFolder: String?
        while folder != "/", folder != home {
            if fileExists(folder + "/.git") { return folder }
            if manifestFolder == nil,
               projectManifests.contains(where: { fileExists(folder + "/" + $0) }) {
                manifestFolder = folder
            }
            folder = (folder as NSString).deletingLastPathComponent
        }
        return manifestFolder
    }

    /// The app a program ships inside. Interpreters and toolchains packaged as
    /// bundles (framework Python, the tools inside Xcode) and apps installed as
    /// a project's dependency are not the app that started anything.
    static func appName(forExecutable path: String) -> String? {
        guard !["/node_modules/", ".framework/", "/Contents/Developer/"].contains(where: path.contains),
              let bundle = path.components(separatedBy: "/").first(where: { $0.hasSuffix(".app") })
        else { return nil }
        return String(bundle.dropLast(4))
    }

    /// A launchd job wins over everything, because macOS may start it again. An
    /// app wins over the folder it was opened on, so its helpers are never
    /// stopped with a project's own servers.
    static func source(service: String?, executablePath: String, workingDirectory: String,
                       home: String, fileExists: (String) -> Bool) -> PortManagerSource {
        if let service { return .init(kind: .service, name: service) }
        if let app = appName(forExecutable: executablePath) { return .init(kind: .app, name: app) }
        if let folder = projectFolder(containing: workingDirectory, home: home, fileExists: fileExists) {
            return .init(kind: .project, name: (folder as NSString).lastPathComponent, path: folder)
        }
        return .other
    }

    /// The rows the list shows. With no options chosen this is the listing as parsed.
    static func visible(_ entries: [PortManagerEntry], query: String,
                        kind: PortManagerSource.Kind?, sort: PortManagerSortOrder) -> [PortManagerEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matching = entries.filter { entry in
            (kind == nil || entry.source.kind == kind)
                && (q.isEmpty || "\(entry.port) \(entry.processName) \(entry.pid) \(entry.address) \(entry.source.name)"
                    .lowercased().contains(q))
        }
        switch sort {
        case .port:
            return matching
        case .name:
            return matching.sorted {
                let order = $0.processName.localizedStandardCompare($1.processName)
                return order == .orderedSame ? $0.port < $1.port : order == .orderedAscending
            }
        case .newest:
            return matching.sorted {
                let (first, second) = ($0.startedAt ?? 0, $1.startedAt ?? 0)
                return first == second ? $0.port < $1.port : first > second
            }
        }
    }

    /// Groups rows already in display order: project folders first, then
    /// services, apps and the rest. Inside a kind, a group takes the place of
    /// its first row, or of its own name when sorting by name.
    static func groups(_ entries: [PortManagerEntry], sort: PortManagerSortOrder) -> [PortManagerGroup] {
        var groups: [PortManagerGroup] = []
        var positions: [PortManagerSource: Int] = [:]
        for entry in entries {
            if let position = positions[entry.source] {
                groups[position].entries.append(entry)
            } else {
                positions[entry.source] = groups.count
                groups.append(.init(source: entry.source, entries: [entry]))
            }
        }
        return groups.enumerated().sorted { a, b in
            let (first, second) = (a.element.source, b.element.source)
            if first.kind != second.kind { return first.kind.rawValue < second.kind.rawValue }
            if sort == .name {
                let order = first.name.localizedStandardCompare(second.name)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// The programs one button may stop: only those of a project folder, since
    /// macOS may restart a service and an app is better quit as a whole. A
    /// program listening on several ports is stopped once, and all its ports are
    /// named, including any the current filter hides.
    static func stopTargets(for group: PortManagerGroup, among all: [PortManagerEntry],
                            isProtected: (Int32, String) -> Bool) -> [PortManagerStopTarget] {
        guard group.source.kind == .project else { return [] }
        var seen = Set<Int32>()
        return group.entries.compactMap { entry in
            guard let startedAt = entry.startedAt, !isProtected(entry.pid, entry.processName),
                  seen.insert(entry.pid).inserted else { return nil }
            let ports = Set(all.filter { $0.pid == entry.pid }.map(\.port)).sorted()
            return .init(pid: entry.pid, name: entry.processName, startedAt: startedAt, ports: ports)
        }
    }

    /// Keep TCP limited to listeners while including bound UDP sockets, which
    /// have no LISTEN state on macOS.
    static let lsofArguments = ["-nP", "+c0", "-iTCP", "-sTCP:LISTEN", "-iUDP", "-F", "pcnPT"]

    /// Whether an lsof endpoint such as `*:3000` or `127.0.0.1:3000` is bound
    /// to every interface rather than one specific address. A wildcard bind
    /// accepts connections from other machines on the network unless a
    /// firewall stops them, so it is worth pointing out.
    static func listensOnAllInterfaces(_ endpoint: String) -> Bool {
        guard let separator = endpoint.lastIndex(of: ":") else { return false }
        var host = endpoint[..<separator]
        if host.hasPrefix("["), host.hasSuffix("]") {
            host = host.dropFirst().dropLast()
        }
        return host == "*" || host == "0.0.0.0" || host == "::"
    }

    static func parseLsof(_ text: String) -> [PortManagerEntry] {
        var name = "", pid: Int32 = 0, address = "", port = 0, proto = "TCP"
        var rows: [PortManagerEntry] = []
        var seen = Set<String>()
        for line in text.split(separator: "\n").map(String.init) {
            guard let type = line.first else { continue }
            let value = String(line.dropFirst())
            switch type {
            case "p":
                pid = Int32(value) ?? 0; port = 0; address = ""
            case "c": name = value
            case "P": proto = value
            case "n":
                address = value
                // A connected socket names its peer after "->"; its last port is
                // the remote one, and the socket is not waiting for anyone.
                // UDP has no LISTEN state to filter these out, so skip them here.
                guard !value.contains("->"), let last = value.split(separator: ":").last, let parsed = Int(last) else {
                    port = 0
                    continue
                }
                port = parsed
                if pid > 0 && port > 0 {
                    let key = "\(proto)|\(port)|\(address)|\(pid)"
                    if seen.insert(key).inserted {
                        rows.append(.init(port: port, protocolName: proto, address: address,
                                          pid: pid, processName: name, startedAt: nil))
                    }
                }
            case "T": continue
            default: continue
            }
        }
        return rows.sorted { $0.port == $1.port ? $0.processName < $1.processName : $0.port < $1.port }
    }
}
