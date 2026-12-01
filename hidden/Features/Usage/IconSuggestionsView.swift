//
//  IconSuggestionsView.swift
//  Coulisse
//
//  Copyright © 2026 Lucas Minelli. MIT license.
//

#if HIDDENBAR_NATIVE_VISIBILITY
import AppKit

/// Settings › Icons: what Coulisse proposes from how the icons are used. Empty,
/// it takes no room.
final class IconSuggestionsView: NSStackView {
    private let tracker: IconUsageTracker
    private let catalog: MenuBarItemCatalog
    private var observers: [NSObjectProtocol] = []

    init(tracker: IconUsageTracker = .shared, catalog: MenuBarItemCatalog = .shared) {
        self.tracker = tracker
        self.catalog = catalog
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 6
        translatesAutoresizingMaskIntoConstraints = false
        for name in [Notification.Name.iconUsageChanged, .menuBarCatalogChanged, .pinnedSectionsChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.rebuild()
            })
        }
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    private func name(of bundle: String) -> String {
        catalog.entry(for: bundle)?.name ?? WorkspaceAppResolver().name(of: bundle) ?? bundle
    }

    private func rebuild() {
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        let suggestions = tracker.suggestions(catalog: catalog)
        isHidden = suggestions.isEmpty
        guard !suggestions.isEmpty else { return }
        var rows: [NSView] = [SettingsForm.row("Suggestions".localized,
                                               caption: "From the icons you click in the menu bar. Coulisse keeps only which app and when, on this Mac.".localized,
                                               control: nil)]
        for suggestion in suggestions {
            let title: String, caption: String, action: String
            switch suggestion {
            case .hide(let bundle, let days):
                title = String(format: "Hide %@".localized, name(of: bundle))
                caption = String(format: "Not opened for %d days".localized, days)
                action = "Hide"
            case .show(let bundle, let uses):
                title = String(format: "Keep %@ shown".localized, name(of: bundle))
                caption = String(format: "Opened %d times this week".localized, uses)
                action = "Show"
            }
            let apply = SuggestionButton(title: action.localized, target: self, action: #selector(applyPressed(_:)))
            apply.suggestion = suggestion
            apply.controlSize = .small
            let dismiss = SuggestionButton(title: "Not now".localized, target: self, action: #selector(dismissPressed(_:)))
            dismiss.suggestion = suggestion
            dismiss.controlSize = .small
            let buttons = NSStackView(views: [dismiss, apply])
            buttons.spacing = 6
            let row = SettingsForm.row(title, caption: caption, control: buttons)
            rows.append(row)
        }
        let group = SettingsGroupView(rows: rows)
        addArrangedSubview(group)
        group.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }

    @objc private func applyPressed(_ sender: SuggestionButton) {
        guard let suggestion = sender.suggestion else { return }
        switch suggestion {
        case .hide(let bundle, _): PinnedSectionEdits.set(.hidden, for: bundle, in: UserDefaultsPinnedSections())
        case .show(let bundle, _): PinnedSectionEdits.set(.visible, for: bundle, in: UserDefaultsPinnedSections())
        }
        // Answered: it does not come back for a while, whatever the next week holds.
        tracker.dismiss(suggestion.bundle)
    }

    @objc private func dismissPressed(_ sender: SuggestionButton) {
        guard let suggestion = sender.suggestion else { return }
        tracker.dismiss(suggestion.bundle)
    }
}

private final class SuggestionButton: NSButton {
    var suggestion: IconSuggestion?
}
#endif
