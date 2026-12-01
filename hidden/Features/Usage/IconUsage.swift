//
//  IconUsage.swift
//  Coulisse
//
//  Copyright © 2026 Lucas Minelli. MIT license.
//

import AppKit

/// A section change Coulisse proposes from how the icons are used.
enum IconSuggestion: Equatable {
    /// A shown icon not opened for `days` days.
    case hide(bundle: String, days: Int)
    /// A hidden icon opened `uses` times in the last week.
    case show(bundle: String, uses: Int)

    var bundle: String {
        switch self {
        case .hide(let bundle, _), .show(let bundle, _): return bundle
        }
    }
}

/// The rules, free of AppKit and of time, so they are tested with plain numbers.
enum IconUsagePolicy {
    static let day: TimeInterval = 86_400
    /// How long uses are counted before anything is proposed, and the span a
    /// "not opened" or "opened often" is measured over.
    static let window: TimeInterval = 7 * day
    static let usesToShow = 5
    /// A dismissed suggestion comes back after this.
    static let dismissFor: TimeInterval = 30 * day
    static let maxEach = 5
    static let keptUses = 30

    struct App: Equatable {
        let bundle: String
        let section: MenuBarSection
        let isRunning: Bool
    }

    static func suggestions(apps: [App], uses: [String: [TimeInterval]], since: TimeInterval?,
                            dismissed: [String: TimeInterval], now: TimeInterval) -> [IconSuggestion] {
        guard let since, now - since >= window else { return [] }
        let candidates = apps.filter { app in
            app.isRunning && !app.bundle.hasPrefix("com.apple.")
                && (dismissed[app.bundle].map { now - $0 >= dismissFor } ?? true)
        }
        let hide = candidates.filter { $0.section == .visible }.compactMap { app -> (String, Int)? in
            let last = uses[app.bundle]?.max() ?? since
            guard now - last >= window else { return nil }
            return (app.bundle, Int((now - last) / day))
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        .prefix(maxEach)
        .map { IconSuggestion.hide(bundle: $0.0, days: $0.1) }
        let show = candidates.filter { $0.section != .visible }.compactMap { app -> (String, Int)? in
            let recent = (uses[app.bundle] ?? []).filter { now - $0 < window }.count
            return recent >= usesToShow ? (app.bundle, recent) : nil
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        .prefix(maxEach)
        .map { IconSuggestion.show(bundle: $0.0, uses: $0.1) }
        return show + hide
    }

    /// Adds one use, keeping the most recent ones only.
    static func adding(_ time: TimeInterval, to uses: [TimeInterval]) -> [TimeInterval] {
        Array((uses + [time]).suffix(keptUses))
    }
}

/// Where uses are kept: this Mac's Coulisse preferences, nothing else.
struct IconUsageStore {
    static let usesKey = "iconUsage"
    static let sinceKey = "iconUsageSince"
    static let dismissedKey = "iconSuggestionsDismissed"
    let defaults: UserDefaults

    var uses: [String: [TimeInterval]] {
        get { defaults.dictionary(forKey: Self.usesKey) as? [String: [TimeInterval]] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Self.usesKey) }
    }

    var since: TimeInterval? {
        get { defaults.object(forKey: Self.sinceKey) as? TimeInterval }
        nonmutating set { defaults.set(newValue, forKey: Self.sinceKey) }
    }

    var dismissed: [String: TimeInterval] {
        get { defaults.dictionary(forKey: Self.dismissedKey) as? [String: TimeInterval] ?? [:] }
        nonmutating set { defaults.set(newValue, forKey: Self.dismissedKey) }
    }

    func record(_ bundle: String, at time: TimeInterval) {
        if since == nil { since = time }
        var all = uses
        all[bundle] = IconUsagePolicy.adding(time, to: all[bundle] ?? [])
        uses = all
    }
}

extension Notification.Name {
    /// A use was recorded or a suggestion answered. Main thread.
    static let iconUsageChanged = Notification.Name("iconUsageChanged")
}

#if HIDDENBAR_NATIVE_VISIBILITY
/// Notes which menu bar icon is clicked: on a click in the menu bar, asks
/// Accessibility which app's status item is under the pointer. Records the app
/// and the time only; opens through the icon window and the palette count too.
final class IconUsageTracker {
    static let shared = IconUsageTracker()

    let store = IconUsageStore(defaults: AppDefaults.store)
    private var monitors: [Any] = []
    private let queue = DispatchQueue(label: "IconUsageTracker")

    func start() {
        guard monitors.isEmpty else { return }
        if store.since == nil { store.since = Date().timeIntervalSince1970 }
        let handler: (NSEvent) -> Void = { [weak self] _ in self?.clicked(at: NSEvent.mouseLocation) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: handler) {
            monitors.append(global)
        }
    }

    func record(_ bundle: String) {
        guard bundle != Bundle.main.bundleIdentifier else { return }
        store.record(bundle, at: Date().timeIntervalSince1970)
        NotificationCenter.default.post(name: .iconUsageChanged, object: nil)
    }

    func dismiss(_ bundle: String) {
        var all = store.dismissed
        all[bundle] = Date().timeIntervalSince1970
        store.dismissed = all
        NotificationCenter.default.post(name: .iconUsageChanged, object: nil)
    }

    func suggestions(catalog: MenuBarItemCatalog = .shared) -> [IconSuggestion] {
        IconUsagePolicy.suggestions(apps: catalog.entries.map { .init(bundle: $0.bundleIdentifier, section: $0.section, isRunning: $0.isRunning) },
                                    uses: store.uses, since: store.since, dismissed: store.dismissed,
                                    now: Date().timeIntervalSince1970)
    }

    // Only a click in a menu bar strip is looked at; the app under it is read
    // off the main thread.
    private func clicked(at point: CGPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
              point.y >= screen.visibleFrame.maxY, let primaryTop = NSScreen.screens.first?.frame.maxY else { return }
        let axPoint = CGPoint(x: point.x, y: primaryTop - point.y)
        queue.async { [weak self] in
            guard let bundle = Self.statusItemOwner(at: axPoint) else { return }
            DispatchQueue.main.async { self?.record(bundle) }
        }
    }

    /// The app whose status item is at `point` (Accessibility coordinates), nil for
    /// an app menu, the clock area or empty space.
    private static func statusItemOwner(at point: CGPoint) -> String? {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.3)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success, let hit else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success,
              let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
              !MenuBarLayoutResolver.systemItemOwners.contains(bundle) else { return nil }
        // An app's own menus (File, Edit) are menu bar items too: only the items of
        // its extras menu bar are icons.
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &bar) == .success, let bar,
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        var children: CFTypeRef?
        AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &children)
        let items = children as? [AXUIElement] ?? []
        var element: AXUIElement? = hit
        for _ in 0..<4 {
            guard let current = element else { break }
            if items.contains(where: { CFEqual($0, current) }) { return bundle }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &parent) == .success, let parent,
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            element = (parent as! AXUIElement)
        }
        return nil
    }
}
#endif
