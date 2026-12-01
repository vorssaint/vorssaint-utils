// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum AutoClickerSessionState {
    static func isSessionActive(
        sessionDictionary: [String: Any]?,
        consoleActive: Bool = true,
        screenLocked: Bool = false
    ) -> Bool {
        consoleActive
            && !screenLocked
            && SessionActivitySupport.isOnConsole(sessionDictionary)
            && !KeepAwakeAutomationSupport.isScreenLocked(sessionDictionary: sessionDictionary)
    }
}

final class AutoClickerRunner {
    struct State: Equatable {
        let isRunning: Bool
        let clickCount: Int
        let currentMacroStepIndex: Int?
    }

    private enum ClickReservation {
        case skipped
        case reserved(count: Int, reachedLimit: Bool)
    }

    private let workerQueue: DispatchQueue
    private let stateQueue: DispatchQueue
    private let sessionActive: () -> Bool
    private let cursorLocation: () -> CGPoint
    private let clickExecutor: (_ point: CGPoint, _ warpCursor: Bool, _ button: AutoClickerButton, _ clickCount: Int) -> Bool
    private let onStateChange: (State) -> Void

    private let lock = NSLock()
    private var runningFlag = false
    private var activeRunID: UInt64 = 0
    private var workerClickCount = 0
    private var timer: DispatchSourceTimer?
    private var macroStopSemaphore: DispatchSemaphore?
    private var pendingMacroWorkItem: DispatchWorkItem?

    var isRunning: Bool {
        lock.withLock { runningFlag }
    }

    init(
        workerQueue: DispatchQueue = DispatchQueue(label: "com.vorssaint.autoclicker", qos: .userInteractive),
        stateQueue: DispatchQueue = .main,
        sessionActive: @escaping () -> Bool,
        cursorLocation: @escaping () -> CGPoint = { CGEvent(source: nil)?.location ?? .zero },
        clickExecutor: @escaping (_ point: CGPoint, _ warpCursor: Bool, _ button: AutoClickerButton, _ clickCount: Int) -> Bool,
        onStateChange: @escaping (State) -> Void = { _ in }
    ) {
        self.workerQueue = workerQueue
        self.stateQueue = stateQueue
        self.sessionActive = sessionActive
        self.cursorLocation = cursorLocation
        self.clickExecutor = clickExecutor
        self.onStateChange = onStateChange
    }

    deinit {
        lock.withLock {
            clearPendingWorkLocked()
        }
    }

    @discardableResult
    func startSingle(
        intervalMs: Int,
        button: AutoClickerButton,
        repeatLimit: Int,
        targetMode: AutoClickerTargetMode,
        fixedPoint: CGPoint
    ) -> Bool {
        guard sessionActive() else { return false }
        if targetMode == .fixedPoint, !AutoClickerCoordinates.isValidPoint(fixedPoint) {
            return false
        }

        let effectiveInterval = AutoClickerCoordinates.clampedDelayMs(intervalMs == 0 ? 100 : intervalMs)
        let normalizedLimit = max(0, repeatLimit)

        let runID: UInt64? = lock.withLock {
            guard !runningFlag else { return nil }
            clearPendingWorkLocked()
            runningFlag = true
            workerClickCount = 0
            return activeRunID
        }
        guard let runID else { return false }

        let sourceTimer = DispatchSource.makeTimerSource(queue: workerQueue)
        sourceTimer.schedule(
            deadline: .now(),
            repeating: .milliseconds(effectiveInterval)
        )
        sourceTimer.setEventHandler { [weak self] in
            guard let self else { return }
            guard self.sessionActive() else {
                self.stop(runID: runID)
                return
            }

            let reservation = self.reserveSingleClick(runID: runID, repeatLimit: normalizedLimit)
            guard case let .reserved(newCount, reachedLimit) = reservation else { return }

            let point = targetMode == .fixedPoint ? fixedPoint : self.cursorLocation()
            guard AutoClickerCoordinates.isValidPoint(point) else {
                self.stop(runID: runID, finalClickCount: newCount - 1)
                return
            }

            let posted = self.clickExecutor(point, targetMode == .fixedPoint, button, 1)
            guard posted else {
                self.stop(runID: runID, finalClickCount: newCount - 1)
                return
            }

            if reachedLimit {
                self.stop(runID: runID, finalClickCount: newCount)
            } else {
                self.publishState(
                    State(isRunning: true, clickCount: newCount, currentMacroStepIndex: nil),
                    expectedRunID: runID,
                    requireRunning: true
                )
            }
        }

        let installed = lock.withLock { () -> Bool in
            guard runningFlag, activeRunID == runID else { return false }
            timer = sourceTimer
            return true
        }
        guard installed else {
            sourceTimer.setEventHandler {}
            sourceTimer.cancel()
            return false
        }

        publishState(
            State(isRunning: true, clickCount: 0, currentMacroStepIndex: nil),
            expectedRunID: runID,
            requireRunning: true
        )
        sourceTimer.resume()
        return true
    }

    @discardableResult
    func startMacro(steps: [AutoClickerMacroStep], repeatCount: Int) -> Bool {
        guard !steps.isEmpty, sessionActive() else { return false }
        guard steps.allSatisfy({ AutoClickerCoordinates.isValidPoint(x: $0.x, y: $0.y) }) else {
            return false
        }

        let normalizedRepeatLimit = max(0, repeatCount)
        let semaphore = DispatchSemaphore(value: 0)

        let runID: UInt64? = lock.withLock {
            guard !runningFlag else { return nil }
            clearPendingWorkLocked()
            runningFlag = true
            workerClickCount = 0
            macroStopSemaphore = semaphore
            return activeRunID
        }
        guard let runID else { return false }

        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            var cycle = 0
            while self.shouldContinue(runID: runID) {
                guard self.sessionActive() else {
                    self.stop(runID: runID)
                    return
                }
                if normalizedRepeatLimit > 0 && cycle >= normalizedRepeatLimit {
                    break
                }

                for (index, step) in steps.enumerated() {
                    guard self.shouldContinue(runID: runID) else { break }
                    guard self.sessionActive() else {
                        self.stop(runID: runID)
                        return
                    }
                    guard AutoClickerCoordinates.isValidPoint(x: step.x, y: step.y) else {
                        self.stop(runID: runID)
                        return
                    }

                    let reservedCount = self.reserveMacroClick(runID: runID)
                    guard let newCount = reservedCount else { break }

                    self.publishState(
                        State(isRunning: true, clickCount: newCount - 1, currentMacroStepIndex: index),
                        expectedRunID: runID,
                        requireRunning: true
                    )

                    let point = CGPoint(x: step.x, y: step.y)
                    let posted = self.clickExecutor(point, true, step.button, step.clickCount)
                    guard posted else {
                        self.stop(runID: runID, finalClickCount: newCount - 1)
                        return
                    }

                    self.publishState(
                        State(isRunning: true, clickCount: newCount, currentMacroStepIndex: index),
                        expectedRunID: runID,
                        requireRunning: true
                    )

                    let delay = AutoClickerCoordinates.clampedDelayMs(step.delayAfterMs)
                    if semaphore.wait(timeout: .now() + .milliseconds(delay)) == .success {
                        break
                    }
                    guard self.sessionActive() else {
                        self.stop(runID: runID)
                        return
                    }
                }

                cycle += 1
            }

            self.stop(runID: runID)
        }

        let installed = lock.withLock { () -> Bool in
            guard runningFlag, activeRunID == runID else { return false }
            pendingMacroWorkItem = workItem
            return true
        }
        guard installed else {
            workItem.cancel()
            return false
        }

        publishState(
            State(isRunning: true, clickCount: 0, currentMacroStepIndex: 0),
            expectedRunID: runID,
            requireRunning: true
        )
        workerQueue.async(execute: workItem)
        return true
    }

    func stop(runID: UInt64? = nil, finalClickCount: Int? = nil) {
        let result: (stoppedRunID: UInt64, count: Int)? = lock.withLock {
            if let expectedRunID = runID, expectedRunID != activeRunID {
                return nil
            }
            let countToReport = finalClickCount ?? workerClickCount
            clearPendingWorkLocked()
            return (activeRunID, countToReport)
        }
        guard let result else { return }

        publishState(
            State(isRunning: false, clickCount: result.count, currentMacroStepIndex: nil),
            expectedRunID: result.stoppedRunID,
            requireRunning: false
        )
    }

    func handleSessionInterruption() {
        stop()
    }

    // MARK: - Internal Synchronization

    private func clearPendingWorkLocked() {
        runningFlag = false
        activeRunID &+= 1
        workerClickCount = 0

        if let existingTimer = timer {
            existingTimer.setEventHandler {}
            existingTimer.cancel()
            timer = nil
        }
        if let workItem = pendingMacroWorkItem {
            workItem.cancel()
            pendingMacroWorkItem = nil
        }
        if let semaphore = macroStopSemaphore {
            semaphore.signal()
            macroStopSemaphore = nil
        }
    }

    private func shouldContinue(runID: UInt64) -> Bool {
        lock.withLock {
            runningFlag && activeRunID == runID
        }
    }

    private func reserveSingleClick(runID: UInt64, repeatLimit: Int) -> ClickReservation {
        let shouldStopNow: Bool
        let reservation: ClickReservation

        lock.lock()
        if !runningFlag || activeRunID != runID {
            shouldStopNow = false
            reservation = .skipped
        } else if repeatLimit > 0 && workerClickCount >= repeatLimit {
            runningFlag = false
            timer?.setEventHandler {}
            timer?.cancel()
            timer = nil
            shouldStopNow = true
            reservation = .skipped
        } else {
            workerClickCount += 1
            let newCount = workerClickCount
            let reachedLimit = repeatLimit > 0 && newCount >= repeatLimit
            if reachedLimit {
                runningFlag = false
                timer?.setEventHandler {}
                timer?.cancel()
                timer = nil
            }
            shouldStopNow = false
            reservation = .reserved(count: newCount, reachedLimit: reachedLimit)
        }
        lock.unlock()

        if shouldStopNow {
            stop(runID: runID)
        }
        return reservation
    }

    private func reserveMacroClick(runID: UInt64) -> Int? {
        lock.withLock {
            guard runningFlag, activeRunID == runID else { return nil }
            workerClickCount += 1
            return workerClickCount
        }
    }

    private func publishState(_ state: State, expectedRunID: UInt64, requireRunning: Bool) {
        let deliver = { [weak self] in
            guard let self else { return }
            let stillValid = self.lock.withLock {
                self.activeRunID == expectedRunID && (!requireRunning || self.runningFlag)
            }
            guard stillValid else { return }
            self.onStateChange(state)
        }

        if stateQueue === DispatchQueue.main && Thread.isMainThread {
            deliver()
        } else {
            stateQueue.async(execute: deliver)
        }
    }
}
