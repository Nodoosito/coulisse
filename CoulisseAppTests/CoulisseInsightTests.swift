//
//  CoulisseInsightTests.swift
//  CoulisseAppTests
//
//  Copyright © 2026 Lucas Minelli. MIT license.
//

import XCTest
@testable import Coulisse

/// Contract: the icon window lists the shown apps macOS keeps in its «; an icon
/// "changes" when its text or width does, not on a first reading; suggestions
/// wait a week, propose hiding icons left unopened and showing hidden ones
/// opened often, skip macOS's own and dismissed ones.
/// Serves: IconWindowModel.overflowTiles, ChangeWatchPolicy, IconUsagePolicy.
/// Mock boundary: plain values, no clock, no Accessibility.
final class CoulisseInsightTests: XCTestCase {
    private func app(_ name: String, _ section: MenuBarSection, running: Bool = true) -> PaletteCandidate {
        PaletteCandidate(bundleIdentifier: "com.\(name.lowercased())", name: name, section: section, isRunning: running)
    }

    func test_overflowTiles_listShownAppsInTheButton() {
        let candidates = [app("Zoom", .visible), app("Memory", .visible), app("Paste", .hidden), app("Gone", .visible, running: false)]
        let tiles = IconWindowModel.overflowTiles(candidates: candidates, inOverflow: ["com.zoom", "com.memory", "com.paste", "com.gone"], query: "")
        XCTAssertEqual(tiles.map(\.name), ["Memory", "Zoom"], "only running shown apps, by name")
        XCTAssertEqual(IconWindowModel.overflowTiles(candidates: candidates, inOverflow: ["com.zoom", "com.memory"], query: "zo").map(\.name), ["Zoom"])
    }

    func test_changeWatch_textOrWidth() {
        let base = IconSignature(titles: ["3"], widths: [24])
        XCTAssertFalse(ChangeWatchPolicy.changed(from: nil, to: base), "a first reading is a baseline")
        XCTAssertFalse(ChangeWatchPolicy.changed(from: base, to: base))
        XCTAssertTrue(ChangeWatchPolicy.changed(from: base, to: IconSignature(titles: ["4"], widths: [24])))
        XCTAssertTrue(ChangeWatchPolicy.changed(from: base, to: IconSignature(titles: ["3"], widths: [40])))
        XCTAssertFalse(ChangeWatchPolicy.changed(from: base, to: IconSignature(titles: ["3", ""], widths: [24, 24])),
                       "an icon that comes or goes sets a new baseline")
    }

    func test_suggestions_waitAWeek_thenHideUnusedAndShowUsed() {
        let day = IconUsagePolicy.day
        let now: TimeInterval = 100 * day
        let apps: [IconUsagePolicy.App] = [
            .init(bundle: "com.memory", section: .visible, isRunning: true),
            .init(bundle: "com.zoom", section: .visible, isRunning: true),
            .init(bundle: "com.paste", section: .hidden, isRunning: true),
            .init(bundle: "com.apple.wifi", section: .visible, isRunning: true),
        ]
        let uses: [String: [TimeInterval]] = [
            "com.zoom": [now - day],
            "com.paste": (1...6).map { now - Double($0) * 3600 },
        ]
        XCTAssertEqual(IconUsagePolicy.suggestions(apps: apps, uses: uses, since: now - 3 * day, dismissed: [:], now: now), [],
                       "nothing before a week of use")
        let found = IconUsagePolicy.suggestions(apps: apps, uses: uses, since: now - 10 * day, dismissed: [:], now: now)
        XCTAssertEqual(found, [.show(bundle: "com.paste", uses: 6), .hide(bundle: "com.memory", days: 10)])
        XCTAssertEqual(IconUsagePolicy.suggestions(apps: apps, uses: uses, since: now - 10 * day,
                                                   dismissed: ["com.memory": now - day], now: now),
                       [.show(bundle: "com.paste", uses: 6)], "a dismissed suggestion waits")
        XCTAssertEqual(IconUsagePolicy.adding(5, to: Array(repeating: 1, count: IconUsagePolicy.keptUses)).count, IconUsagePolicy.keptUses)
    }
}
