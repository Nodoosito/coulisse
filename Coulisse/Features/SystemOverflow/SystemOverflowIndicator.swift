//
//  SystemOverflowIndicator.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

#if HIDDENBAR_NATIVE_VISIBILITY

import AppKit
import ApplicationServices

// macOS 27 draws its own « button in the menu bar when status items do not fit.
// MenuBarAgent owns it. Its Accessibility identifier is the only stable handle:
// the description is localized.
enum SystemOverflowState: Equatable {
    case absent
    case closed
    case open
}

/// One element of an Accessibility tree, reduced to what the search needs so the
/// matching can be unit tested with fakes.
protocol SystemOverflowNode {
    var identifier: String? { get }
    /// Accessibility frame: top-left origin, global.
    var frame: CGRect? { get }
    var children: [SystemOverflowNode] { get }
    /// Coulisse: the Accessibility role ("AXButton"), nil when unknown.
    var role: String? { get }
}

extension SystemOverflowNode {
    var role: String? { nil }
}

/// One « button, with its frame already in Cocoa (bottom-left origin) coordinates.
struct SystemOverflowButton: Equatable {
    let state: SystemOverflowState
    let frame: CGRect?
    /// Coulisse: the items macOS keeps in this «, as the button's own children
    /// report them (Cocoa frames). Empty when unknown.
    var itemFrames: [CGRect] = []
}

enum SystemOverflowMatcher {
    static let closedIdentifier = "menu-bar-overflow-indicator"
    static let openIdentifier = "menu-bar-overflow-indicator-expanded"
    // The button sits a few levels under the app's menu bar element.
    static let maxDepth = 5
    // Overflowed items sit on the button, not just near it; a few points absorb rounding.
    static let slack: CGFloat = 4

    static func state(forIdentifier identifier: String?) -> SystemOverflowState {
        switch identifier {
        case closedIdentifier: return .closed
        case openIdentifier: return .open
        default: return .absent
        }
    }

    /// Coulisse: macOS 27.0 has no identifier on «. It is then the narrow button
    /// as tall as the menu bar, a size no status item has (they are 24 pt tall).
    static func looksLikeOverflowButton(role: String?, frame: CGRect?) -> Bool {
        guard role == "AXButton", let frame else { return false }
        return frame.width <= 26 && frame.height >= 26 && frame.minY <= 6
    }

    static func state(of node: SystemOverflowNode) -> SystemOverflowState {
        let named = state(forIdentifier: node.identifier)
        if named != .absent { return named }
        return node.identifier?.isEmpty == false ? .absent
            : (looksLikeOverflowButton(role: node.role, frame: node.frame) ? .closed : .absent)
    }

    /// Two frames of the same item: same width, nearly the same place.
    static func sameItem(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.width - b.width) <= 2 && abs(a.minX - b.minX) <= 3 && abs(a.midY - b.midY) <= 6
    }

    // MenuBarAgent draws one « per display, and a narrow display overflows while
    // the main bar fits, so the first match is not necessarily the right one.
    static func findAll(in root: SystemOverflowNode, depth: Int = 0) -> [(node: SystemOverflowNode, state: SystemOverflowState)] {
        let state = state(of: root)
        if state != .absent { return [(root, state)] }
        guard depth < maxDepth, !skipsSubtree(role: root.role, frame: root.frame, depth: depth) else { return [] }
        return root.children.flatMap { findAll(in: $0, depth: depth + 1) }
    }

    /// Coulisse: MenuBarAgent also hosts every app's menus and some full windows
    /// (more than a thousand elements); « is never inside them. Skipping them
    /// keeps a read to a few milliseconds.
    /// The root (MenuBarAgent itself) and its own menu bars (depth 1, where later
    /// macOS 27 versions keep «) are always searched; deeper, an app or a menu is
    /// another app's, hosted for the menu bar.
    static func skipsSubtree(role: String?, frame: CGRect?, depth: Int = 2) -> Bool {
        switch role {
        case "AXWindow":
            return (frame?.height ?? 0) > 60
        case "AXApplication", "AXMenuBar":
            return depth >= 2
        case "AXMenu", "AXMenuBarItem", "AXMenuItem":
            return depth >= 1
        default:
            return false
        }
    }

    // The live tree reaches the same « through two parents. One « per identifier
    // and frame; a button with no readable frame cannot be compared, so it stays.
    static func findUnique(in root: SystemOverflowNode) -> [(node: SystemOverflowNode, state: SystemOverflowState)] {
        var seen: [(identifier: String?, frame: CGRect)] = []
        return findAll(in: root).filter { found in
            guard let frame = found.node.frame else { return true }
            if seen.contains(where: { $0.identifier == found.node.identifier && $0.frame == frame }) { return false }
            seen.append((found.node.identifier, frame))
            return true
        }
    }

    // Accessibility frames are top-left based and global; AppKit's are bottom-left,
    // flipped about the top edge of the screen that holds the menu bar origin.
    static func cocoaFrame(fromAccessibilityFrame frame: CGRect, primaryScreenMaxY: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryScreenMaxY - frame.minY - frame.height,
               width: frame.width, height: frame.height)
    }

    // An item macOS moved into « is either parked off screen at (0, -30) with no
    // screen, or stacked under a « with its window not visible. Occlusion alone is
    // not enough (an auto-hidden bar also clears it, and an arrow next to « would
    // intersect it), so a « must exist and the item's centre must sit under one.
    // Frames are all Cocoa.
    static func isItemInSystemOverflow(windowFrame: CGRect,
                                       hasScreen: Bool,
                                       occlusionVisible: Bool,
                                       indicators: [SystemOverflowButton]) -> Bool {
        guard !indicators.isEmpty else { return false }
        if !hasScreen && abs(windowFrame.minX) < 1 && abs(windowFrame.minY + 30) < 1 { return true }
        // Coulisse: an item the « lists among its children is in it, whatever the occlusion says.
        if indicators.contains(where: { $0.itemFrames.contains { sameItem($0, windowFrame) } }) { return true }
        guard !occlusionVisible else { return false }
        return indicators.contains { button in
            guard let frame = button.frame else { return false }
            return frame.insetBy(dx: -slack, dy: -slack).contains(CGPoint(x: windowFrame.midX, y: windowFrame.midY))
        }
    }
}

final class SystemOverflowIndicator {
    static let agentBundleIdentifier = "com.apple.MenuBarAgent"
    // MenuBarAgent can stall while it relays out; every element, not just the
    // app's, gets this short timeout instead of the multi-second default.
    static let messagingTimeout: Float = 0.5

    private let root: () -> SystemOverflowNode?
    private let primaryScreenMaxY: () -> CGFloat?
    private let queue = DispatchQueue(label: "SystemOverflowIndicator")

    init(root: @escaping () -> SystemOverflowNode? = SystemOverflowIndicator.menuBarAgentRoot,
         primaryScreenMaxY: @escaping () -> CGFloat? = { NSScreen.screens.first?.frame.maxY }) {
        self.root = root
        self.primaryScreenMaxY = primaryScreenMaxY
    }

    private func read(primaryScreenMaxY maxY: CGFloat?) -> [SystemOverflowButton] {
        guard let root = root() else { return [] }
        return SystemOverflowMatcher.findUnique(in: root).map { found in
            let frame = found.node.frame.flatMap { axFrame in
                maxY.map { SystemOverflowMatcher.cocoaFrame(fromAccessibilityFrame: axFrame, primaryScreenMaxY: $0) }
            }
            let items: [CGRect] = maxY.map { top in
                found.node.children.compactMap { child in
                    child.frame.map { SystemOverflowMatcher.cocoaFrame(fromAccessibilityFrame: $0, primaryScreenMaxY: top) }
                }
            } ?? []
            return SystemOverflowButton(state: found.state, frame: frame, itemFrames: items)
        }
    }

    /// Every « on the bar, one per display that overflows. Empty when none.
    /// Walks Accessibility synchronously; the app reads through `readButtons`.
    var buttons: [SystemOverflowButton] { read(primaryScreenMaxY: primaryScreenMaxY()) }

    var state: SystemOverflowState {
        let states = buttons.map { $0.state }
        if states.contains(.open) { return .open }
        return states.isEmpty ? .absent : .closed
    }

    /// The same read on a background queue, delivered on the main queue, so a busy
    /// MenuBarAgent cannot stall the main thread.
    func readButtons(completion: @escaping ([SystemOverflowButton]) -> Void) {
        let maxY = primaryScreenMaxY()
        queue.async {
            let buttons = self.read(primaryScreenMaxY: maxY)
            DispatchQueue.main.async {
                Self.remember(buttons)
                completion(buttons)
            }
        }
    }

    // MARK: Coulisse: the last read, for decisions that cannot wait

    /// The « buttons the last read found (main thread), and when.
    private(set) static var lastButtons: [SystemOverflowButton]?
    private(set) static var lastReadAt: Date?
    static let cacheLifetime: TimeInterval = 20

    static func remember(_ buttons: [SystemOverflowButton], at date: Date = Date()) {
        lastButtons = buttons
        lastReadAt = date
    }

    /// The last read while it is recent, nil when there is none or it is too old.
    static func cachedButtons(now: Date = Date()) -> [SystemOverflowButton]? {
        guard let lastButtons, let lastReadAt, now.timeIntervalSince(lastReadAt) < cacheLifetime else { return nil }
        return lastButtons
    }

    /// Reads again in the background; the result lands in the cache.
    static func refreshCache() {
        SystemOverflowIndicator().readButtons { _ in }
    }

    static func menuBarAgentRoot() -> SystemOverflowNode? {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: agentBundleIdentifier).first else { return nil }
        let element = AXUIElementCreateApplication(agent.processIdentifier)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        return AccessibilityNode(element: element)
    }
}

// A class with read-once values: the search asks a node for its role, frame and
// identifier more than once, and each ask is a message to MenuBarAgent.
private final class AccessibilityNode: SystemOverflowNode {
    let element: AXUIElement

    init(element: AXUIElement) {
        self.element = element
    }

    lazy var identifier: String? = {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, "AXIdentifier" as CFString, &value) == .success else { return nil }
        return value as? String
    }()

    lazy var frame: CGRect? = AccessibilityMenuBarInventory.frame(of: element)

    lazy var role: String? = {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success else { return nil }
        return value as? String
    }()

    var children: [SystemOverflowNode] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else { return [] }
        return children.map { child in
            AXUIElementSetMessagingTimeout(child, SystemOverflowIndicator.messagingTimeout)
            return AccessibilityNode(element: child)
        }
    }
}

#endif
