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

    private var workspaceObservers: [NSObjectProtocol] = []

    func start() {
        guard observers.isEmpty else { return }
        for name in [NSApplication.didChangeScreenParametersNotification, .prefsChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.sync()
            })
        }
        // A space switch can hide the menu bar or make it opaque, and so can the
        // app in front (one that fills the display): sync after either.
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // The new windows are listed a moment after the switch.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.sync() }
            })
        }
        sync()
    }

    /// The displays a full-screen window fills now: an app window (layer 0) as
    /// large as the whole display, menu bar strip included. Bounds and layers
    /// need no Screen Recording permission.
    static func coveredDisplays(_ screens: [NSScreen]) -> Set<Int> {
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
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        let screens = NSScreen.screens
        // A window that reaches under the menu bar (full screen, or an app that
        // fills the whole display) makes macOS draw the bar opaque black: a tint
        // behind it would not show. There the tint goes over the bar's background,
        // at its level, still under the icons (a level above) and the menus.
        let covered = Self.coveredDisplays(screens)
        for (index, screen) in screens.enumerated() {
            // No strip: the menu bar is hidden there (a full-screen space that hides it).
            guard let band = MenuBarTintColor.band(frame: screen.frame, visibleFrame: screen.visibleFrame) else { continue }
            let level = NSWindow.Level(rawValue: MenuBarTintColor.level(menuBarLevel: menuLevel, barIsOpaque: covered.contains(index)))
            let window = MenuBarTintWindow(contentRect: band, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.hasShadow = false
            // Over an opaque bar the tint also lies on the app's menu titles: kept light enough to read them.
            window.backgroundColor = covered.contains(index) ? color.withAlphaComponent(min(color.alphaComponent, 0.45)) : color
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
