//
//  SettingsModelTests.swift
//  HiddenBarTests
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import XCTest

/// Contract: the Settings window's decisions, per build. Runs in both schemes,
/// so `SettingsBuild.current` is the App Store build in one run and the direct
/// build in the other.
/// Serves: SettingsModel.swift (tabs, status card state, auto-hide popup, preview edge).
/// Mock boundary: none; pure values.
final class SettingsModelTests: XCTestCase {

    // MARK: tabs per build

    // Given this test bundle's build flags
    // When listing the Settings tabs on macOS 27 with the Icons pane registered
    // Then the direct build shows it second and the App Store build never shows it
    func test_currentBuild_tabsMatchItsFlags() {
        let tabs = SettingsTab.visibleTabs(build: .current, osMajorVersion: 27, menuBarAppsAvailable: true)
        #if HIDDENBAR_NATIVE_VISIBILITY
        XCTAssertEqual(SettingsBuild.current, .direct)
        XCTAssertEqual(tabs, [.general, .menuBarApps, .appearance, .advanced, .about])
        #else
        XCTAssertEqual(SettingsBuild.current, .appStore)
        XCTAssertEqual(tabs, [.general, .appearance, .advanced, .about])
        #endif
    }

    // Given each build, OS and registration
    // When listing the tabs
    // Then Icons needs all three: direct build, macOS 27, the pane registered
    func test_menuBarAppsTab_onlyWithPinnedSections() {
        let base: [SettingsTab] = [.general, .appearance, .advanced, .about]
        XCTAssertEqual(SettingsTab.visibleTabs(build: .direct, osMajorVersion: 27, menuBarAppsAvailable: false), base)
        XCTAssertEqual(SettingsTab.visibleTabs(build: .direct, osMajorVersion: 26, menuBarAppsAvailable: true), base)
        XCTAssertEqual(SettingsTab.visibleTabs(build: .appStore, osMajorVersion: 27, menuBarAppsAvailable: true), base)
        XCTAssertEqual(SettingsTab.visibleTabs(build: .direct, osMajorVersion: 28, menuBarAppsAvailable: true),
                       [.general, .menuBarApps, .appearance, .advanced, .about])
    }

    // MARK: status card

    // Given every combination of build, OS, install location and permission
    // When picking the status card
    // Then macOS 26 is always fine, the App Store build on 27 says so, and the
    //      direct build asks for the move before the permission
    func test_statusCard_picksTheMostBlockingState() {
        func status(_ build: SettingsBuild, _ os: Int, inApplications: Bool = true, axMissing: Bool = false) -> SettingsStatus {
            SettingsStatus.resolve(build: build, osMajorVersion: os, runsFromApplicationsFolder: inApplications, accessibilityMissing: axMissing)
        }
        XCTAssertEqual(status(.direct, 26, inApplications: false, axMissing: true), .working)
        XCTAssertEqual(status(.appStore, 26), .working)
        XCTAssertEqual(status(.appStore, 27), .appStoreOnMacOS27)
        XCTAssertEqual(status(.appStore, 27, inApplications: false, axMissing: true), .appStoreOnMacOS27)
        XCTAssertEqual(status(.direct, 27), .working)
        XCTAssertEqual(status(.direct, 27, axMissing: true), .needsAccessibility)
        XCTAssertEqual(status(.direct, 27, inApplications: false), .outsideApplications)
        XCTAssertEqual(status(.direct, 27, inApplications: false, axMissing: true), .outsideApplications)
        XCTAssertFalse(SettingsStatus.working.isWarning)
        XCTAssertTrue([SettingsStatus.needsAccessibility, .outsideApplications, .appStoreOnMacOS27].allSatisfy(\.isWarning))
    }

    // Given Hidden Bar opened from a translocated or temporary path
    // When the status card names the folder it runs from
    // Then it says "a temporary folder", not the random folder name ("d.")
    func test_statusCard_namesATemporaryFolderPlainly() {
        let temporary = ["/private/var/folders/ab/xyz/T/AppTranslocation/1234-ABCD/d/Hidden Bar.app",
                         "/var/folders/ab/xyz/T/Hidden Bar.app",
                         "/private/tmp/x/Hidden Bar.app",
                         "/tmp/Hidden Bar.app"]
        for path in temporary {
            XCTAssertTrue(RunningFolder.isTemporary(URL(fileURLWithPath: path)), path)
            XCTAssertEqual(RunningFolder.displayName(of: URL(fileURLWithPath: path), displayName: { _ in "d." }),
                           "a temporary folder".localized, path)
        }
        let downloads = URL(fileURLWithPath: "/Users/x/Downloads/Hidden Bar.app")
        XCTAssertFalse(RunningFolder.isTemporary(downloads))
        XCTAssertEqual(RunningFolder.displayName(of: downloads, displayName: { $0 == "/Users/x/Downloads" ? "Downloads" : "?" }), "Downloads")
    }

    // MARK: preview edge

    func test_previewBoundary_followsTheEngine() {
        XCTAssertEqual(PreviewBoundary.forEngine(native: true), .arrow)
        XCTAssertEqual(PreviewBoundary.forEngine(native: false), .separator)
        XCTAssertTrue(SettingsBuild.direct.usesNativeEngine(osMajorVersion: 27))
        XCTAssertFalse(SettingsBuild.direct.usesNativeEngine(osMajorVersion: 26))
        XCTAssertFalse(SettingsBuild.appStore.usesNativeEngine(osMajorVersion: 27))
    }

    // MARK: auto-hide popup

    // Given the stored pair (isAutoHide, delay)
    // When the popup reads it
    // Then off reads as Never, each known delay as its entry, and an unknown delay as 5 seconds like the old popup
    func test_autoHide_readsTheStoredPair() {
        XCTAssertEqual(AutoHideChoice(isAutoHide: false, seconds: 30), .never)
        for delay in AutoHideChoice.delays {
            XCTAssertEqual(AutoHideChoice(isAutoHide: true, seconds: delay), .after(seconds: delay))
        }
        XCTAssertEqual(AutoHideChoice(isAutoHide: true, seconds: 7), .after(seconds: 5))
        XCTAssertEqual(AutoHideChoice.all.count, 10)
        XCTAssertEqual(AutoHideChoice.after(seconds: 120).titleKey, "After %d minutes")
        XCTAssertEqual(AutoHideChoice.after(seconds: 60).titleKey, "After 1 minute")
    }

    // Coulisse: counting from the pointer waits the rest of the delay after it left the bar.
    func testAutoHideTimingCountsFromThePointer() {
        XCTAssertEqual(AutoHideTiming.remaining(delay: 5, now: 100, pointerLastInMenuBar: 98, countsFromPointer: true), 3)
        XCTAssertEqual(AutoHideTiming.remaining(delay: 5, now: 100, pointerLastInMenuBar: 90, countsFromPointer: true), 0)
        XCTAssertEqual(AutoHideTiming.remaining(delay: 5, now: 100, pointerLastInMenuBar: 98, countsFromPointer: false), 0)
        XCTAssertEqual(AutoHideTiming.remaining(delay: 5, now: 100, pointerLastInMenuBar: nil, countsFromPointer: true), 0)
        XCTAssertEqual(AutoHideChoice.all.first, .never)
    }

    // Given each popup entry
    // When it is picked
    // Then Never turns auto-hide off and leaves the delay alone; every other entry turns it on with its delay
    func test_autoHide_writesTheSameKeysAsBefore() {
        XCTAssertEqual(AutoHideChoice.never.stored.isAutoHide, false)
        XCTAssertNil(AutoHideChoice.never.stored.seconds)
        for choice in AutoHideChoice.all.dropFirst() {
            XCTAssertTrue(choice.stored.isAutoHide)
            let seconds = try? XCTUnwrap(choice.stored.seconds)
            XCTAssertEqual(AutoHideChoice(isAutoHide: true, seconds: seconds ?? -1), choice, "round trip for \(choice)")
            XCTAssertEqual(AutoHideChoice.all[choice.index], choice)
        }
    }
}

// Coulisse: "Show every icon" follows the displays, and a collapse by hand is the
// controller's to keep (it stops asking for an expand).
final class DisplayShowAllPolicyTests: XCTestCase {
    func testModes() {
        let laptopOnly = DisplayCounts(builtIn: 1, external: 0)
        let laptopAndMonitor = DisplayCounts(builtIn: 1, external: 1)
        let closedOnMonitor = DisplayCounts(builtIn: 0, external: 1)
        for displays in [laptopOnly, laptopAndMonitor, closedOnMonitor] {
            XCTAssertFalse(DisplayShowAllPolicy.showsAll(.never, displays: displays))
        }
        XCTAssertFalse(DisplayShowAllPolicy.showsAll(.externalConnected, displays: laptopOnly))
        XCTAssertTrue(DisplayShowAllPolicy.showsAll(.externalConnected, displays: laptopAndMonitor))
        XCTAssertFalse(DisplayShowAllPolicy.showsAll(.externalOnly, displays: laptopAndMonitor))
        XCTAssertTrue(DisplayShowAllPolicy.showsAll(.externalOnly, displays: closedOnMonitor))
        XCTAssertEqual(DisplayShowAllMode(storedValue: "bogus"), .never)
    }

    func testSteps() {
        XCTAssertEqual(DisplayShowAllPolicy.step(showsAll: true, isCollapsed: true, expandedForDisplays: false), .expand)
        XCTAssertEqual(DisplayShowAllPolicy.step(showsAll: true, isCollapsed: false, expandedForDisplays: false), .none,
                       "a bar the user expanded is not taken over")
        XCTAssertEqual(DisplayShowAllPolicy.step(showsAll: false, isCollapsed: false, expandedForDisplays: true), .collapse)
        XCTAssertEqual(DisplayShowAllPolicy.step(showsAll: false, isCollapsed: false, expandedForDisplays: false), .none,
                       "a bar the user expanded stays when a display goes")
    }
}

// Coulisse: icon spacing reads back the choice whose values macOS holds, and the
// tint color round-trips through its stored hex.
final class BarAppearanceTests: XCTestCase {
    func testSpacingMatchesStoredValues() {
        XCTAssertEqual(IconSpacing.matching(spacing: nil, padding: nil), .normal)
        XCTAssertEqual(IconSpacing.matching(spacing: 8, padding: 8), .compact)
        XCTAssertEqual(IconSpacing.matching(spacing: 4, padding: 6), .tighter)
        XCTAssertEqual(IconSpacing.matching(spacing: 11, padding: 3), .normal, "values set by hand read as normal")
    }

    func testTintColorRoundTripsAndFallsBack() {
        XCTAssertEqual(MenuBarTintColor.hex(of: MenuBarTintColor.color(hex: "#1E90FF")), "#1E90FF")
        XCTAssertEqual(MenuBarTintColor.hex(of: MenuBarTintColor.color(hex: "nonsense")), MenuBarTintColor.defaultHex)
    }

    func testBandIsTheMenuBarStrip() {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        XCTAssertEqual(MenuBarTintColor.band(frame: frame, visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944)),
                       CGRect(x: 0, y: 944, width: 1512, height: 38))
        XCTAssertNil(MenuBarTintColor.band(frame: frame, visibleFrame: frame), "an auto-hidden menu bar has no strip")
    }
}

// Coulisse: the tint stays off a display a full-screen window fills, and « is
// searched outside the menus and windows MenuBarAgent also hosts.
final class FullScreenAndOverflowSearchTests: XCTestCase {
    func testAWindowAsLargeAsTheDisplayIsFullScreen() {
        let display = CGRect(x: 0, y: 0, width: 1512, height: 982)
        XCTAssertTrue(MenuBarTintColor.coversDisplay([CGRect(x: 0, y: 0, width: 1512, height: 982)], display: display))
        XCTAssertFalse(MenuBarTintColor.coversDisplay([CGRect(x: 0, y: 33, width: 1512, height: 949)], display: display),
                       "a maximized window leaves the menu bar strip")
        XCTAssertFalse(MenuBarTintColor.coversDisplay([], display: display))
    }

    func testFullScreenShowsTheTintOnlyWhileTheBarIsDrawn() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        XCTAssertTrue(MenuBarTintColor.barDrawn([CGRect(x: 0, y: 0, width: 1920, height: 30)], display: display))
        XCTAssertFalse(MenuBarTintColor.barDrawn([], display: display), "a hidden full-screen bar has no window")
        XCTAssertFalse(MenuBarTintColor.barDrawn([CGRect(x: 0, y: 0, width: 1920, height: 1080)], display: display))
        XCTAssertEqual(MenuBarTintColor.barFrame([CGRect(x: 0, y: -12, width: 1920, height: 30)], display: display),
                       CGRect(x: 0, y: -12, width: 1920, height: 30), "a bar halfway through its slide")
        XCTAssertNil(MenuBarTintColor.barFrame([CGRect(x: 0, y: -30, width: 1920, height: 30)], display: display), "fully above the screen")
        let bar = CGRect(x: 0, y: 0, width: 1920, height: 30)
        XCTAssertTrue(MenuBarTintState(covered: false, barFrame: nil).showsTint, "a desktop bar always has its tint")
        XCTAssertTrue(MenuBarTintState(covered: true, barFrame: bar).showsTint, "the full-screen bar as it slides in")
        XCTAssertFalse(MenuBarTintState(covered: true, barFrame: nil).showsTint, "no strip left over a full-screen app")
        XCTAssertEqual(MenuBarTintState(covered: true, barFrame: bar).shape,
                       MenuBarTintState(covered: true, barFrame: bar.offsetBy(dx: 0, dy: -10)).shape, "a slide moves, it does not rebuild")
    }

    func testTheTintLeavesMissionControlAlone() {
        XCTAssertTrue(MenuBarTintColor.windowBehavior.contains(.transient), "hidden by Mission Control")
        XCTAssertFalse(MenuBarTintColor.windowBehavior.contains(.stationary), "stationary stays over the spaces strip")
        XCTAssertFalse(MenuBarTintColor.windowBehavior.contains(.canJoinAllSpaces), "each space has its own tint")
    }

    func testPollsFrameByFrameOnlyWhereTheBarMaySlide() {
        let desk = MenuBarTintState(covered: false, barFrame: nil)
        let full = MenuBarTintState(covered: true, barFrame: nil)
        let shown = MenuBarTintState(covered: true, barFrame: CGRect(x: 0, y: 0, width: 1920, height: 30))
        func interval(_ state: [MenuBarTintState], near: Bool) -> TimeInterval {
            MenuBarTintColor.pollInterval(state: state, pointerNearTopOfCovered: near, idle: 0.5, watch: 0.12, follow: 1.0 / 60)
        }
        XCTAssertEqual(interval([desk], near: false), 0.5)
        XCTAssertEqual(interval([full], near: false), 0.12)
        XCTAssertEqual(interval([full], near: true), 1.0 / 60)
        XCTAssertEqual(interval([shown], near: false), 1.0 / 60)
    }

    func testTheTintGoesOverAnOpaqueBarAndBehindASeeThroughOne() {
        XCTAssertEqual(MenuBarTintColor.level(menuBarLevel: 24, barIsOpaque: false), 23)
        XCTAssertEqual(MenuBarTintColor.level(menuBarLevel: 24, barIsOpaque: true), 24)
    }
}
