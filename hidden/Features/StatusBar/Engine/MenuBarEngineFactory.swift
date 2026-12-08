//
//  MenuBarEngineFactory.swift
//  Hidden Bar
//
//  Copyright © 2026 Console Labs. All rights reserved.
//

import AppKit

// The single place that picks a hiding mechanism for the running OS.
enum MenuBarEngineFactory {
    // True when the running build and OS hide icons natively (the arrow is the
    // boundary), false when the separator-length engine runs.
    static func usesNativeEngine(osMajorVersion: Int = ProcessInfo.processInfo.operatingSystemVersion.majorVersion) -> Bool {
        #if HIDDENBAR_NATIVE_VISIBILITY
        return osMajorVersion >= 27
        #else
        return false
        #endif
    }

    static func make(items: MenuBarItemProvider) -> MenuBarEngine {
        // macOS 27 ejects an inflated separator from the menu bar (#360). The
        // direct build hides natively there instead. The App Store build cannot:
        // the sandbox blocks the Accessibility reads that locate the sections.
        #if HIDDENBAR_NATIVE_VISIBILITY
        if usesNativeEngine() {
            let agentLaunches = AgentLaunchNotifications(isActive: {
                AgentLaunchNotifications.isActive(pinnedSectionsEnabled: Preferences.pinnedSectionsEnabled)
            })
            let engine = NativeVisibilityEngine(items: items,
                                                captureActivity: CaptureActivityMonitor(),
                                                runningBundleIdentifiers: {
                                                    Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
                                                },
                                                runsFromApplicationsFolder: runsFromApplicationsFolder,
                                                pausesHidingForUnkeepableItems: { Preferences.pauseHidingForUnkeepableItems },
                                                expandsWhenCaptureStarts: { Preferences.showWholeBarWhenCaptureStarts },
                                                sensitiveApps: { Preferences.presentationSensitiveApps },
                                                ruleShownApps: { AppRuleManager.shared.shownNow.union(ChangeWatcher.shared.shownNow) },
                                                arrowIsOnScreen: { [weak items] in
                                                    guard let window = items?.toggleItem.button?.window else { return true }
                                                    guard window.screen != nil, window.occlusionState.contains(.visible) else { return false }
                                                    // macOS 27.0 can report an item in « as visible: ask the « itself,
                                                    // from the read made as the bar expanded or began to collapse
                                                    // (never a walk on the main thread here).
                                                    let buttons = SystemOverflowIndicator.cachedButtons() ?? []
                                                    return !SystemOverflowMatcher.isItemInSystemOverflow(
                                                        windowFrame: window.frame, hasScreen: true, occlusionVisible: true, indicators: buttons)
                                                },
                                                sectionMemory: UserDefaultsSectionMemory(),
                                                workspaceNotifications: NSWorkspace.shared.notificationCenter,
                                                pinnedSections: UserDefaultsPinnedSections(),
                                                pinsSections: { Preferences.pinnedSectionsEnabled },
                                                ignoredDrags: { UserDefaultsDragLocks().bundles },
                                                agentLaunches: agentLaunches)
            // Coulisse: per-app rules re-apply the hold when the front app changes.
            AppRuleManager.shared.onChange = { [weak engine] in engine?.appRulesDidChange() }
            AppRuleManager.shared.start()
            ChangeWatcher.shared.onChange = { [weak engine] in engine?.appRulesDidChange() }
            ChangeWatcher.shared.start()
            let catalog = MenuBarItemCatalog.shared
            engine.onUnrestrictedRead = { layout, inventory in
                ArrivalsController.shared.noteInventory(inventory)
                catalog.record(layout: layout, inventory: inventory)
            }
            catalog.observeLaunches(on: [NSWorkspace.shared.notificationCenter, agentLaunches])
            return engine
        }
        #endif
        return LegacyLengthEngine(items: items)
    }

    // Debug builds run from build folders, so the check is off there unless a
    // test hook turns it on. Settings reads it too, for its status card.
    static func runsFromApplicationsFolder() -> Bool {
        #if DEBUG
        if !NativeVisibilityEngine.debugChecksInstallLocation { return true }
        #endif
        return NativeVisibilityEngine.isInApplicationsFolder(Bundle.main.bundleURL)
    }

    // Native hiding has no separator and needs the Accessibility permission.
    static var usesNativeVisibility: Bool { usesNativeEngine() }
}

extension AccessibilityPermission {
    static let shared = AccessibilityPermission(needsPermission: MenuBarEngineFactory.usesNativeVisibility)
}
