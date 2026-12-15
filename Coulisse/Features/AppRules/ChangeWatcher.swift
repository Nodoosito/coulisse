//
//  ChangeWatcher.swift
//  Coulisse
//
//  Copyright © 2026 Lucas Minelli. MIT license.
//

import AppKit

/// What can be read of an app's menu bar icons while they are hidden: macOS
/// keeps listing them in Accessibility, with their text (for apps that draw
/// text, such as a timer or a counter) and their width. A drawn badge changes
/// neither, so it cannot be seen.
struct IconSignature: Equatable {
    var titles: [String]
    var widths: [Int]
}

enum ChangeWatchPolicy {
    /// A change worth showing: some text or a width differs. A first reading, or
    /// an app whose icons came or went, sets a new baseline instead.
    static func changed(from old: IconSignature?, to new: IconSignature) -> Bool {
        guard let old, old.titles.count == new.titles.count else { return false }
        return old != new
    }
}

extension AppRule {
    /// The front-app value of a rule that shows its icon when the icon changes.
    static let whenItChanges = "@changes"
}

#if HIDDENBAR_NATIVE_VISIBILITY
/// Shows a hidden icon for a few seconds when its text or width changes, for the
/// apps whose rule says "when its icon changes". Reads Accessibility every two
/// seconds, off the main thread; reads nothing of the screen.
final class ChangeWatcher {
    static let shared = ChangeWatcher()
    static let interval: TimeInterval = 2
    static let showFor: TimeInterval = 12
    /// After an icon showed, its changes are ignored this long, so a ticking
    /// counter does not keep it on screen.
    static let quietFor: TimeInterval = 30

    var onChange: (() -> Void)?
    private(set) var shownNow: Set<String> = []

    private var timer: Timer?
    private var baselines: [String: IconSignature] = [:]
    private var quietUntil: [String: Date] = [:]
    private let queue = DispatchQueue(label: "ChangeWatcher")
    private var observer: NSObjectProtocol?

    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: .appRulesChanged, object: nil, queue: .main) { [weak self] _ in
            self?.syncTimer()
        }
        syncTimer()
    }

    private var watched: [String] {
        AppRuleManager.shared.rules.filter { $0.frontApp == AppRule.whenItChanges }.map(\.bundle)
    }

    private func syncTimer() {
        let bundles = watched
        baselines = baselines.filter { bundles.contains($0.key) }
        if bundles.isEmpty {
            timer?.invalidate()
            timer = nil
            if !shownNow.isEmpty { shownNow = []; onChange?() }
        } else if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in self?.tick() }
        }
    }

    private func tick() {
        let bundles = watched
        let pids = Dictionary(grouping: NSWorkspace.shared.runningApplications.filter { !$0.isTerminated },
                              by: { $0.bundleIdentifier ?? "" }).mapValues { $0.map(\.processIdentifier) }
        queue.async { [weak self] in
            var readings: [String: IconSignature] = [:]
            for bundle in bundles {
                guard let pids = pids[bundle] else { continue }
                readings[bundle] = Self.signature(of: pids)
            }
            DispatchQueue.main.async { self?.compare(readings) }
        }
    }

    private func compare(_ readings: [String: IconSignature]) {
        let now = Date()
        for (bundle, signature) in readings {
            defer { baselines[bundle] = signature }
            guard ChangeWatchPolicy.changed(from: baselines[bundle], to: signature),
                  (quietUntil[bundle] ?? .distantPast) < now, !shownNow.contains(bundle) else { continue }
            NSLog("ChangeWatcher: \(bundle) changed its icon; showing it for \(Int(Self.showFor)) s")
            shownNow.insert(bundle)
            quietUntil[bundle] = now.addingTimeInterval(Self.quietFor)
            onChange?()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.showFor) { [weak self] in
                guard let self, self.shownNow.remove(bundle) != nil else { return }
                self.onChange?()
            }
        }
    }

    private static func signature(of pids: [pid_t]) -> IconSignature {
        var titles: [String] = []
        var widths: [Int] = []
        for pid in pids {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.3)
            var bar: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &bar) == .success, let bar,
                  CFGetTypeID(bar) == AXUIElementGetTypeID() else { continue }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &children)
            for item in children as? [AXUIElement] ?? [] {
                var title: CFTypeRef?
                AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &title)
                titles.append(title as? String ?? "")
                widths.append(Int((AccessibilityMenuBarInventory.frame(of: item)?.width ?? 0).rounded()))
            }
        }
        return IconSignature(titles: titles, widths: widths)
    }
}
#endif
