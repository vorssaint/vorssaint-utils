// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum MenuBarAppSelection {
    static func hidden(_ choices: [String: String], state: MenuBarHiderSupport.DisplayState,
                       alwaysEnabled: Bool) -> Set<String> {
        guard state != .showAll else { return [] }
        return Set(choices.compactMap { id, mode in
            if mode == "always" && alwaysEnabled { return id }
            return mode == "hidden" && state == .collapsed ? id : nil
        })
    }
}

/// Control Center stores alternating identities and records inside a Data value.
/// Each record is one switch, known by whoever owns it: an app, or a program
/// without one. The items it lists are what it last carried, which can be a tool
/// that ran from a terminal, so they never decide whether it can be used.
struct MenuBarAppList {
    enum Failure: Error { case unsupported, changed, unavailable, verification }
    private var entries: [Any]
    private var indices: [String: Int] = [:]
    private var carried: [String: [String]] = [:]
    private(set) var switches: [String: Bool] = [:]

    init(_ data: Data) throws {
        guard let domain = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let raw = domain["trackedApplications"] as? Data,
              let entries = try PropertyListSerialization.propertyList(from: raw, format: nil) as? [Any],
              entries.count.isMultiple(of: 2) else { throw Failure.unsupported }
        self.entries = entries
        let owners = stride(from: 0, to: entries.count, by: 2).map { Self.identity(entries[$0]) }
        guard owners.isEmpty || owners.contains(where: { $0 != nil }) else { throw Failure.unsupported }
        let counts = Dictionary(grouping: owners.compactMap { $0 }, by: { $0 }).mapValues(\.count)
        for (position, owner) in owners.enumerated() {
            guard let owner, counts[owner] == 1, !Self.isSystem(owner), !Self.isOurs(owner),
                  let record = entries[position * 2 + 1] as? [String: Any],
                  let flag = record["isAllowed"] as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID()
            else { continue }
            if let location = record["location"], Self.identity(location) != owner { continue }
            let items = (record["menuItemLocations"] as? [Any] ?? []).compactMap(Self.identity)
            // Hiding a switch that carries our own toggle would leave no way back.
            guard !items.contains(where: Self.isOurs) else { continue }
            indices[owner] = position * 2 + 1
            switches[owner] = flag.boolValue
            carried[owner] = items.filter { $0 != owner }
        }
    }

    /// A bundle identifier, or the file URL of a program without one.
    private static func identity(_ location: Any) -> String? {
        guard let location = location as? [String: Any] else { return nil }
        if let bundle = location["bundle"] as? [String: Any] { return bundle["_0"] as? String }
        guard let program = (location["adhocBinary"] as? [String: Any])?["_0"] as? [String: Any],
              program["base"] == nil, let url = program["relative"] as? String, url.hasPrefix("file:///")
        else { return nil }
        return url
    }

    /// The file behind an identity that is not a bundle identifier.
    static func program(_ id: String) -> URL? { id.hasPrefix("file:///") ? URL(string: id) : nil }

    private static func isSystem(_ id: String) -> Bool { id.lowercased().hasPrefix("com.apple.") }

    private static func isOurs(_ id: String) -> Bool {
        if let program = program(id) { return program.path.hasPrefix(Bundle.main.bundlePath + "/") }
        return id.lowercased().hasPrefix("com.vorssaint.") || id == Bundle.main.bundleIdentifier
    }

    /// The owner and the other apps whose icons its switch last carried.
    func members(of owner: String) -> [String] {
        [owner] + (carried[owner] ?? []).filter { Self.program($0) == nil }
    }

    func changing(_ changes: [String: Bool]) throws -> Data {
        var items = entries
        for (id, value) in changes {
            guard let index = indices[id], var record = items[index] as? [String: Any] else {
                throw Failure.unsupported
            }
            record["isAllowed"] = value
            items[index] = record
        }
        return try PropertyListSerialization.data(fromPropertyList: items, format: .binary, options: 0)
    }
}

/// All calls run on one serial queue. Only a true -> false transition belongs
/// to us. A pre-existing false must never turn into a restore instruction.
struct MenuBarAppTransaction {
    let read: () throws -> Data
    /// Only the encoded trackedApplications value, never the outer preferences.
    let write: (Data) throws -> Void
    let journal: (Set<String>) throws -> Void

    struct Outcome {
        let list: MenuBarAppList
        let owned: Set<String>
        /// The system may still write an older copy back. Look again shortly.
        let changed: Bool
    }

    /// A restored app leaves the journal on the next pass that finds its switch
    /// on, not in the pass that wrote it: MenuBarAgent can overwrite the value
    /// with its own stale copy, and quitting leaves no time to notice.
    func apply(hidden: Set<String>, owned: Set<String>) throws -> Outcome {
        let snapshot = try read()
        var list = try MenuBarAppList(snapshot)
        let switches = list.switches
        let hiding = hidden.filter { switches[$0] == true }
        let restoring = owned.subtracting(hidden).filter { switches[$0] == false }
        // An app can be missing for a while, such as during an update.
        let kept = owned.filter { switches[$0] == nil || switches[$0] == false }
        let next = kept.union(hiding)
        guard !hiding.isEmpty || !restoring.isEmpty else {
            if next != owned { try journal(next) }
            return Outcome(list: list, owned: next, changed: false)
        }
        var changes = Dictionary(uniqueKeysWithValues: hiding.map { ($0, false) })
        for id in restoring { changes[id] = true }
        let output = try list.changing(changes)
        try journal(owned.union(hiding))
        // Do not write a stale list after a concurrent Settings edit.
        do {
            guard try read() == snapshot else { throw MenuBarAppList.Failure.changed }
        } catch {
            try journal(owned)
            throw error
        }
        try write(output)
        list = try MenuBarAppList(read())
        let verified = list.switches
        guard changes.allSatisfy({ verified[$0.key] == $0.value }) else {
            throw MenuBarAppList.Failure.verification
        }
        if next != owned.union(hiding) { try journal(next) }
        return Outcome(list: list, owned: next, changed: true)
    }
}
