// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import CoreServices

/// Query Finder in columns, independent of window count. Like NotchMusicAutomation,
/// send Apple events directly to the running process from a worker queue.
struct FinderDuplicateEngine {
    private typealias Descriptor = NSAppleEventDescriptor
    private let finder: NSRunningApplication

    enum Failure: Error { case unavailable, changed, unverified }

    init() throws {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
        else { throw Failure.unavailable }
        finder = app
    }

    private func object(_ kind: OSType, _ form: OSType, _ data: Descriptor,
                        in parent: Descriptor = .null()) throws -> Descriptor {
        let record = Descriptor.record()
        record.setDescriptor(Descriptor(typeCode: kind), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(Descriptor(enumCode: form), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(data, forKeyword: AEKeyword(keyAEKeyData))
        record.setDescriptor(parent, forKeyword: AEKeyword(keyAEContainer))
        guard let result = record.coerce(toDescriptorType: typeObjectSpecifier) else { throw Failure.changed }
        return result
    }

    private func send(_ command: AEEventID, _ target: Descriptor) throws -> Descriptor {
        guard !finder.isTerminated else { throw Failure.changed }
        let event = Descriptor(eventClass: kAECoreSuite, eventID: command,
                               targetDescriptor: Descriptor(processIdentifier: finder.processIdentifier),
                               returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setParam(target, forKeyword: keyDirectObject)
        let reply = try event.sendEvent(options: [.waitForReply, .dontRecord], timeout: command == kAEClose ? 15 : 3)
        let code = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value ?? 0
        guard code == 0 else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(code)) }
        return reply.paramDescriptor(forKeyword: keyDirectObject) ?? .null()
    }

    private func column(_ code: OSType, ofTarget: Bool = false) throws -> [Descriptor] {
        guard let all = Descriptor(descriptorType: OSType(typeAbsoluteOrdinal), data: Descriptor(enumCode: OSType(kAEAll)).data)
        else { throw Failure.changed }
        let windows = try object(0x62726f77, OSType(formAbsolutePosition), all) // brow
        let parent = ofTarget
            ? try object(typeProperty, OSType(formPropertyID), Descriptor(typeCode: 0x66767467), in: windows) // fvtg
            : windows
        let result = try send(kAEGetData, object(typeProperty, OSType(formPropertyID), Descriptor(typeCode: code), in: parent))
        guard result.descriptorType == typeAEList else { throw Failure.changed }
        return try (0..<result.numberOfItems).map {
            guard let value = result.atIndex($0 + 1) else { throw Failure.changed }
            return value
        }
    }

    func ids() throws -> [Int] {
        try column(0x49442020).map { Int($0.int32Value) } // ID
    }

    func scan() throws -> [FinderFolderRecord] {
        // Finder sometimes reorders its list during a transition. Retry only the read.
        for attempt in 0...1 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.1) }
            let before = try ids()
            if before.isEmpty { return [] }
            let urls = try column(0x7055524c, ofTarget: true).map(\.stringValue) // pURL
            // Only special views such as Recents need the name column.
            let names = urls.contains { $0?.hasPrefix("file:") != true }
                ? try column(0x706e616d).map(\.stringValue) // pnam
                : Array<String?>(repeating: nil, count: urls.count)
            guard before.count == urls.count, before.count == names.count,
                  before == (try ids()), Set(before).count == before.count, !before.contains(0)
            else { continue }
            return before.indices.map { i in
                FinderFolderRecord(id: before[i], folder: FinderFolderRecord.location(
                    url: urls[i], name: names[i]))
            }
        }
        throw Failure.changed
    }

    func clean(_ selected: [FinderFolderRecord], existing: Set<Int>? = nil) throws -> Int {
        let groups = FinderFolderRecord.matches(in: selected, existing: existing)
        guard !groups.isEmpty else { return 0 }
        // Confirm the same members and keeper before sending any close events.
        guard try scan() == selected else { throw Failure.changed }
        // Finder accepts a list of explicit window specifiers in one close event.
        // A timeout may mean partial success. Never retry a destructive event.
        let extras = groups.flatMap { $0.dropFirst() }
        let windows = Descriptor.list()
        for id in extras {
            let window = try object(0x62726f77, OSType(formUniqueID), Descriptor(int32: Int32(id)))
            windows.insert(window, at: windows.numberOfItems + 1)
        }
        if existing != nil && !finder.isActive { throw Failure.changed }
        try Task.checkCancellation()
        guard !extras.isEmpty, windows.numberOfItems == extras.count else { throw Failure.changed }
        var closeError: Error?
        do { _ = try send(kAEClose, windows) }
        catch { closeError = error }

        // An error reply can arrive even after delivery. Verify by ID before
        // reporting the outcome. Never repeat the close request.
        return try Self.verify(groups: groups, closeError: closeError) { Set(try ids()) }
    }

    static func verify(groups: [[Int]], closeError: Error? = nil,
                       readIDs: () throws -> Set<Int>) throws -> Int {
        let extras = Set(groups.flatMap { $0.dropFirst() })
        let keepers = Set(groups.compactMap(\.first))
        for attempt in 0...2 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 0.12) }
            guard let remaining = try? readIDs(), keepers.isSubset(of: remaining) else { continue }
            let closed = extras.subtracting(remaining).count
            if closed == extras.count { return closed }
            if attempt == 2 {
                if closed > 0 { return closed }
                throw closeError ?? Failure.unverified
            }
        }
        throw Failure.unverified
    }
}
