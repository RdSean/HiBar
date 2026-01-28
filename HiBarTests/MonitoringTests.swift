//
//  MonitoringTests.swift
//  HiBarTests
//
//  Created by Claude on 2026/01/09.
//

import XCTest
@testable import HiBar

final class MonitoringTests: XCTestCase {

    // MARK: - ExclusionManager Tests

    func testHardExclusionForLoginWindow() throws {
        let policy = ExclusionManager.shared.evaluate(bundleId: "com.apple.loginwindow", appName: "loginwindow")
        XCTAssertEqual(policy, .hardExclude, "loginwindow should be hard excluded")
    }

    func testHardExclusionForDock() throws {
        let policy = ExclusionManager.shared.evaluate(bundleId: "com.apple.dock", appName: "Dock")
        XCTAssertEqual(policy, .hardExclude, "Dock should be hard excluded")
    }

    func testHardExclusionForWindowServer() throws {
        let policy = ExclusionManager.shared.evaluate(bundleId: "com.apple.WindowServer", appName: "WindowServer")
        XCTAssertEqual(policy, .hardExclude, "WindowServer should be hard excluded")
    }

    func testSoftExclusionForFinder() throws {
        let policy = ExclusionManager.shared.evaluate(bundleId: "com.apple.finder", appName: "Finder")
        XCTAssertEqual(policy, .softExclude, "Finder should be soft excluded by default")
    }

    func testSoftExclusionForSystemSettings() throws {
        let policy = ExclusionManager.shared.evaluate(bundleId: "com.apple.SystemSettings", appName: "System Settings")
        XCTAssertEqual(policy, .softExclude, "System Settings should be soft excluded by default")
    }

    func testPreventIdleForVideoPlayers() throws {
        let vlcPolicy = ExclusionManager.shared.evaluate(bundleId: "org.videolan.vlc", appName: "VLC")
        XCTAssertEqual(vlcPolicy, .preventIdle, "VLC should prevent idle")

        let iinaPolicy = ExclusionManager.shared.evaluate(bundleId: "com.colliderli.iina", appName: "IINA")
        XCTAssertEqual(iinaPolicy, .preventIdle, "IINA should prevent idle")
    }

    func testIdleTriggerForScreenSaver() throws {
        let policy = ExclusionManager.shared.evaluate(bundleId: "com.apple.ScreenSaver.Engine", appName: "ScreenSaverEngine")
        XCTAssertEqual(policy, .idleTrigger, "ScreenSaver should trigger idle state")
    }

    func testIncludeForRegularApps() throws {
        let xcodePolicy = ExclusionManager.shared.evaluate(bundleId: "com.apple.dt.Xcode", appName: "Xcode")
        XCTAssertEqual(xcodePolicy, .include, "Xcode should be included")

        let safariPolicy = ExclusionManager.shared.evaluate(bundleId: "com.apple.Safari", appName: "Safari")
        // Safari is in preventIdle list, so it should return .preventIdle, not .include
        XCTAssertEqual(safariPolicy, .preventIdle, "Safari should prevent idle (video playback support)")
    }

    func testNilBundleIdReturnsHardExclude() throws {
        let policy = ExclusionManager.shared.evaluate(bundleId: nil, appName: "Unknown")
        XCTAssertEqual(policy, .hardExclude, "Nil bundleId should be hard excluded")
    }

    // MARK: - ActivityMonitor Weight Calculation Tests

    func testFrontmostAppWeight() throws {
        let weight = ActivityMonitor.shared.calculateWeight(
            isFrontmost: true,
            isMouseOver: false,
            isVisible: true,
            recentInput: false
        )
        XCTAssertEqual(weight, ActivityMonitor.Weights.keyboardFocus, accuracy: 0.01, "Frontmost app should have keyboard focus weight")
    }

    func testFrontmostAppWithInputWeight() throws {
        let weight = ActivityMonitor.shared.calculateWeight(
            isFrontmost: true,
            isMouseOver: false,
            isVisible: true,
            recentInput: true
        )
        let expectedWeight = ActivityMonitor.Weights.keyboardFocus + ActivityMonitor.Weights.inputActiveBonus
        XCTAssertEqual(weight, expectedWeight, accuracy: 0.01, "Frontmost app with input should have higher weight")
    }

    func testMouseOverAppWeight() throws {
        let weight = ActivityMonitor.shared.calculateWeight(
            isFrontmost: false,
            isMouseOver: true,
            isVisible: true,
            recentInput: false
        )
        XCTAssertEqual(weight, ActivityMonitor.Weights.mouseHover, accuracy: 0.01, "Mouse-over app should have hover weight")
    }

    func testVisibleOnlyAppWeight() throws {
        let weight = ActivityMonitor.shared.calculateWeight(
            isFrontmost: false,
            isMouseOver: false,
            isVisible: true,
            recentInput: false
        )
        XCTAssertEqual(weight, ActivityMonitor.Weights.visible, accuracy: 0.01, "Visible-only app should have visible weight")
    }

    func testHiddenAppWeight() throws {
        let weight = ActivityMonitor.shared.calculateWeight(
            isFrontmost: false,
            isMouseOver: false,
            isVisible: false,
            recentInput: false
        )
        XCTAssertEqual(weight, 0.0, accuracy: 0.01, "Hidden app should have zero weight")
    }

    func testWeightHierarchy() throws {
        // Frontmost > MouseOver > Visible > Hidden
        let frontmost = ActivityMonitor.shared.calculateWeight(isFrontmost: true, isMouseOver: false, isVisible: true, recentInput: false)
        let mouseOver = ActivityMonitor.shared.calculateWeight(isFrontmost: false, isMouseOver: true, isVisible: true, recentInput: false)
        let visible = ActivityMonitor.shared.calculateWeight(isFrontmost: false, isMouseOver: false, isVisible: true, recentInput: false)
        let hidden = ActivityMonitor.shared.calculateWeight(isFrontmost: false, isMouseOver: false, isVisible: false, recentInput: false)

        XCTAssertGreaterThan(frontmost, mouseOver, "Frontmost should have higher weight than mouse-over")
        XCTAssertGreaterThan(mouseOver, visible, "Mouse-over should have higher weight than visible-only")
        XCTAssertGreaterThan(visible, hidden, "Visible should have higher weight than hidden")
    }

    // MARK: - SessionMonitor State Tests

    func testSessionMonitorInitialState() throws {
        // SessionMonitor is a singleton, so we can only test the exported state
        // In a real scenario, we'd mock the notifications, but for now we just verify the type
        let state = SessionMonitor.shared.state
        XCTAssertTrue([.active, .idle, .locked, .sleeping].contains(state), "Session state should be a valid value")
    }

    func testSystemIdleTimeIsNonNegative() throws {
        let idleTime = SessionMonitor.shared.getSystemIdleTime()
        XCTAssertGreaterThanOrEqual(idleTime, 0, "System idle time should be non-negative")
    }
}
