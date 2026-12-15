//
//  KeepArrowVisible.swift
//  Coulisse
//
//  Copyright © 2026 Lucas Minelli. MIT license.
//

import AppKit

/// Which shown app to hide so the arrow comes back out of macOS's «. Pure, so it
/// is tested with plain frames.
enum KeepArrowVisiblePolicy {
    /// The shown app next to the arrow: the leftmost one on a left-to-right bar
    /// (macOS overflows from that side), the rightmost one otherwise. Only apps
    /// on a display, shown, not macOS's own, and not `excluded` (moved already).
    static func appToHide(items: [MenuBarInventoryItem], shown: Set<String>, excluded: Set<String>,
                          isOnDisplay: (CGRect) -> Bool, isLTR: Bool) -> String? {
        let candidates = items.filter { item in
            guard let bundle = item.bundleIdentifier, !item.isUnreadable, item.systemIdentifier == nil,
                  shown.contains(bundle), !excluded.contains(bundle),
                  !MenuBarLayoutResolver.systemItemOwners.contains(bundle) else { return false }
            return isOnDisplay(item.frame)
        }
        let edge = isLTR ? candidates.min { $0.frame.minX < $1.frame.minX } : candidates.max { $0.frame.maxX < $1.frame.maxX }
        return edge?.bundleIdentifier
    }
}

#if HIDDENBAR_NATIVE_VISIBILITY
/// After a collapse, when macOS has put the Coulisse arrow into its « button (the
/// bar is too full), hides the shown app next to the arrow, one at a time, until
/// the arrow is back; then says which apps it hid. They stay reachable from the
/// icon window and Settings › Icons.
final class KeepArrowVisible {
    static let shared = KeepArrowVisible()
    static let settleDelay: TimeInterval = 1.5
    static let maxApps = 6

    private var running = false

    func checkAfterCollapse(arrow: NSStatusItem, isCollapsed: @escaping () -> Bool) {
        guard Preferences.keepArrowVisible, Preferences.pinnedSectionsEnabled, !running else { return }
        running = true
        step(arrow: arrow, isCollapsed: isCollapsed, moved: [])
    }

    private func step(arrow: NSStatusItem, isCollapsed: @escaping () -> Bool, moved: [String]) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self, weak arrow] in
            guard let self, let arrow else { return }
            guard isCollapsed() else { return self.finish(moved) }
            SystemOverflowNotice.shared.isArrowInOverflow(arrow: arrow, isCollapsed: isCollapsed) { [weak self] inOverflow in
                guard let self else { return }
                guard inOverflow == true, moved.count < Self.maxApps else { return self.finish(moved) }
                AccessibilityMenuBarInventory().snapshot { [weak self] items in
                    guard let self else { return }
                    let shown = Set(MenuBarItemCatalog.shared.entries.filter { $0.section == .visible }.map(\.bundleIdentifier))
                    let displays = MenuBarDisplay.current()
                    guard let bundle = KeepArrowVisiblePolicy.appToHide(
                        items: items, shown: shown, excluded: Set(moved).union([Bundle.main.bundleIdentifier ?? ""]),
                        isOnDisplay: { MenuBarDisplay.containing(accessibilityFrame: $0, in: displays) != nil },
                        isLTR: Constant.isUsingLTRLanguage) else { return self.finish(moved) }
                    NSLog("KeepArrowVisible: the arrow is in «; hiding \(bundle) to make room")
                    PinnedSectionEdits.set(.hidden, for: bundle, in: UserDefaultsPinnedSections())
                    self.step(arrow: arrow, isCollapsed: isCollapsed, moved: moved + [bundle])
                }
            }
        }
    }

    private func finish(_ moved: [String]) {
        running = false
        guard !moved.isEmpty else { return }
        let names = moved.map { MenuBarItemCatalog.shared.entry(for: $0)?.name ?? $0 }
        RunLoop.main.perform(inModes: [.default]) {
            let alert = NSAlert()
            alert.alertStyle = .informational
            alert.messageText = "Coulisse made room for its arrow".localized
            alert.informativeText = String(format: "Your menu bar was full, so macOS had put the Coulisse arrow in its « button. These icons are hidden now: %@. Click the arrow to reach them.".localized,
                                           ListFormatter.localizedString(byJoining: names))
            alert.addButton(withTitle: "OK".localized)
            alert.addButton(withTitle: "Open Settings…".localized)
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertSecondButtonReturn {
                Util.showPrefWindow()
                PreferencesWindowController.shared.select(.menuBarApps)
            }
        }
    }
}
#endif
