//
//  MenuBarTintController.swift
//  Coulisse
//
//  Copyright © 2026 Lucas Minelli. MIT license.
//

import AppKit

/// One borderless window per display that never takes a click. Where the menu
/// bar is see-through, it sits just below the bar. Where an app reaches under the
/// bar (full screen), macOS draws the bar opaque black and, by default, slides it
/// in only when the pointer reaches the top: there the tint shows only while the
/// bar is really on screen, in front of its background.
final class MenuBarTintController {
    static let shared = MenuBarTintController()
    /// How often the full-screen bar is looked for while the tint is on.
    static let pollInterval: TimeInterval = 0.3

    private var windows: [NSWindow] = []
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var lastState: [MenuBarTintState] = []

    func start() {
        guard observers.isEmpty else { return }
        for name in [NSApplication.didChangeScreenParametersNotification, .prefsChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.sync(force: true)
            })
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // The new windows are listed a moment after the switch.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.sync(force: false) }
            })
        }
        sync(force: true)
    }

    /// What each display needs now, read from the window list: bounds and levels
    /// need no Screen Recording permission.
    static func liveState(_ screens: [NSScreen]) -> [MenuBarTintState] {
        guard let primaryTop = NSScreen.screens.first?.frame.maxY,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return screens.map { _ in MenuBarTintState(covered: false, barShown: true) } }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        func frame(_ window: [String: Any]) -> CGRect? {
            guard let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else { return nil }
            return CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
        }
        let appWindows = windows.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }.compactMap(frame)
        let barWindows = windows.filter {
            ($0[kCGWindowLayer as String] as? Int) == menuLevel && ($0[kCGWindowOwnerPID as String] as? pid_t) != ownPID
        }.compactMap(frame)
        return screens.map { screen in
            let display = CGRect(x: screen.frame.minX, y: primaryTop - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
            return MenuBarTintState(covered: MenuBarTintColor.coversDisplay(appWindows, display: display),
                                    barShown: MenuBarTintColor.barDrawn(barWindows, display: display))
        }
    }

    /// Rebuilds the windows when the displays' state changed, or always when forced.
    func sync(force: Bool) {
        guard Preferences.menuBarTintEnabled else {
            timer?.invalidate()
            timer = nil
            clear()
            lastState = []
            return
        }
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in self?.sync(force: false) }
        }
        let screens = NSScreen.screens
        let state = Self.liveState(screens)
        guard force || state != lastState else { return }
        lastState = state
        clear()
        let color = MenuBarTintColor.color(hex: Preferences.menuBarTintColor)
            .withAlphaComponent(CGFloat(Preferences.menuBarTintOpacity))
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        for (screen, display) in zip(screens, state) where display.showsTint {
            guard let band = MenuBarTintColor.band(frame: screen.frame, visibleFrame: screen.visibleFrame) else { continue }
            let window = MenuBarTintWindow(contentRect: band, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.hasShadow = false
            // Over an opaque bar the tint also lies on the app's menu titles: kept light enough to read them.
            window.backgroundColor = display.covered ? color.withAlphaComponent(min(color.alphaComponent, 0.45)) : color
            window.ignoresMouseEvents = true
            window.level = NSWindow.Level(rawValue: MenuBarTintColor.level(menuBarLevel: menuLevel, barIsOpaque: display.covered))
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.setFrame(band, display: false)
            window.orderFrontRegardless()
            windows.append(window)
        }
    }

    func sync() { sync(force: true) }

    private func clear() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }
}

/// AppKit moves a window out from under the menu bar; this one belongs there.
private final class MenuBarTintWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
