// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import CoreGraphics
import Foundation
import os

/// Applies the display mode picked for an external display: its own extended
/// desktop, or a mirror of the built-in panel. One display reconfiguration
/// transaction with the public Quartz Display Services calls, saved
/// permanently the way System Settings saves it.
///
/// The transaction runs on the main thread only, for the same reason the
/// brightness service's display switching does: CoreGraphics runs a
/// reconfiguration's callbacks inline on the driving thread, and in this
/// process those callbacks are AppKit's.
final class DisplayMirroringService: ObservableObject {
    /// The CoreGraphics calls a transaction needs. Production uses the
    /// public functions; tests hand in in-memory ones.
    struct Operations {
        var mirrorSource: (CGDirectDisplayID) -> CGDirectDisplayID? = { id in
            let source = CGDisplayMirrorsDisplay(id)
            return source == kCGNullDirectDisplay ? nil : source
        }
        var begin: () -> CGDisplayConfigRef? = {
            var reference: CGDisplayConfigRef?
            return CGBeginDisplayConfiguration(&reference) == .success ? reference : nil
        }
        var configure: (CGDisplayConfigRef, CGDirectDisplayID, CGDirectDisplayID) -> CGError = {
            CGConfigureDisplayMirrorOfDisplay($0, $1, $2)
        }
        var complete: (CGDisplayConfigRef, CGConfigureOption) -> CGError = {
            CGCompleteDisplayConfiguration($0, $1)
        }
        var cancel: (CGDisplayConfigRef) -> Void = { CGCancelDisplayConfiguration($0) }
    }

    static let shared = DisplayMirroringService()

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "display-mirroring")

    @Published private(set) var pendingDisplayIDs = Set<CGDirectDisplayID>()
    @Published private(set) var failedDisplayIDs = Set<CGDirectDisplayID>()
    /// Moves after every finished attempt so views read CoreGraphics' mirror
    /// state again even when nothing else they observe changed.
    @Published private(set) var revision = 0

    private let operations: Operations

    init(operations: Operations = Operations()) {
        self.operations = operations
    }

    func isPending(_ id: CGDirectDisplayID) -> Bool {
        pendingDisplayIDs.contains(id)
    }

    func mirrorSource(of id: CGDirectDisplayID) -> CGDirectDisplayID? {
        operations.mirrorSource(id)
    }

    /// Applies `mode` to one display. `states` is the picture the choice was
    /// made from, read in the same pass as the mirror state it acts on.
    func apply(_ mode: DisplayMirroringSupport.Mode, to id: CGDirectDisplayID,
               in states: [DisplayMirroringSupport.Display]) {
        guard Thread.isMainThread else {
            Self.log.error("refused to change display \(id) mode off the main thread")
            return
        }
        guard pendingDisplayIDs.isEmpty,
              let display = states.first(where: { $0.id == id }),
              let plan = DisplayMirroringSupport.plan(for: mode, display: display, in: states) else { return }
        pendingDisplayIDs.insert(id)
        failedDisplayIDs.remove(id)
        let succeeded = commit(plan)
        pendingDisplayIDs.remove(id)
        if !succeeded { failedDisplayIDs.insert(id) }
        revision &+= 1
    }

    private func commit(_ plan: DisplayMirroringSupport.Plan) -> Bool {
        guard let configuration = operations.begin() else {
            Self.log.error("display \(plan.display) mirror: transaction did not begin")
            return false
        }
        guard operations.configure(configuration, plan.display, plan.master) == .success else {
            operations.cancel(configuration)
            Self.log.error("display \(plan.display) mirror \(plan.master): change refused")
            return false
        }
        guard operations.complete(configuration, .permanently) == .success else {
            Self.log.error("display \(plan.display) mirror \(plan.master): transaction did not complete")
            return false
        }
        return true
    }
}
