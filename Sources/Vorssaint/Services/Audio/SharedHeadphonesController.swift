// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The audio hardware calls a share makes, so the sequence around them can be
/// tested without touching a real device. Every result is read back from the
/// HAL rather than assumed from a call that returned without error.
protocol SharedHeadphonesHAL: AnyObject {
    /// Which of `MixerRoutingSupport.sharedHeadphonesDeviceUIDs` exist now.
    func existingSharedDeviceUIDs() -> [String]
    func createSharedDevice(uid: String, members: [String]) -> Bool
    /// True once no device with that UID exists.
    func destroySharedDevice(uid: String) -> Bool
    func setDefaultOutput(uid: String) -> Bool
    func defaultOutputUID() -> String?
    /// Every member in the composition, connected or not.
    func memberUIDs(ofShared uid: String) -> [String]
    /// The members the device actually plays through.
    func activeMemberUIDs(ofShared uid: String) -> [String]
}

/// What the outputs look like when a share decision is made.
struct SharedHeadphonesSnapshot: Equatable {
    /// Connected outputs that would join a share, whatever their number.
    var eligibleUIDs: [String]
    /// Outputs that can be the system default, the shared devices excluded,
    /// in the mixer's display order.
    var availableUIDs: [String]

    var memberUIDs: [String] {
        eligibleUIDs.count >= MixerRoutingSupport.sharedHeadphonesMinimumMembers ? eligibleUIDs : []
    }
}

/// The steps of starting, replacing and ending a share. A step that fails
/// leaves the sound where it was playing, and the state needed to finish the
/// job on the next device change.
final class SharedHeadphonesController {
    enum Failure: Equatable {
        /// The device could not be built; the sound did not move.
        case couldNotCreate
        /// The device was built but would not become the output; it was removed
        /// and the sound stayed where it was.
        case couldNotSelect
        /// The sound could not be moved off the share, which keeps playing.
        case couldNotRestore
        /// The sound moved, but the device would not go; removal is retried.
        case couldNotRemove
        /// Fewer than two pairs joined, so the sound went back to one output.
        case tooFewJoined
    }

    enum Outcome: Equatable {
        case unchanged
        /// A share started or was rebuilt for these headphones; whether each one
        /// plays is known only after `confirmParticipation`.
        case started([String])
        case ended
        case failed(Failure)
    }

    let hal: SharedHeadphonesHAL
    private(set) var previousOutputUID: String?
    /// The candidates the device was last built from, so a pair that will not
    /// join is not rebuilt for on every device change.
    private(set) var rebuiltFor: [String]?
    /// The headphones the user stopped sharing or moved the sound away from.
    private(set) var declinedFor: Set<String>?
    private(set) var failure: Failure?
    /// Requested members of a share that has not been checked yet.
    private(set) var awaitingConfirmation: [String]?

    init(hal: SharedHeadphonesHAL) {
        self.hal = hal
    }

    /// The shared device macOS plays through now, asked of the HAL.
    var playingSharedUID: String? {
        guard let current = hal.defaultOutputUID(),
              MixerRoutingSupport.isSharedHeadphonesDeviceUID(current),
              hal.existingSharedDeviceUIDs().contains(current) else { return nil }
        return current
    }

    // MARK: - Start

    /// Builds a share for `members` under the UID not in use, selects it, and
    /// only then removes the share it replaces. Creation or selection failing
    /// leaves the previous route playing.
    @discardableResult
    func start(members: [String]) -> Outcome {
        guard members.count >= MixerRoutingSupport.sharedHeadphonesMinimumMembers else {
            return fail(.couldNotCreate)
        }
        let current = hal.defaultOutputUID()
        let replacing = playingSharedUID
        if let current, !MixerRoutingSupport.isSharedHeadphonesDeviceUID(current) { previousOutputUID = current }
        rebuiltFor = members
        // A failure is not retried automatically until the headphones change.
        declinedFor = Set(members)

        let uid = MixerRoutingSupport.sharedHeadphonesSpareUID(inUse: replacing)
        // A leftover under the spare UID is not playing, so it can go first.
        if hal.existingSharedDeviceUIDs().contains(uid), !hal.destroySharedDevice(uid: uid) {
            return fail(.couldNotCreate)
        }
        guard hal.createSharedDevice(uid: uid, members: members),
              hal.existingSharedDeviceUIDs().contains(uid) else {
            return fail(.couldNotCreate)
        }
        guard hal.setDefaultOutput(uid: uid), hal.defaultOutputUID() == uid else {
            // Put back whatever was playing if the attempt moved it, then drop
            // the device that never played.
            if let current, hal.defaultOutputUID() != current { _ = hal.setDefaultOutput(uid: current) }
            _ = hal.destroySharedDevice(uid: uid)
            return fail(.couldNotSelect)
        }
        // Not playing any more; a removal that fails is retried as a leftover.
        if let replacing { _ = hal.destroySharedDevice(uid: replacing) }
        failure = nil
        declinedFor = nil
        awaitingConfirmation = members
        return .started(members)
    }

    /// Reads which requested headphones the share plays on once the HAL has
    /// settled. With fewer than two, the share ends on the one that joined.
    func confirmParticipation(_ snapshot: SharedHeadphonesSnapshot)
        -> MixerRoutingSupport.SharedHeadphonesParticipation? {
        guard let requested = awaitingConfirmation else { return nil }
        awaitingConfirmation = nil
        guard let uid = playingSharedUID else { return nil }
        let participation = MixerRoutingSupport.SharedHeadphonesParticipation(
            requested: requested, active: hal.activeMemberUIDs(ofShared: uid))
        if !participation.isSharing {
            let target = participation.joined.first
                ?? restoreTarget(members: [], snapshot: snapshot)
            if end(sharedUID: uid, movingTo: target) { failure = .tooFewJoined }
        }
        return participation
    }

    // MARK: - Stop

    /// The user's Stop: the sound goes back to where it was, and automatic
    /// sharing leaves these headphones alone until they change.
    @discardableResult
    func stop(_ snapshot: SharedHeadphonesSnapshot) -> Outcome {
        declinedFor = snapshot.memberUIDs.isEmpty ? nil : Set(snapshot.memberUIDs)
        guard let uid = playingSharedUID else { return removeLeftovers() ? .ended : .failed(.couldNotRemove) }
        let target = restoreTarget(members: hal.memberUIDs(ofShared: uid), snapshot: snapshot)
        return end(sharedUID: uid, movingTo: target) ? .ended : .failed(failure ?? .couldNotRestore)
    }

    /// Quitting or turning the mixer off. A share still playing hands the
    /// sound back; one the user already moved away from is removed without
    /// changing the output they chose.
    func shutDown(_ snapshot: SharedHeadphonesSnapshot) {
        awaitingConfirmation = nil
        guard let uid = playingSharedUID else {
            _ = removeLeftovers()
            return
        }
        for other in hal.existingSharedDeviceUIDs() where other != uid {
            _ = hal.destroySharedDevice(uid: other)
        }
        _ = end(sharedUID: uid, movingTo: restoreTarget(members: hal.memberUIDs(ofShared: uid),
                                                        snapshot: snapshot))
    }

    // MARK: - Reconcile

    /// A new request from the user, such as turning automatic sharing on,
    /// outweighs an earlier stop.
    func liftDecline() {
        declinedFor = nil
    }

    func reconcile(_ snapshot: SharedHeadphonesSnapshot, autoShare: Bool) -> Outcome {
        declinedFor = MixerRoutingSupport.sharedHeadphonesDecline(declinedFor,
                                                                   connected: Set(snapshot.eligibleUIDs))
        let existing = hal.existingSharedDeviceUIDs()
        let playing = playingSharedUID
        // A replaced device whose removal failed, or one from an earlier
        // launch, is not playing: remove it without touching the output.
        if playing != nil {
            for uid in existing where uid != playing { _ = hal.destroySharedDevice(uid: uid) }
        }
        let members: [String]
        if let playing {
            // Until the share settled its active list can still be filling in.
            members = awaitingConfirmation == nil
                ? hal.activeMemberUIDs(ofShared: playing) : hal.memberUIDs(ofShared: playing)
        } else {
            members = []
        }
        let action = MixerRoutingSupport.sharedHeadphonesAction(
            deviceExists: !existing.isEmpty,
            currentUID: hal.defaultOutputUID(),
            memberUIDs: members,
            availableUIDs: Set(snapshot.availableUIDs),
            candidateUIDs: snapshot.memberUIDs,
            previousUID: previousOutputUID,
            rebuiltFor: rebuiltFor,
            autoShare: autoShare,
            declinedFor: declinedFor)
        switch action {
        case .keep:
            return .unchanged
        case .remove:
            // The user sent the sound elsewhere; do not take it straight back.
            declinedFor = snapshot.memberUIDs.isEmpty ? nil : Set(snapshot.memberUIDs)
            return removeLeftovers() ? .ended : .failed(.couldNotRemove)
        case .fallBack(let target):
            guard let playing else { return .unchanged }
            let ended = end(sharedUID: playing,
                            movingTo: target ?? restoreTarget(members: [], snapshot: snapshot))
            return ended ? .ended : .failed(failure ?? .couldNotRestore)
        case .rebuild, .start:
            return start(members: snapshot.memberUIDs)
        }
    }

    // MARK: - Steps

    /// Moves the sound to `target`, checks it arrived, then removes the share.
    /// Any step failing keeps the state, so the next change can finish it.
    private func end(sharedUID: String, movingTo target: String?) -> Bool {
        awaitingConfirmation = nil
        if let target {
            guard hal.setDefaultOutput(uid: target), hal.defaultOutputUID() == target else {
                failure = .couldNotRestore
                return false
            }
        }
        guard hal.destroySharedDevice(uid: sharedUID) else {
            failure = .couldNotRemove
            return false
        }
        previousOutputUID = nil
        rebuiltFor = nil
        failure = nil
        return true
    }

    /// Removes shared devices that are not playing. The output is not touched.
    private func removeLeftovers() -> Bool {
        let playing = playingSharedUID
        var removed = true
        for uid in hal.existingSharedDeviceUIDs() where uid != playing {
            removed = hal.destroySharedDevice(uid: uid) && removed
        }
        if removed, playing == nil {
            previousOutputUID = nil
            rebuiltFor = nil
            awaitingConfirmation = nil
            failure = nil
        } else if !removed {
            failure = .couldNotRemove
        }
        return removed
    }

    /// The output in use before sharing, then a member still connected, then
    /// the first available output. Nil only when nothing else can play.
    private func restoreTarget(members: [String], snapshot: SharedHeadphonesSnapshot) -> String? {
        MixerRoutingSupport.sharedHeadphonesRestoreUID(previousUID: previousOutputUID,
                                                       memberUIDs: members,
                                                       availableUIDs: Set(snapshot.availableUIDs))
            ?? snapshot.availableUIDs.first { !MixerRoutingSupport.isSharedHeadphonesDeviceUID($0) }
    }

    private func fail(_ failure: Failure) -> Outcome {
        self.failure = failure
        return .failed(failure)
    }
}
