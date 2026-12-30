// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Display mode choices and the mirror transaction, against in-memory
/// CoreGraphics calls. No display is reconfigured.
enum DisplayMirroringTests {
    typealias Display = DisplayMirroringSupport.Display
    typealias Mode = DisplayMirroringSupport.Mode

    static let builtIn = Display(id: 1, isBuiltIn: true, isActive: true, mirrorsDisplayID: nil)
    static let external = Display(id: 2, isBuiltIn: false, isActive: true, mirrorsDisplayID: nil)
    static let secondExternal = Display(id: 3, isBuiltIn: false, isActive: true, mirrorsDisplayID: nil)

    final class Hardware {
        var beginResult: CGError = .success
        var configureResult: CGError = .success
        var completeResult: CGError = .success
        var begins = 0
        var cancels = 0
        var transactions: [(display: CGDirectDisplayID, master: CGDirectDisplayID)] = []
        var completes: [CGConfigureOption] = []
        var onConfigure: (() -> Void)?
    }

    static func operations(_ hardware: Hardware,
                           mirrorSources: @escaping (CGDirectDisplayID) -> CGDirectDisplayID? = { _ in nil })
        -> DisplayMirroringService.Operations {
        DisplayMirroringService.Operations(
            mirrorSource: mirrorSources,
            begin: {
                hardware.begins += 1
                return hardware.beginResult == .success ? OpaquePointer(bitPattern: 1) : nil
            },
            configure: { _, display, master in
                hardware.transactions.append((display, master))
                hardware.onConfigure?()
                return hardware.configureResult
            },
            complete: { _, option in
                hardware.completes.append(option)
                return hardware.completeResult
            },
            cancel: { _ in hardware.cancels += 1 })
    }

    static func run(_ suite: TestSuite) {
        choicesAndPlans(suite)
        transactions(suite)
        mirrorReadback(suite)
    }

    static func choicesAndPlans(_ suite: TestSuite) {
        let builtInInactive = Display(id: 1, isBuiltIn: true, isActive: false, mirrorsDisplayID: nil)
        let builtInMirroring = Display(id: 1, isBuiltIn: true, isActive: true, mirrorsDisplayID: 2)
        let externalInactive = Display(id: 2, isBuiltIn: false, isActive: false, mirrorsDisplayID: nil)
        let mirroringBuiltIn = Display(id: 2, isBuiltIn: false, isActive: true, mirrorsDisplayID: 1)
        let mirroringOther = Display(id: 2, isBuiltIn: false, isActive: true, mirrorsDisplayID: 3)
        let displays = [builtIn, external, secondExternal]

        suite.expect(DisplayMirroringSupport.builtInSource(in: displays)?.id == 1,
                     "the active built-in panel is the mirror source")
        suite.expect(DisplayMirroringSupport.builtInSource(in: [external, secondExternal]) == nil,
                     "no built-in panel means no mirror source")
        suite.expect(DisplayMirroringSupport.builtInSource(in: [builtInInactive, external]) == nil,
                     "a built-in panel that is off cannot be mirrored")
        suite.expect(DisplayMirroringSupport.builtInSource(in: [builtInMirroring, external]) == nil,
                     "a built-in panel already mirroring another display is not a source")

        suite.expect(DisplayMirroringSupport.choices(for: external, in: displays) == [.extended, .mirrorBuiltIn],
                     "an active external display beside the built-in panel offers both modes")
        suite.expect(DisplayMirroringSupport.choices(for: builtIn, in: displays).isEmpty,
                     "the built-in panel gets no picker of its own")
        suite.expect(DisplayMirroringSupport.choices(for: externalInactive, in: displays).isEmpty,
                     "a display that is off offers no mode")
        suite.expect(DisplayMirroringSupport.choices(for: external, in: [external]).isEmpty,
                     "a lone external display has no built-in panel to mirror")
        suite.expect(DisplayMirroringSupport.choices(for: external, in: [builtInInactive, external]).isEmpty,
                     "no choice while the built-in panel is off")
        suite.expect(DisplayMirroringSupport.choices(for: external, in: [builtInMirroring, external]).isEmpty,
                     "a built-in panel already following another display leaves nothing to mirror")
        suite.expect(DisplayMirroringSupport.choices(for: mirroringOther,
                                                     in: [builtIn, mirroringOther, secondExternal]).isEmpty,
                     "a display mirroring another external monitor is left out")

        suite.expect(DisplayMirroringSupport.mode(of: external, in: displays) == .extended,
                     "an independent external display is extended")
        suite.expect(DisplayMirroringSupport.mode(of: mirroringBuiltIn, in: [builtIn, mirroringBuiltIn]) == .mirrorBuiltIn,
                     "a display mirroring the built-in panel is in mirror mode")
        suite.expect(DisplayMirroringSupport.mode(of: mirroringOther,
                                                  in: [builtIn, mirroringOther, secondExternal]) == .extended,
                     "a display mirroring another monitor never reads as mirroring the built-in panel")

        suite.expect(DisplayMirroringSupport.plan(for: .mirrorBuiltIn, display: external, in: displays)
                        == .init(display: 2, master: 1),
                     "mirroring points the external display at the built-in panel")
        suite.expect(DisplayMirroringSupport.plan(for: .extended, display: external, in: displays) == nil,
                     "an independent display is already extended")
        suite.expect(DisplayMirroringSupport.plan(for: .mirrorBuiltIn, display: mirroringBuiltIn,
                                                  in: [builtIn, mirroringBuiltIn]) == nil,
                     "mirroring an already mirrored display changes nothing")
        suite.expect(DisplayMirroringSupport.plan(for: .extended, display: mirroringBuiltIn,
                                                  in: [builtIn, mirroringBuiltIn])
                        == .init(display: 2, master: kCGNullDirectDisplay),
                     "Extended ends the mirror set")
        suite.expect(DisplayMirroringSupport.plan(for: .mirrorBuiltIn, display: builtIn, in: displays) == nil,
                     "the built-in panel itself has no plan")
        suite.expect(DisplayMirroringSupport.plan(for: .mirrorBuiltIn, display: externalInactive, in: displays) == nil,
                     "a display that is off has no plan")
        suite.expect(DisplayMirroringSupport.plan(for: .mirrorBuiltIn, display: external, in: [external]) == nil,
                     "no plan without a built-in source")
        suite.expect(DisplayMirroringSupport.plan(for: .extended, display: mirroringOther,
                                                  in: [builtIn, mirroringOther, secondExternal]) == nil,
                     "a monitor outside this picker's modes is not reconfigured")
    }

    static func transactions(_ suite: TestSuite) {
        let displays = [builtIn, external]
        let hardware = Hardware()
        let service = DisplayMirroringService(operations: operations(hardware))
        var pendingDuring: Set<CGDirectDisplayID> = []
        var revisionDuring = -1
        hardware.onConfigure = {
            pendingDuring = service.pendingDisplayIDs
            revisionDuring = service.revision
        }
        service.apply(.mirrorBuiltIn, to: 2, in: displays)
        suite.expect(hardware.begins == 1 && hardware.transactions.count == 1
                        && hardware.transactions.first?.display == 2 && hardware.transactions.first?.master == 1,
                     "mirroring the built-in configures the external display as the follower")
        suite.expect(hardware.completes == [.permanently] && hardware.cancels == 0,
                     "the mirror change completes permanently")
        suite.expect(pendingDuring == [2] && revisionDuring == 0,
                     "the display is pending while its transaction runs")
        suite.expect(service.pendingDisplayIDs.isEmpty && service.failedDisplayIDs.isEmpty && service.revision == 1,
                     "a successful change clears pending and failure and moves the revision")

        service.apply(.mirrorBuiltIn, to: 2, in: [builtIn, Display(id: 2, isBuiltIn: false, isActive: true, mirrorsDisplayID: 1)])
        suite.expect(hardware.begins == 1 && service.revision == 1,
                     "choosing the mode a display is already in runs no transaction")

        let unmirrorHardware = Hardware()
        let unmirrorService = DisplayMirroringService(operations: operations(unmirrorHardware))
        unmirrorService.apply(.extended, to: 2,
                              in: [builtIn, Display(id: 2, isBuiltIn: false, isActive: true, mirrorsDisplayID: 1)])
        suite.expect(unmirrorHardware.transactions.first?.display == 2
                        && unmirrorHardware.transactions.first?.master == kCGNullDirectDisplay
                        && unmirrorHardware.completes == [.permanently],
                     "Extended stops the external display mirroring the built-in panel")
        suite.expect(unmirrorService.failedDisplayIDs.isEmpty && unmirrorService.revision == 1,
                     "a successful unmirror leaves no failure")

        let refusedHardware = Hardware()
        refusedHardware.configureResult = .notImplemented
        let refusedService = DisplayMirroringService(operations: operations(refusedHardware))
        refusedService.apply(.mirrorBuiltIn, to: 2, in: displays)
        suite.expect(refusedHardware.cancels == 1 && refusedHardware.completes.isEmpty
                        && refusedHardware.transactions.count == 1,
                     "a refused mirror cancels the transaction instead of completing it")
        suite.expect(refusedService.failedDisplayIDs == [2] && refusedService.pendingDisplayIDs.isEmpty,
                     "a refused mirror names the display and clears pending")
        refusedHardware.configureResult = .success
        refusedService.apply(.mirrorBuiltIn, to: 2, in: displays)
        suite.expect(refusedService.failedDisplayIDs.isEmpty && refusedHardware.completes == [.permanently],
                     "a later accepted change clears the earlier failure")

        let unopenedHardware = Hardware()
        unopenedHardware.beginResult = .notImplemented
        let unopenedService = DisplayMirroringService(operations: operations(unopenedHardware))
        unopenedService.apply(.mirrorBuiltIn, to: 2, in: displays)
        suite.expect(unopenedHardware.begins == 1 && unopenedHardware.transactions.isEmpty
                        && unopenedHardware.completes.isEmpty && unopenedHardware.cancels == 0,
                     "a transaction that does not begin configures and cancels nothing")
        suite.expect(unopenedService.failedDisplayIDs == [2] && unopenedService.revision == 1,
                     "a transaction that does not begin reports failure")

        let unfinishedHardware = Hardware()
        unfinishedHardware.completeResult = .failure
        let unfinishedService = DisplayMirroringService(operations: operations(unfinishedHardware))
        unfinishedService.apply(.mirrorBuiltIn, to: 2, in: displays)
        suite.expect(unfinishedHardware.completes == [.permanently] && unfinishedHardware.cancels == 0,
                     "a failed commit is not cancelled after the fact")
        suite.expect(unfinishedService.failedDisplayIDs == [2] && unfinishedService.pendingDisplayIDs.isEmpty,
                     "a transaction that does not complete reports failure")

        let nestedHardware = Hardware()
        let nestedService = DisplayMirroringService(operations: operations(nestedHardware))
        nestedHardware.onConfigure = {
            nestedService.apply(.mirrorBuiltIn, to: 3, in: [builtIn, external, secondExternal])
        }
        nestedService.apply(.mirrorBuiltIn, to: 2, in: [builtIn, external, secondExternal])
        suite.expect(nestedHardware.begins == 1 && nestedHardware.transactions.count == 1,
                     "a second change asked for during a transaction waits for the next user action")
        suite.expect(nestedService.failedDisplayIDs.isEmpty && nestedService.revision == 1,
                     "the ignored nested request leaves no failure")

        let unknownHardware = Hardware()
        let unknownService = DisplayMirroringService(operations: operations(unknownHardware))
        unknownService.apply(.mirrorBuiltIn, to: 99, in: displays)
        suite.expect(unknownHardware.begins == 0 && unknownService.revision == 0,
                     "a display outside the current picture is not configured")

        let backgroundHardware = Hardware()
        let backgroundService = DisplayMirroringService(operations: operations(backgroundHardware))
        let finished = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            backgroundService.apply(.mirrorBuiltIn, to: 2, in: displays)
            finished.signal()
        }
        finished.wait()
        suite.expect(backgroundHardware.begins == 0 && backgroundService.revision == 0,
                     "a change off the main thread is refused")
    }

    static func mirrorReadback(_ suite: TestSuite) {
        let hardware = Hardware()
        let service = DisplayMirroringService(operations: operations(hardware) { id in
            id == 2 ? 1 : nil
        })
        suite.expect(service.mirrorSource(of: 2) == 1 && service.mirrorSource(of: 1) == nil
                        && service.mirrorSource(of: 3) == nil,
                     "the mirror source reads which display a display follows, and nil when it follows none")
    }
}
