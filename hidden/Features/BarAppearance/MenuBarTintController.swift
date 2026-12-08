//
//  MenuBarTintController.swift
//  Coulisse
//
//  Copyright © 2026 Lucas Minelli. MIT license.
//

import AppKit

/// One borderless window per display that never takes a click. Where the menu
/// bar is see-through, it sits just below the bar. Where an app reaches under the
/// bar (full screen), macOS draws the bar opaque black and slides it in only when
/// the pointer reaches the top: there the tint follows the bar's own frame while
/// it is on screen, in front of its background.
final class MenuBarTintController {
    static let shared = MenuBarTintController()
    /// Nothing is in full screen: changes come with notifications; a slow look
    /// catches an app that starts filling the display.
    static let idleInterval: TimeInterval = 0.5
    /// An app fills a display: the bar may slide in at any moment.
    static let watchInterval: TimeInterval = 0.12
    /// The pointer is near the top of such a display, or its bar is on screen:
    /// follow the slide frame by frame.
    static let followInterval: TimeInterval = 1.0 / 60
    /// How close to the top the pointer must be to follow at full speed.
    static let pointerZone: CGFloat = 80

    private var windows: [Int: NSWindow] = [:]
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var timerInterval: TimeInterval = 0
    private var lastShape: [MenuBarTintShape] = []

    func start() {
        guard observers.isEmpty else { return }
        for name in [NSApplication.didChangeScreenParametersNotification, .prefsChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.sync(force: true)
            })
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.sync(force: false)
                // The new windows are listed a moment after the switch.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.sync(force: false) }
            })
        }
        sync(force: true)
    }

    /// What each display needs now, read from the window list: bounds and levels
    /// need no Screen Recording permission. Frames in window-list coordinates.
    static func liveState(_ screens: [NSScreen]) -> [MenuBarTintState] {
        guard let primaryTop = NSScreen.screens.first?.frame.maxY,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return screens.map { _ in MenuBarTintState(covered: false, barFrame: nil) } }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        func frame(_ window: [String: Any]) -> CGRect? {
            guard let bounds = window[kCGWindowBounds as String] as? [String: CGFloat] else { return nil }
            return CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
        }
        var appWindows: [CGRect] = []
        var barWindows: [CGRect] = []
        for window in windows {
            let layer = window[kCGWindowLayer as String] as? Int
            if layer == 0, let found = frame(window) { appWindows.append(found) }
            if layer == menuLevel, (window[kCGWindowOwnerPID as String] as? pid_t) != ownPID, let found = frame(window) {
                barWindows.append(found)
            }
        }
        return screens.map { screen in
            let display = CGRect(x: screen.frame.minX, y: primaryTop - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
            return MenuBarTintState(covered: MenuBarTintColor.coversDisplay(appWindows, display: display),
                                    barFrame: MenuBarTintColor.barFrame(barWindows, display: display))
        }
    }

    /// Rebuilds the windows when a display's shape of tint changed (or when
    /// forced), and moves an opaque bar's tint along with the bar in between.
    func sync(force: Bool) {
        guard Preferences.menuBarTintEnabled else {
            schedule(nil)
            clear()
            lastShape = []
            return
        }
        let screens = NSScreen.screens
        let state = Self.liveState(screens)
        let shape = state.map(\.shape)
        if force || shape != lastShape {
            lastShape = shape
            rebuild(screens: screens, state: state)
        } else {
            follow(screens: screens, state: state)
        }
        schedule(MenuBarTintColor.pollInterval(state: state, pointerNearTopOfCovered: pointerNearTopOfCovered(screens: screens, state: state),
                                               idle: Self.idleInterval, watch: Self.watchInterval, follow: Self.followInterval))
    }

    func sync() { sync(force: true) }

    private func pointerNearTopOfCovered(screens: [NSScreen], state: [MenuBarTintState]) -> Bool {
        let pointer = NSEvent.mouseLocation
        return zip(screens, state).contains { screen, display in
            display.covered && screen.frame.contains(pointer) && screen.frame.maxY - pointer.y <= Self.pointerZone
        }
    }

    private func schedule(_ interval: TimeInterval?) {
        guard interval != timerInterval || (interval != nil && timer == nil) else { return }
        timer?.invalidate()
        timer = nil
        timerInterval = interval ?? 0
        guard let interval else { return }
        let next = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.sync(force: false) }
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private func rebuild(screens: [NSScreen], state: [MenuBarTintState]) {
        clear()
        let color = MenuBarTintColor.color(hex: Preferences.menuBarTintColor)
            .withAlphaComponent(CGFloat(Preferences.menuBarTintOpacity))
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        for (index, (screen, display)) in zip(screens, state).enumerated() where display.showsTint {
            guard let frame = tintFrame(screen: screen, display: display) else { continue }
            let window = MenuBarTintWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.hasShadow = false
            window.animationBehavior = .none
            // Over an opaque bar the tint also lies on the app's menu titles: kept light enough to read them.
            window.backgroundColor = display.covered ? color.withAlphaComponent(min(color.alphaComponent, 0.45)) : color
            window.ignoresMouseEvents = true
            window.level = NSWindow.Level(rawValue: MenuBarTintColor.level(menuBarLevel: menuLevel, barIsOpaque: display.covered))
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.setFrame(frame, display: false)
            window.orderFrontRegardless()
            windows[index] = window
        }
    }

    // The bar slides: the tint moves with it, frame by frame.
    private func follow(screens: [NSScreen], state: [MenuBarTintState]) {
        for (index, (screen, display)) in zip(screens, state).enumerated() where display.covered {
            guard let window = windows[index], let frame = tintFrame(screen: screen, display: display),
                  window.frame != frame else { continue }
            window.setFrame(frame, display: true)
            window.orderFrontRegardless()
        }
    }

    /// Where the tint goes on a display, in AppKit coordinates.
    private func tintFrame(screen: NSScreen, display: MenuBarTintState) -> CGRect? {
        if display.covered, let bar = display.barFrame, let top = NSScreen.screens.first?.frame.maxY {
            return CGRect(x: bar.minX, y: top - bar.maxY, width: bar.width, height: bar.height)
        }
        return MenuBarTintColor.band(frame: screen.frame, visibleFrame: screen.visibleFrame)
    }

    private func clear() {
        windows.values.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }
}

/// AppKit moves a window out from under the menu bar; this one belongs there.
private final class MenuBarTintWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
