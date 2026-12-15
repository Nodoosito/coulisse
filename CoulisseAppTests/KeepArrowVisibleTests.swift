//
//  KeepArrowVisibleTests.swift
//  CoulisseAppTests
//
//  Copyright © 2026 Lucas Minelli. MIT license.
//

import XCTest
@testable import Coulisse

/// Contract: to bring the arrow back out of macOS's «, the shown app next to the
/// arrow is hidden first: the leftmost on a left-to-right bar, never macOS's own
/// items, an app already moved, one off every display, or one that is not shown.
/// Serves: KeepArrowVisiblePolicy. Mock boundary: plain inventory items.
final class KeepArrowVisibleTests: XCTestCase {
    private func item(_ bundle: String, x: CGFloat, system: Bool = false) -> MenuBarInventoryItem {
        MenuBarInventoryItem(bundleIdentifier: bundle, frame: CGRect(x: x, y: 0, width: 30, height: 24),
                             systemIdentifier: system ? "com.apple.menuextra.clock" : nil)
    }

    private let onDisplay: (CGRect) -> Bool = { $0.minX >= 0 }

    func test_hidesTheShownAppNextToTheArrow() {
        let items = [item("com.memory", x: 900), item("com.battery", x: 1000), item("com.hidden", x: 700),
                     item("com.apple.controlcenter", x: 850, system: true), item("com.offscreen", x: -40)]
        let shown: Set<String> = ["com.memory", "com.battery", "com.apple.controlcenter", "com.offscreen"]
        XCTAssertEqual(KeepArrowVisiblePolicy.appToHide(items: items, shown: shown, excluded: [], isOnDisplay: onDisplay, isLTR: true),
                       "com.memory")
        XCTAssertEqual(KeepArrowVisiblePolicy.appToHide(items: items, shown: shown, excluded: ["com.memory"], isOnDisplay: onDisplay, isLTR: true),
                       "com.battery", "an app moved already is skipped")
        XCTAssertEqual(KeepArrowVisiblePolicy.appToHide(items: items, shown: shown, excluded: [], isOnDisplay: onDisplay, isLTR: false),
                       "com.battery", "a right-to-left bar overflows from the other side")
        XCTAssertNil(KeepArrowVisiblePolicy.appToHide(items: items, shown: shown, excluded: ["com.memory", "com.battery"],
                                                      isOnDisplay: onDisplay, isLTR: true),
                     "macOS's items and icons off the displays are never picked")
    }
}
