//
//  IconWindowController.swift
//  Coulisse
//
//  Copyright © 2026 Lucas Minelli. MIT license.
//

#if HIDDENBAR_NATIVE_VISIBILITY
import AppKit

/// What the icon window asks of the rest of the app.
struct IconWindowHost {
    var environment: () -> PaletteEnvironment
    /// The arrow's window frame in screen coordinates, nil when it is not on screen.
    var arrowFrame: () -> CGRect?
    /// Allows the app, presses its icon and re-hides it when its menu closes.
    var open: (String, @escaping (PaletteOpenResult) -> Void) -> Void
    var move: (MenuBarSection, String) -> Void
    /// Expands the bar for real, as a click did before Coulisse.
    var expandBar: () -> Void
    var openAccessibilitySettings: () -> Void
    var openSettings: () -> Void
    /// Settings › Icons, where apps move to Always hidden to make room.
    var openMenuBarApps: () -> Void = {}
    /// Whether macOS shows its own « button now (the bar is full), and which of the
    /// given shown apps it keeps there. Main queue.
    var readSystemOverflow: (Set<String>, @escaping (Bool, Set<String>) -> Void) -> Void = { $1(false, []) }
}

/// The icon window: a small panel under the arrow that shows the hidden apps as
/// a grid, so a full menu bar (a notch, a narrow display) never pushes them into
/// macOS's « button. A click opens the app's own menu, as the palette does.
final class IconWindowController {
    /// A click on the arrow right after the window closed by losing focus is the
    /// same click that closed it: it must not open the window again.
    static let reopenGuard: TimeInterval = 0.35

    private let host: IconWindowHost
    private let catalog: MenuBarItemCatalog
    private let screens: () -> [PaletteScreen]
    private let pointer: () -> CGPoint
    private let now: () -> TimeInterval
    private let ordersPanelFront: Bool
    private let notifications: NotificationCenter

    private(set) var content: IconWindowContent = .nothingHidden
    private(set) var openingBundle: String?
    private(set) var failure: String?
    /// Letters typed into the search field to filter the tiles.
    private(set) var query = ""
    /// The tile Return opens, in drawing order; the arrow keys move it.
    private(set) var selectedIndex = 0
    /// macOS shows its « button: the window says what it is.
    private(set) var systemOverflowShown = false
    /// Shown apps macOS keeps in its «, drawn after the hidden ones.
    private(set) var overflowBundles: Set<String> = []
    private(set) var overflowTiles: [IconWindowTile] = []
    /// Every tile in drawing order: hidden, always hidden, then those in «.
    var allTiles: [IconWindowTile] { IconWindowModel.orderedTiles(content) + overflowTiles }
    private(set) var panel: PalettePanel?
    private(set) var contentView: IconWindowView?
    private var catalogObserver: NSObjectProtocol?
    private var closedAt: TimeInterval = -.infinity
    /// The grid's width when the window opened: typing never makes it jump.
    private var openingColumns = 1

    init(host: IconWindowHost,
         catalog: MenuBarItemCatalog = .shared,
         screens: @escaping () -> [PaletteScreen] = PaletteController.liveScreens,
         pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation },
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         notifications: NotificationCenter = .default,
         ordersPanelFront: Bool = true) {
        self.host = host
        self.catalog = catalog
        self.screens = screens
        self.pointer = pointer
        self.now = now
        self.notifications = notifications
        self.ordersPanelFront = ordersPanelFront
    }

    deinit {
        catalogObserver.map(notifications.removeObserver)
    }

    var isVisible: Bool { panel != nil }

    /// The window closed a moment ago, most likely from the click now arriving.
    var justClosed: Bool { now() - closedAt < Self.reopenGuard }

    // MARK: Showing

    func toggle() {
        if isVisible { close() } else if !justClosed { show() }
    }

    func show() {
        close()
        closedAt = -.infinity
        openingBundle = nil
        failure = nil
        query = ""
        selectedIndex = 0
        systemOverflowShown = false
        overflowBundles = []
        refreshContent()
        openingColumns = IconWindowModel.columns(for: content)
        let view = IconWindowView()
        view.onQueryChange = { [weak self] in self?.setQuery($0) }
        view.onTileClick = { [weak self] in self?.open($0) }
        view.onMove = { [weak self] section, bundle in self?.move(section, bundle) }
        view.onExpand = { [weak self] in
            self?.close()
            self?.host.expandBar()
        }
        view.onSettings = { [weak self] in
            self?.close()
            self?.host.openSettings()
        }
        view.onMakeRoom = { [weak self] in
            self?.close()
            self?.host.openMenuBarApps()
        }
        view.onAccessibility = { [weak self] in
            self?.close()
            self?.host.openAccessibilitySettings()
        }
        let panel = PalettePanel(content: view)
        panel.onKey = { [weak self] in self?.perform($0) }
        panel.onResignKey = { [weak self] in self?.close() }
        self.panel = panel
        contentView = view
        render()
        if ordersPanelFront {
            panel.alphaValue = 0
            panel.makeKeyAndOrderFront(nil)
            panel.makeFirstResponder(view.searchField)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = 1
            }
        }
        catalogObserver = notifications.addObserver(forName: .menuBarCatalogChanged, object: nil, queue: .main) { [weak self] _ in
            self?.refreshContent()
            self?.render()
        }
        let shownApps = Set(catalog.entries.filter { $0.section == .visible && $0.isRunning }.map(\.bundleIdentifier))
        host.readSystemOverflow(shownApps) { [weak self, weak panel] shown, bundles in
            guard let self, let panel, self.panel === panel else { return }
            self.systemOverflowShown = shown
            self.overflowBundles = bundles
            self.refreshContent()
            self.render()
        }
    }

    func close() {
        catalogObserver.map(notifications.removeObserver)
        catalogObserver = nil
        guard let closing = panel else { return }
        panel = nil
        contentView = nil
        openingBundle = nil
        closedAt = now()
        // Detach first: ordering out resigns key, which would call back in.
        closing.onResignKey = nil
        if ordersPanelFront { closing.orderOut(nil) }
    }

    // MARK: Actions

    /// Return opens the selected tile, the arrows move the selection, Command-1
    /// to 9 open the tile at that place, Escape clears the search, then closes.
    func perform(_ action: PaletteKeyAction) {
        let tiles = allTiles
        switch action {
        case .open:
            if tiles.indices.contains(selectedIndex) { open(tiles[selectedIndex].bundleIdentifier) }
        case .openRow(let index):
            if tiles.indices.contains(index) { open(tiles[index].bundleIdentifier) }
        case .moveUp, .moveDown:
            guard !tiles.isEmpty else { return }
            selectedIndex = IconWindowModel.moveSelection(selectedIndex, by: action == .moveDown ? 1 : -1, count: tiles.count)
            render()
        case .close:
            if query.isEmpty { close() } else { setQuery("") }
        case .keepShown, .alwaysHide:
            break
        }
    }

    func setQuery(_ newValue: String) {
        guard newValue != query else { return }
        query = newValue
        failure = nil
        selectedIndex = 0
        refreshContent()
        render()
    }

    /// A tile was clicked: open that app's own menu.
    func open(_ bundle: String) {
        guard openingBundle == nil, isVisible else { return }
        openingBundle = bundle
        failure = nil
        render()
        let name = catalog.entry(for: bundle)?.name ?? bundle
        host.open(bundle) { [weak self] result in
            self?.opened(name: name, result)
        }
    }

    private func opened(name: String, _ result: PaletteOpenResult) {
        openingBundle = nil
        switch result {
        case .opened:
            close()
        case .noItem:
            failure = String(format: "macOS found no room for %@ in the menu bar. Expand the bar, or move an icon you rarely use to Always hidden.".localized, name)
            render()
        case .noPress:
            failure = String(format: "%@ can't be opened from here".localized, name)
            render()
        case .sensitive, .unavailable:
            refreshContent()
            render()
        }
    }

    private func move(_ section: MenuBarSection, _ bundle: String) {
        host.move(section, bundle)
        refreshContent()
        render()
    }

    // MARK: Drawing

    private func refreshContent() {
        let candidates = PaletteController.candidates(from: catalog.entries)
        content = IconWindowModel.content(candidates: candidates, environment: host.environment(), query: query)
        let environment = host.environment()
        overflowTiles = environment.accessibilityTrusted && environment.engineAvailable
            ? IconWindowModel.overflowTiles(candidates: candidates, inOverflow: overflowBundles, query: query) : []
        selectedIndex = min(selectedIndex, max(allTiles.count - 1, 0))
    }

    private func render() {
        guard let panel, let contentView else { return }
        let tiles = allTiles
        contentView.apply(content: content, query: query, minColumns: openingColumns, overflowTiles: overflowTiles,
                          selectedBundle: tiles.indices.contains(selectedIndex) ? tiles[selectedIndex].bundleIdentifier : nil,
                          openingBundle: openingBundle, failure: failure,
                          systemOverflowShown: systemOverflowShown,
                          pinsSections: host.environment().pinsSections,
                          icon: { [catalog] in catalog.entry(for: $0)?.icon })
        contentView.layoutSubtreeIfNeeded()
        let size = contentView.fittingSize
        let frame = PalettePlacement.frame(size: size, arrow: host.arrowFrame(), pointer: pointer(), screens: screens())
        panel.setFrame(frame ?? NSRect(origin: panel.frame.origin, size: size), display: true)
    }
}

// MARK: - Views

/// The window's content: a search field, a note when macOS's « is up, the grid of
/// hidden apps by section, and a footer with the keys and the way to expand.
/// The search field and the footer stay put while the grid redraws, so typing
/// never loses the caret.
final class IconWindowView: NSView, NSTextFieldDelegate {
    static let tileSize = NSSize(width: 74, height: 72)
    static let tileSpacing: CGFloat = 2
    static let padding: CGFloat = 10
    static let minWidth: CGFloat = 380

    var onQueryChange: ((String) -> Void)?
    var onTileClick: ((String) -> Void)?
    var onMove: ((MenuBarSection, String) -> Void)?
    var onExpand: (() -> Void)?
    var onSettings: (() -> Void)?
    var onMakeRoom: (() -> Void)?
    var onAccessibility: (() -> Void)?

    let searchField = NSTextField()
    private let countLabel = NSTextField(labelWithString: "")
    private let banner = NSStackView()
    private let body = NSStackView()
    private let failureLabel = NSTextField(wrappingLabelWithString: "")
    private let footer = NSStackView()
    private let expandButton = NSButton()
    private var widthConstraint: NSLayoutConstraint?
    private var bodyWidth: CGFloat = 0

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.separatorColor.cgColor

        let blur = NSVisualEffectView()
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blur)

        let stack = NSStackView(views: [searchRow(), Self.divider(), banner, body, failureLabel, Self.divider(), footerRow()])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 0
        stack.setCustomSpacing(8, after: banner)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        banner.orientation = .horizontal
        banner.isHidden = true
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 4
        body.edgeInsets = NSEdgeInsets(top: 8, left: Self.padding, bottom: 8, right: Self.padding)
        failureLabel.font = .systemFont(ofSize: 11)
        failureLabel.textColor = .systemOrange
        failureLabel.isHidden = true

        let width = widthAnchor.constraint(equalToConstant: Self.minWidth)
        widthConstraint = width
        NSLayoutConstraint.activate([
            width,
            blur.leadingAnchor.constraint(equalTo: leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.topAnchor.constraint(equalTo: topAnchor),
            blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    static func width(columns: Int) -> CGFloat {
        let grid = CGFloat(columns) * tileSize.width + CGFloat(max(columns - 1, 0)) * tileSpacing + 2 * padding
        return max(minWidth, grid)
    }

    // MARK: Fixed parts

    private func searchRow() -> NSView {
        let glass = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil) ?? NSImage())
        glass.contentTintColor = .secondaryLabelColor
        glass.symbolConfiguration = .init(pointSize: 14, weight: .medium)
        searchField.isBordered = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = .systemFont(ofSize: 15)
        searchField.placeholderString = "Search hidden icons".localized
        searchField.delegate = self
        searchField.cell?.isScrollable = true
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        countLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        countLabel.textColor = .secondaryLabelColor
        countLabel.alignment = .center
        countLabel.wantsLayer = true
        countLabel.layer?.cornerRadius = 8
        let row = NSStackView(views: [glass, searchField, countLabel])
        row.spacing = 8
        row.alignment = .centerY
        row.edgeInsets = NSEdgeInsets(top: 11, left: 14, bottom: 11, right: 14)
        return row
    }

    private func footerRow() -> NSView {
        let hints = NSTextField(labelWithString: "↩ " + "Open".localized + "   ↑↓   ⌘1–9")
        hints.font = .systemFont(ofSize: 10.5)
        hints.textColor = .tertiaryLabelColor
        hints.lineBreakMode = .byTruncatingTail
        hints.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        expandButton.title = "Expand the bar".localized
        expandButton.image = NSImage(systemSymbolName: "curtains.open", accessibilityDescription: nil)
        expandButton.imagePosition = .imageLeading
        expandButton.bezelStyle = .accessoryBarAction
        expandButton.controlSize = .small
        expandButton.target = self
        expandButton.action = #selector(expandPressed)
        expandButton.toolTip = "Shift-click the arrow does the same.".localized
        let gear = NSButton(image: NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings…".localized) ?? NSImage(),
                            target: self, action: #selector(settingsPressed))
        gear.isBordered = false
        gear.contentTintColor = .secondaryLabelColor
        gear.toolTip = "Settings…".localized
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        footer.setViews([hints, spacer, expandButton, gear], in: .leading)
        footer.spacing = 8
        footer.alignment = .centerY
        footer.edgeInsets = NSEdgeInsets(top: 7, left: 14, bottom: 8, right: 10)
        return footer
    }

    private static func divider() -> NSView {
        let line = NSBox()
        line.boxType = .separator
        return line
    }

    // MARK: Content

    func apply(content: IconWindowContent, query: String = "", minColumns: Int = 1, overflowTiles: [IconWindowTile] = [],
               selectedBundle: String? = nil, openingBundle: String?,
               failure: String?, systemOverflowShown: Bool = false, pinsSections: Bool, icon: (String) -> NSImage?) {
        let width = Self.width(columns: max(minColumns, IconWindowModel.columns(for: content)))
        widthConstraint?.constant = width
        let inner = width - 2 * Self.padding
        if searchField.stringValue != query { searchField.stringValue = query }
        let total = content.tileCount + overflowTiles.count
        countLabel.stringValue = total > 0 ? "\(total)" : ""
        // Coulisse: the window opens on a collapsed bar; when even that overflows,
        // expanding would only push more icons into «, so the button goes.
        expandButton.isHidden = content == .accessibilityOff || content == .engineUnavailable || systemOverflowShown

        updateBanner(systemOverflowShown, listsItsIcons: !overflowTiles.isEmpty, width: width)

        body.arrangedSubviews.forEach { $0.removeFromSuperview() }
        func grid(_ tiles: [IconWindowTile]) {
            for row in IconWindowModel.rows(tiles) {
                let views = row.map { tile -> NSView in
                    let view = IconTileView(tile: tile, icon: icon(tile.bundleIdentifier),
                                            selected: tile.bundleIdentifier == selectedBundle && openingBundle == nil,
                                            opening: tile.bundleIdentifier == openingBundle,
                                            dimmed: openingBundle != nil && tile.bundleIdentifier != openingBundle,
                                            pinsSections: pinsSections)
                    view.onClick = { [weak self] in self?.onTileClick?(tile.bundleIdentifier) }
                    view.onMove = { [weak self] in self?.onMove?($0, tile.bundleIdentifier) }
                    return view
                }
                let line = NSStackView(views: views)
                line.spacing = Self.tileSpacing
                body.addArrangedSubview(line)
            }
        }
        defer {
            // Coulisse: shown apps macOS keeps in its «, reachable from here too.
            if !overflowTiles.isEmpty {
                add(sectionLabel("In macOS's « button".localized), width: inner)
                grid(overflowTiles)
            }
        }
        if !overflowTiles.isEmpty, content == .nothingHidden || { if case .noMatch = content { return true }; return false }() {
            failureLabel.stringValue = failure ?? ""
            failureLabel.isHidden = failure == nil
            return
        }
        switch content {
        case .tiles(let hidden, let alwaysHidden):
            let both = !hidden.isEmpty && !alwaysHidden.isEmpty
            for (section, tiles) in [(MenuBarSection.hidden, hidden), (.alwaysHidden, alwaysHidden)] where !tiles.isEmpty {
                if both || section == .alwaysHidden || !overflowTiles.isEmpty {
                    add(sectionLabel(PaletteContentView.sectionTitle(section)), width: inner)
                }
                grid(tiles)
            }
        case .nothingHidden:
            add(emptyState(symbol: "checkmark.circle", title: "Nothing is hidden right now".localized,
                           detail: "Hold ⌘ and drag an icon left of the arrow, or pick sections in Settings.".localized), width: inner)
        case .noMatch(let typed):
            add(emptyState(symbol: "magnifyingglass", title: String(format: "No hidden icon matches “%@”".localized, typed),
                           detail: nil), width: inner)
        case .engineUnavailable:
            add(emptyState(symbol: "pause.circle", title: "Coulisse is not hiding icons right now".localized, detail: nil), width: inner)
        case .accessibilityOff:
            add(emptyState(symbol: "lock.shield", title: "Coulisse needs Accessibility access".localized,
                           detail: nil, button: ("Open System Settings".localized, #selector(accessibilityPressed))), width: inner)
        }

        failureLabel.stringValue = failure ?? ""
        failureLabel.isHidden = failure == nil
        failureLabel.preferredMaxLayoutWidth = inner
    }

    private func updateBanner(_ shown: Bool, listsItsIcons: Bool = false, width: CGFloat) {
        banner.arrangedSubviews.forEach { $0.removeFromSuperview() }
        banner.isHidden = !shown
        guard shown else { return }
        let icon = NSImageView(image: NSImage(systemSymbolName: "chevron.left.2", accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = .systemOrange
        let text = NSTextField(wrappingLabelWithString: (listsItsIcons
            ? "Your menu bar is full even with icons hidden, so expanding it would show nothing more. Everything is here, the icons in macOS's « button included."
            : "Your menu bar is full even with icons hidden, so expanding it would show nothing more. Everything is here.").localized)
        text.font = .systemFont(ofSize: 11)
        text.preferredMaxLayoutWidth = width - 150
        let room = NSButton(title: "Make room".localized, target: self, action: #selector(makeRoomPressed))
        room.bezelStyle = .accessoryBarAction
        room.controlSize = .small
        banner.setViews([icon, text, room], in: .leading)
        banner.spacing = 8
        banner.alignment = .centerY
        banner.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 10)
        banner.wantsLayer = true
        banner.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.1).cgColor
    }

    private func add(_ view: NSView, width: CGFloat) {
        body.addArrangedSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: width).isActive = true
    }

    private func sectionLabel(_ text: String) -> NSView {
        let label = NSTextField(labelWithString: text.uppercased())
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.textColor = .tertiaryLabelColor
        return label
    }

    private func emptyState(symbol: String, title: String, detail: String?, button: (String, Selector)? = nil) -> NSView {
        let image = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        image.symbolConfiguration = .init(pointSize: 22, weight: .regular)
        image.contentTintColor = .tertiaryLabelColor
        let titleLabel = NSTextField(wrappingLabelWithString: title)
        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        titleLabel.alignment = .center
        var views: [NSView] = [image, titleLabel]
        if let detail {
            let detailLabel = NSTextField(wrappingLabelWithString: detail)
            detailLabel.font = .systemFont(ofSize: 11)
            detailLabel.textColor = .secondaryLabelColor
            detailLabel.alignment = .center
            views.append(detailLabel)
        }
        if let button {
            let control = NSButton(title: button.0, target: self, action: button.1)
            control.bezelStyle = .rounded
            control.controlSize = .small
            views.append(control)
        }
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 8, bottom: 14, right: 8)
        return stack
    }

    func controlTextDidChange(_ notification: Notification) {
        onQueryChange?(searchField.stringValue)
    }

    @objc private func expandPressed() { onExpand?() }
    @objc private func settingsPressed() { onSettings?() }
    @objc private func makeRoomPressed() { onMakeRoom?() }
    @objc private func accessibilityPressed() { onAccessibility?() }
}

/// One hidden app: its icon and name. Click opens its menu; right-click moves it
/// to another section.
final class IconTileView: NSView {
    var onClick: (() -> Void)?
    var onMove: ((MenuBarSection) -> Void)?

    private let tile: IconWindowTile
    private let pinsSections: Bool
    private let isSelectedTile: Bool
    private let name: NSTextField
    private var hovering = false {
        didSet { paint() }
    }

    init(tile: IconWindowTile, icon: NSImage?, selected: Bool = false, opening: Bool, dimmed: Bool, pinsSections: Bool) {
        self.tile = tile
        self.pinsSections = pinsSections
        isSelectedTile = selected
        name = NSTextField(labelWithString: opening ? "Opening…".localized : tile.name)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 12
        alphaValue = dimmed ? 0.4 : 1

        let image = NSImageView(image: icon ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage())
        image.imageScaling = .scaleProportionallyUpOrDown
        image.translatesAutoresizingMaskIntoConstraints = false
        image.alphaValue = opening ? 0.5 : 1
        name.font = .systemFont(ofSize: 11, weight: selected ? .semibold : .regular)
        name.alignment = .center
        name.lineBreakMode = .byTruncatingTail
        name.maximumNumberOfLines = 1
        name.translatesAutoresizingMaskIntoConstraints = false
        addSubview(image)
        addSubview(name)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: IconWindowView.tileSize.width),
            heightAnchor.constraint(equalToConstant: IconWindowView.tileSize.height),
            image.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            image.centerXAnchor.constraint(equalTo: centerXAnchor),
            image.widthAnchor.constraint(equalToConstant: 36),
            image.heightAnchor.constraint(equalToConstant: 36),
            name.topAnchor.constraint(equalTo: image.bottomAnchor, constant: 5),
            name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            name.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
        ])
        toolTip = tile.name + (pinsSections ? " — " + "Right-click: section".localized : "")
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(tile.name)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        paint()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            if isSelectedTile {
                layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(hovering ? 0.28 : 0.2).cgColor
                layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.6).cgColor
                layer?.borderWidth = 1
            } else {
                layer?.backgroundColor = hovering ? NSColor.labelColor.withAlphaComponent(0.08).cgColor : nil
                layer?.borderWidth = 0
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onClick?()
    }

    override func mouseDown(with event: NSEvent) {
        // Handled on mouse up, like a button: a press that slides off does nothing.
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard pinsSections else { return nil }
        let menu = NSMenu()
        for (section, title) in [(MenuBarSection.visible, "Show"), (.hidden, "Hide"), (.alwaysHidden, "Always hide")] {
            let item = NSMenuItem(title: title.localized, action: #selector(movePicked(_:)), keyEquivalent: "")
            item.target = self
            item.tag = section.rawValue
            item.state = section == tile.section ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    @objc private func movePicked(_ sender: NSMenuItem) {
        guard let section = MenuBarSection(rawValue: sender.tag), section != tile.section else { return }
        onMove?(section)
    }
}
#endif
