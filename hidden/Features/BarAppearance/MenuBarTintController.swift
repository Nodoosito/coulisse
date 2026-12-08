//
//  MenuBarTintController.swift
//  Coulisse
//
//  Copyright © 2026 Lucas Minelli. MIT license.
//

import AppKit

/// One borderless window per display, just below the menu bar's own level: the
/// menu bar draws over it, app windows stay under it, and it never takes a click.
/// Full-screen spaces, where the menu bar hides, do not show it.
final class MenuBarTintController {
    static let shared = MenuBarTintController()

    private var windows: [NSWindow] = []
    private var observers: [NSObjectProtocol] = []

    private var spaceObserver: NSObjectProtocol?

    func start() {
        guard observers.isEmpty else { return }
        for name in [NSApplication.didChangeScreenParametersNotification, .prefsChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.sync()
            })
        }
        // A full-screen space hides the menu bar: the tint goes with it.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                // The space's windows are listed a moment after the switch.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.sync() }
            }
        sync()
    }

    /// The displays a full-screen window fills now: an app window (layer 0) as
    /// large as the whole display, menu bar strip included. Bounds and layers
    /// need no Screen Recording permission.
    static func fullScreenDisplays(_ screens: [NSScreen]) -> Set<Int> {
        guard let primaryTop = NSScreen.screens.first?.frame.maxY,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        let frames = windows.compactMap { window -> CGRect? in
            guard (window[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else { return nil }
            return CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
        }
        var full: Set<Int> = []
        for (index, screen) in screens.enumerated() {
            let display = CGRect(x: screen.frame.minX, y: primaryTop - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
            if MenuBarTintColor.coversDisplay(frames, display: display) { full.insert(index) }
        }
        return full
    }

    func sync() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        guard Preferences.menuBarTintEnabled else { return }
        let color = MenuBarTintColor.color(hex: Preferences.menuBarTintColor)
            .withAlphaComponent(CGFloat(Preferences.menuBarTintOpacity))
        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) - 1)
        let screens = NSScreen.screens
        let fullScreen = Self.fullScreenDisplays(screens)
        for (index, screen) in screens.enumerated() where !fullScreen.contains(index) {
            guard let band = MenuBarTintColor.band(frame: screen.frame, visibleFrame: screen.visibleFrame) else { continue }
            let window = MenuBarTintWindow(contentRect: band, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.hasShadow = false
            window.backgroundColor = color
            window.ignoresMouseEvents = true
            window.level = level
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            window.setFrame(band, display: false)
            window.orderFrontRegardless()
            windows.append(window)
        }
    }
}

/// AppKit moves a window out from under the menu bar; this one belongs there.
private final class MenuBarTintWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
