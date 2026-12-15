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

    private var windows: [MenuBarTintWindow] = []
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var timerInterval: TimeInterval = 0
    /// Right after a space switch the window list catches up within a few frames:
    /// look at full speed until then.
    private var burstUntil = Date.distantPast
    static let burstAfterSwitch: TimeInterval = 1

    func start() {
        guard observers.isEmpty else { return }
        for name in [NSApplication.didChangeScreenParametersNotification, .prefsChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.sync(force: true)
            })
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.burstUntil = Date().addingTimeInterval(Self.burstAfterSwitch)
                // Hidden now; shown again only once that space's bar is seen drawn.
                for window in self.windows where window.isOverlay { window.alphaValue = 0 }
                self.sync(force: false)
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

    /// Each space keeps its own tint window per display (made the first time the
    /// space is shown), so a space slides in with its tint already right, a desktop
    /// tinted and a full-screen app bare, before macOS says the space changed. On
    /// the active space, the window shows, hides (alpha) and moves with the bar.
    /// `force` (a setting or the displays changed) drops every window first.
    func sync(force: Bool) {
        guard Preferences.menuBarTintEnabled else {
            schedule(nil)
            clear()
            return
        }
        if force { clear() }
        let screens = NSScreen.screens
        let state = Self.liveState(screens)
        let color = MenuBarTintColor.color(hex: Preferences.menuBarTintColor)
            .withAlphaComponent(CGFloat(Preferences.menuBarTintOpacity))
        let menuLevel = Int(CGWindowLevelForKey(.mainMenuWindow))
        // A full-screen space's tint lies over a bar that macOS only draws on that
        // space while the pointer is at the top: once the space is not the active
        // one (also during the slide away), it must not show, nor when the space
        // comes back with its bar hidden.
        for window in windows where window.isOverlay && !window.isOnActiveSpace && window.alphaValue != 0 {
            window.alphaValue = 0
        }
        for (screen, display) in zip(screens, state) {
            let displayID = Self.displayID(of: screen)
            var here = windows.filter { $0.displayID == displayID && $0.isOnActiveSpace }
            // A space that went away hands its windows to another: keep one.
            while here.count > 1, let extra = here.popLast() {
                extra.orderOut(nil)
                windows.removeAll { $0 === extra }
            }
            guard display.showsTint, let frame = tintFrame(screen: screen, display: display) else {
                here.first?.alphaValue = 0
                continue
            }
            let window: MenuBarTintWindow
            var needsFront = false
            if let existing = here.first {
                window = existing
            } else {
                window = Self.makeWindow(frame: frame, displayID: displayID)
                windows.append(window)
                needsFront = true
            }
            // Over an opaque bar the tint also lies on the app's menu titles: kept light enough to read them.
            let fill = display.covered ? color.withAlphaComponent(min(color.alphaComponent, 0.45)) : color
            if window.backgroundColor != fill { window.backgroundColor = fill }
            window.isOverlay = display.covered
            let level = NSWindow.Level(rawValue: MenuBarTintColor.level(menuBarLevel: menuLevel, barIsOpaque: display.covered))
            if window.level != level { window.level = level; needsFront = true }
            if window.frame != frame { window.setFrame(frame, display: true) }
            if window.alphaValue != 1 { window.alphaValue = 1; needsFront = true }
            // At the bar's own level, the tint must stay in front of the bar's background.
            if needsFront || (display.covered && display.barShown) { window.orderFrontRegardless() }
        }
        let interval = MenuBarTintColor.pollInterval(state: state, pointerNearTopOfCovered: pointerNearTopOfCovered(screens: screens, state: state),
                                                     idle: Self.idleInterval, watch: Self.watchInterval, follow: Self.followInterval)
        schedule(Date() < burstUntil ? Self.followInterval : interval)
    }

    func sync() { sync(force: true) }

    private static func displayID(of screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    private static func makeWindow(frame: CGRect, displayID: UInt32) -> MenuBarTintWindow {
        let window = MenuBarTintWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.displayID = displayID
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.hasShadow = false
        window.animationBehavior = .none
        window.ignoresMouseEvents = true
        // Belongs to the space it is made on; transient, so Mission Control and
        // Exposé, where the menu bar is gone too, hide it.
        window.collectionBehavior = MenuBarTintColor.windowBehavior
        window.setFrame(frame, display: false)
        return window
    }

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

    /// Where the tint goes on a display, in AppKit coordinates.
    private func tintFrame(screen: NSScreen, display: MenuBarTintState) -> CGRect? {
        if display.covered, let bar = display.barFrame, let top = NSScreen.screens.first?.frame.maxY {
            return CGRect(x: bar.minX, y: top - bar.maxY, width: bar.width, height: bar.height)
        }
        return MenuBarTintColor.band(frame: screen.frame, visibleFrame: screen.visibleFrame)
    }

    private func clear() {
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }
}

/// AppKit moves a window out from under the menu bar; this one belongs there.
private final class MenuBarTintWindow: NSWindow {
    var displayID: UInt32 = 0
    /// Lies over a full-screen space's opaque bar (shown only while that bar is).
    var isOverlay = false
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
