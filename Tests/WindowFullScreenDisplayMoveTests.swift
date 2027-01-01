// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum WindowFullScreenDisplayMoveTests {
    static func run(_ suite: TestSuite) {
        testTargetCapabilities(suite)
        testDisplayGeometry(suite)
        testHappyPathTransfer(suite)
        testUnavailableSpaceTopologyDegradesGracefully(suite)
        testRetriesAndTimeouts(suite)
        testRetargeting(suite)
        testDestinationDisappearedAndSnapBack(suite)
    }

    private static func testTargetCapabilities(_ suite: TestSuite) {
        suite.expect(WindowLayoutAction.nextDisplay.targetCapability == .displayMove
                && WindowLayoutAction.previousDisplay.targetCapability == .displayMove,
            "next and previous display actions accept full-screen and ordinary windows via displayMove")
        suite.expect(WindowLayoutAction.fullScreen.targetCapability == .fullScreen
                && WindowLayoutAction.center.targetCapability == .position
                && WindowLayoutAction.restore.targetCapability == .position
                && WindowLayoutAction.leftHalf.targetCapability == .frame,
            "existing window layout actions keep their target capabilities")

        suite.expect(WindowLayoutTargetCapability.displayMove.accepts(
                isFullScreen: true,
                canSetPosition: { false },
                canSetFrame: { false },
                canSetFullScreen: { true }),
            "displayMove accepts a native full-screen window even when AX frame writes are unavailable")
        suite.expect(!WindowLayoutTargetCapability.displayMove.accepts(
                isFullScreen: true,
                canSetPosition: { true },
                canSetFrame: { true },
                canSetFullScreen: { false }),
            "displayMove rejects a full-screen window whose AXFullScreen attribute is not settable")
        suite.expect(WindowLayoutTargetCapability.displayMove.accepts(
                isFullScreen: false,
                canSetPosition: { true },
                canSetFrame: { true },
                canSetFullScreen: { false }),
            "displayMove accepts an ordinary movable window even without full-screen support")
        suite.expect(!WindowLayoutTargetCapability.displayMove.accepts(
                isFullScreen: false,
                canSetPosition: { true },
                canSetFrame: { false },
                canSetFullScreen: { true }),
            "displayMove rejects an ordinary window that cannot be resized or moved")

        var queriedFrameForFullScreen = false
        suite.expect(!WindowLayoutTargetCapability.frame.accepts(
                isFullScreen: true,
                canSetPosition: { true },
                canSetFrame: { queriedFrameForFullScreen = true; return true },
                canSetFullScreen: { true }) && !queriedFrameForFullScreen,
            "ordinary frame actions still reject full-screen windows without extra AX queries")
    }

    private static func testDisplayGeometry(_ suite: TestSuite) {
        let left = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let middle = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let right = CGRect(x: 3432, y: 0, width: 1920, height: 1080)
        let screens = [left, middle, right]

        suite.expect(WindowLayoutGeometry.adjacentDisplayIndex(currentIndex: 0,
                                                               frames: [left],
                                                               movingForward: true) == nil,
            "single monitor has no adjacent display")
        suite.expect(WindowLayoutGeometry.adjacentDisplayIndex(currentIndex: 2,
                                                               frames: screens,
                                                               movingForward: true) == 0,
            "next display wraps from the last monitor back to the first")
        suite.expect(WindowLayoutGeometry.adjacentDisplayIndex(currentIndex: 0,
                                                               frames: screens,
                                                               movingForward: false) == 2,
            "previous display wraps from the first monitor to the last")

        suite.expect(WindowFullScreenDisplayMoveState.isFrame(
                CGRect(x: 1600, y: 100, width: 1200, height: 800),
                onDestination: middle,
                allScreens: screens),
            "window completely inside destination display counts as landed")
        suite.expect(!WindowFullScreenDisplayMoveState.isFrame(
                CGRect(x: 100, y: 100, width: 1200, height: 800),
                onDestination: middle,
                allScreens: screens),
            "window still on source display does not count as landed")
        suite.expect(!WindowFullScreenDisplayMoveState.isFrame(
                CGRect(x: 1012, y: 100, width: 1000, height: 800),
                onDestination: middle,
                allScreens: screens),
            "window split evenly across two displays does not count as landed on destination")
        suite.expect(!WindowFullScreenDisplayMoveState.isFrame(
                .zero,
                onDestination: middle,
                allScreens: screens),
            "empty window frame never counts as landed")
    }

    private static func testHappyPathTransfer(_ suite: TestSuite) {
        let source = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let destination = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let screens = [source, destination]
        let sourceWindow = CGRect(x: 100, y: 100, width: 1000, height: 700)
        let destinationWindow = CGRect(x: 1612, y: 100, width: 1000, height: 700)

        var state = WindowFullScreenDisplayMoveState(sourceDisplayID: 1, destinationDisplayID: 2)

        // Still in full screen: keep waiting.
        suite.expect(state.advance(by: 0.05, observation: .init(
                isFullScreen: true, isOnFullScreenSpace: true, canSetPosition: false,
                currentAppKitFrame: source, destinationFrame: destination, allScreenFrames: screens)) == .wait,
            "waits while AXFullScreen is still true")

        // AXFullScreen cleared, but WindowServer still reports fullscreen Space: keep waiting.
        suite.expect(state.advance(by: 0.05, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: true, canSetPosition: true,
                currentAppKitFrame: sourceWindow, destinationFrame: destination, allScreenFrames: screens)) == .wait,
            "waits while the window still sits on a native fullscreen Space")

        // Exited full screen and left fullscreen Space: enters post-exit settle.
        suite.expect(state.advance(by: 0.05, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: sourceWindow, destinationFrame: destination, allScreenFrames: screens)) == .wait,
            "transitions into post-exit settle once fullscreen exit finishes")

        // After post-exit settle delay, applies destination frame.
        suite.expect(state.advance(by: WindowFullScreenDisplayMoveState.postExitSettleDelay, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: sourceWindow, destinationFrame: destination, allScreenFrames: screens))
                == .applyDestinationFrame,
            "requests moving the window to the destination display after post-exit settle")

        // Window has landed on destination display: enters pre-fullscreen settle.
        suite.expect(state.advance(by: 0.05, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: destinationWindow, destinationFrame: destination, allScreenFrames: screens)) == .wait,
            "enters pre-fullscreen settle once the window lands on the destination display")

        // After pre-fullscreen settle delay, requests entering full screen.
        suite.expect(state.advance(by: WindowFullScreenDisplayMoveState.preEnterSettleDelay, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: destinationWindow, destinationFrame: destination, allScreenFrames: screens))
                == .requestEnterFullScreen,
            "requests re-entering full screen after destination settle")

        // Full screen confirmed.
        suite.expect(state.advance(by: 0.05, observation: .init(
                isFullScreen: true, isOnFullScreenSpace: true, canSetPosition: false,
                currentAppKitFrame: destination, destinationFrame: destination, allScreenFrames: screens)) == .completed,
            "completes once full screen is active on the destination display")
    }

    private static func testUnavailableSpaceTopologyDegradesGracefully(_ suite: TestSuite) {
        let source = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let destination = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let screens = [source, destination]
        let sourceWindow = CGRect(x: 100, y: 100, width: 1000, height: 700)

        var state = WindowFullScreenDisplayMoveState(sourceDisplayID: 1, destinationDisplayID: 2)
        suite.expect(state.advance(by: 0.05, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: nil, canSetPosition: true,
                currentAppKitFrame: sourceWindow, destinationFrame: destination, allScreenFrames: screens)) == .wait,
            "accepts nil Space topology when AX confirms full screen exited")
        suite.expect(state.advance(by: WindowFullScreenDisplayMoveState.postExitSettleDelay, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: nil, canSetPosition: true,
                currentAppKitFrame: sourceWindow, destinationFrame: destination, allScreenFrames: screens))
                == .applyDestinationFrame,
            "proceeds to move frame even when private Space topology is unavailable")
    }

    private static func testRetriesAndTimeouts(_ suite: TestSuite) {
        let source = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let destination = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let screens = [source, destination]
        let sourceWindow = CGRect(x: 100, y: 100, width: 1000, height: 700)
        let destinationWindow = CGRect(x: 1612, y: 100, width: 1000, height: 700)

        // Exit timeout
        var exitTimeoutState = WindowFullScreenDisplayMoveState(sourceDisplayID: 1, destinationDisplayID: 2)
        suite.expect(exitTimeoutState.advance(by: WindowFullScreenDisplayMoveState.exitTimeout, observation: .init(
                isFullScreen: true, isOnFullScreenSpace: true, canSetPosition: false,
                currentAppKitFrame: source, destinationFrame: destination, allScreenFrames: screens)) == .failed,
            "fails cleanly when exiting full screen times out")

        // Move retry and timeout
        var moveState = WindowFullScreenDisplayMoveState(sourceDisplayID: 1, destinationDisplayID: 2)
        _ = moveState.advance(by: 0.05, observation: .init(
            isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
            currentAppKitFrame: sourceWindow, destinationFrame: destination, allScreenFrames: screens))
        _ = moveState.advance(by: WindowFullScreenDisplayMoveState.postExitSettleDelay, observation: .init(
            isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
            currentAppKitFrame: sourceWindow, destinationFrame: destination, allScreenFrames: screens))
        suite.expect(moveState.advance(by: WindowFullScreenDisplayMoveState.moveRetryInterval, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: sourceWindow, destinationFrame: destination, allScreenFrames: screens))
                == .applyDestinationFrame,
            "retries applying destination frame if the window stays on the source display")
        suite.expect(moveState.advance(by: WindowFullScreenDisplayMoveState.moveTimeout, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: sourceWindow, destinationFrame: destination, allScreenFrames: screens)) == .failed,
            "fails cleanly when the window never reaches the destination display")

        // Enter full screen retry and timeout
        var enterState = WindowFullScreenDisplayMoveState(sourceDisplayID: 1, destinationDisplayID: 2)
        enterState.phase = .enteringFullScreen(elapsed: 0, enterAttempts: 1)
        suite.expect(enterState.advance(by: WindowFullScreenDisplayMoveState.enterRetryInterval, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: destinationWindow, destinationFrame: destination, allScreenFrames: screens))
                == .requestEnterFullScreen,
            "retries entering full screen if the first AXFullScreen write did not take")
        suite.expect(enterState.advance(by: WindowFullScreenDisplayMoveState.enterTimeout, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: destinationWindow, destinationFrame: destination, allScreenFrames: screens))
                == .failed,
            "fails cleanly when re-entering full screen times out")
    }

    private static func testRetargeting(_ suite: TestSuite) {
        let source = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let middle = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let right = CGRect(x: 3432, y: 0, width: 1920, height: 1080)
        let screens = [source, middle, right]
        let sourceWindow = CGRect(x: 100, y: 100, width: 1000, height: 700)

        var state = WindowFullScreenDisplayMoveState(sourceDisplayID: 1, destinationDisplayID: 2)
        suite.expect(state.retarget(to: 3) && state.destinationDisplayID == 3,
            "retargets destination display while exiting full screen")

        // Retargeting back to source display skips frame move and re-enters full screen.
        var roundTrip = WindowFullScreenDisplayMoveState(sourceDisplayID: 1, destinationDisplayID: 2)
        suite.expect(roundTrip.retarget(to: 1), "allows retargeting back to the source display")
        _ = roundTrip.advance(by: 0.05, observation: .init(
            isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
            currentAppKitFrame: sourceWindow, destinationFrame: source, allScreenFrames: screens))
        suite.expect(roundTrip.advance(by: WindowFullScreenDisplayMoveState.postExitSettleDelay, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: sourceWindow, destinationFrame: source, allScreenFrames: screens))
                == .requestEnterFullScreen,
            "skips moving when retargeted back to the source display")

        // Retargeting during enteringFullScreen is rejected.
        var entering = WindowFullScreenDisplayMoveState(sourceDisplayID: 1, destinationDisplayID: 2)
        entering.phase = .enteringFullScreen(elapsed: 0.1, enterAttempts: 1)
        suite.expect(!entering.retarget(to: 3) && entering.destinationDisplayID == 2,
            "does not retarget once re-entering full screen has begun")
    }

    private static func testDestinationDisappearedAndSnapBack(_ suite: TestSuite) {
        let source = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let destination = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let screens = [source, destination]
        let sourceWindow = CGRect(x: 100, y: 100, width: 1000, height: 700)

        var disconnected = WindowFullScreenDisplayMoveState(sourceDisplayID: 1, destinationDisplayID: 2)
        disconnected.phase = .movingToDestination(elapsed: 0.1, applyAttempts: 1)
        suite.expect(disconnected.advance(by: 0.05, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: sourceWindow, destinationFrame: nil, allScreenFrames: [source])) == .failed,
            "fails cleanly if the destination display disconnects mid-transfer")

        var snappedBack = WindowFullScreenDisplayMoveState(sourceDisplayID: 1, destinationDisplayID: 2)
        snappedBack.phase = .settlingBeforeFullScreen(elapsed: 0.05)
        suite.expect(snappedBack.advance(by: 0.05, observation: .init(
                isFullScreen: false, isOnFullScreenSpace: false, canSetPosition: true,
                currentAppKitFrame: sourceWindow, destinationFrame: destination, allScreenFrames: screens)) == .failed,
            "aborts instead of entering full screen on the wrong display if the window snaps back")
    }
}
