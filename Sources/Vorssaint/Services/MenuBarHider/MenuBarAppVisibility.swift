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
/// Preserve unknown records, including apps for which the system has no switch.
struct MenuBarAppList {
    enum Failure: Error { case unsupported, changed, unavailable, verification }
    private var entries: [Any]
    private var indices: [String: Int] = [:]
    private(set) var shared: [String: [String]] = [:]
    private(set) var allowed: [String: Bool] = [:]

    private(set) var manual: [String: Bool] = [:]
    var switches: [String: Bool] { allowed.merging(manual) { first, _ in first } }

    // Consent applies only to this exact set of applications under this host.
    static func groupKey(_ host: String, _ children: [String]) -> String {
        ":group:" + ([host] + children.sorted()).joined(separator: "+")
    }

    init(_ data: Data) throws {
        guard let domain = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let raw = domain["trackedApplications"] as? Data,
              let entries = try PropertyListSerialization.propertyList(from: raw, format: nil) as? [Any],
              entries.count.isMultiple(of: 2) else { throw Failure.unsupported }
        self.entries = entries
        func bundleID(_ location: Any) -> String? {
            guard let item = location as? [String: Any],
                  let bundle = item["bundle"] as? [String: Any] else { return nil }
            return bundle["_0"] as? String
        }
        func eligible(_ id: String) -> Bool {
            id.contains(".") && id.rangeOfCharacter(from: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_").inverted) == nil &&
                !id.lowercased().hasPrefix("com.apple.") && !id.lowercased().hasPrefix("com.vorssaint.") &&
                id != Bundle.main.bundleIdentifier
        }
        var groups: [String: (Int, Bool)] = [:]
        var seen = Set<String>()
        for i in stride(from: 0, to: entries.count, by: 2) {
            guard let id = bundleID(entries[i]), eligible(id) else { continue }
            guard seen.insert(id).inserted else {
                indices[id] = nil
                allowed[id] = nil
                groups[id] = nil
                continue
            }
            guard let record = entries[i+1] as? [String: Any] else { continue }
            // A switch can belong to one app and carry the icon of another.
            if let location = record["location"], bundleID(location) != id { continue }
            if let locations = record["menuItemLocations"] {
                guard let items = locations as? [Any] else { continue }
                let associated = items.compactMap(bundleID)
                let others = Set(associated).subtracting([id])
                if !others.isEmpty || items.count != associated.count {
                    shared[id] = others.sorted()
                    if items.count == associated.count, others.allSatisfy(eligible),
                       let flag = record["isAllowed"] as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID() {
                        groups[id] = (i+1, flag.boolValue)
                    }
                    continue
                }
            }
            guard let flag = record["isAllowed"] as? NSNumber,
                  CFGetTypeID(flag) == CFBooleanGetTypeID() else { continue }
            indices[id] = i+1
            allowed[id] = flag.boolValue
        }
        // An independent-looking entry may also be listed by a different host.
        for child in shared.values.joined() {
            indices[child] = nil
            allowed[child] = nil
        }
        let children = Dictionary(grouping: shared.values.joined(), by: { $0 })
        for (host, entry) in groups {
            guard let members = shared[host], children[host] == nil,
                  members.allSatisfy({ child in !seen.contains(child) && children[child]?.count == 1 }) else { continue }
            let key = Self.groupKey(host, members)
            indices[key] = entry.0
            manual[key] = entry.1
        }
        if !entries.isEmpty && !stride(from: 0, to: entries.count, by: 2).contains(where: { bundleID(entries[$0]) != nil }) {
            throw Failure.unsupported
        }
    }

    /// Every app a switch shows or hides, for its row in Settings.
    func members(of key: String) -> [String] {
        shared.first { Self.groupKey($0.key, $0.value) == key }.map { [$0.key] + $0.value } ?? [key]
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
