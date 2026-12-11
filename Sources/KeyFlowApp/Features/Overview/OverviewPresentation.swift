import Foundation

/// Everything the Overview page shows, computed from plain values so it can be
/// tested without rendering.
struct OverviewPresentation: Equatable {
    struct Inputs: Equatable {
        var runtime: RuntimeStatusPresentation
        var shortcutCount = 0
        var enabledShortcutCount = 0
        var conflictCount = 0
        var enabledGestureFeatures: [String] = []
        var windowSwitcherEnabled = false
        var customGestureCount = 0
        var enabledCustomGestureCount = 0
        var needsRetestCount = 0
        var calibrationSummary = "Using KeyFlow defaults"
        var calibrationReviewRecommended = false
        var accessibilityMissing = false
        var inputMonitoringRequired = false
        var loginItemNeedsApproval = false
        var dockRelaunchPending = false
        var updateAvailableTitle: String?
        var updateSummary = "Up to date"
    }

    enum Action: Equatable {
        case open(MainSection)
        case openLoginItems
        case relaunch
        case openGestureStudio
    }

    struct AttentionItem: Identifiable, Equatable {
        let id: String
        let tone: KFStatusTone
        let title: String
        let actionTitle: String
        let action: Action
    }

    struct FeatureCard: Identifiable, Equatable {
        let section: MainSection
        let summary: String
        let isOn: Bool

        var id: MainSection { section }
    }

    let attention: [AttentionItem]
    let features: [FeatureCard]

    init(_ inputs: Inputs) {
        attention = Self.attention(inputs)
        features = Self.features(inputs)
    }

    private static func attention(_ inputs: Inputs) -> [AttentionItem] {
        var items: [AttentionItem] = []
        if inputs.accessibilityMissing {
            items.append(
                .init(
                    id: "accessibility", tone: .caution, title: "Accessibility access is off",
                    actionTitle: "Open Permissions", action: .open(.permissions)))
        } else if inputs.inputMonitoringRequired {
            items.append(
                .init(
                    id: "inputMonitoring", tone: .caution, title: "macOS is blocking shortcuts",
                    actionTitle: "Open Permissions", action: .open(.permissions)))
        }
        if inputs.conflictCount > 0 {
            items.append(
                .init(
                    id: "conflicts", tone: .caution,
                    title: inputs.conflictCount == 1
                        ? "1 shortcut has a conflict" : "\(inputs.conflictCount) shortcuts have conflicts",
                    actionTitle: "Open Shortcuts", action: .open(.shortcuts)))
        }
        if inputs.needsRetestCount > 0 {
            items.append(
                .init(
                    id: "retest", tone: .caution,
                    title: inputs.needsRetestCount == 1
                        ? "1 custom gesture needs a retest"
                        : "\(inputs.needsRetestCount) custom gestures need a retest",
                    actionTitle: "Open Gesture Studio", action: .openGestureStudio))
        }
        if inputs.calibrationReviewRecommended {
            items.append(
                .init(
                    id: "calibration", tone: .info, title: "Calibration review recommended after a macOS update",
                    actionTitle: "Open Calibration", action: .open(.calibration)))
        }
        if inputs.loginItemNeedsApproval {
            items.append(
                .init(
                    id: "loginItem", tone: .caution, title: "Launch at login needs approval in System Settings",
                    actionTitle: "Open Login Items", action: .openLoginItems))
        }
        if inputs.dockRelaunchPending {
            items.append(
                .init(
                    id: "dock", tone: .info, title: "Relaunch KeyFlow to update its Dock icon",
                    actionTitle: "Relaunch", action: .relaunch))
        }
        if let update = inputs.updateAvailableTitle {
            items.append(
                .init(id: "update", tone: .info, title: update, actionTitle: "Open Updates", action: .open(.updates)))
        }
        return items
    }

    private static func features(_ inputs: Inputs) -> [FeatureCard] {
        let shortcuts =
            switch inputs.shortcutCount {
            case 0: "No shortcuts yet"
            case 1: "1 shortcut, \(inputs.enabledShortcutCount) on"
            default: "\(inputs.shortcutCount) shortcuts, \(inputs.enabledShortcutCount) on"
            }
        let gestures =
            inputs.enabledGestureFeatures.isEmpty
            ? "All off" : "\(inputs.enabledGestureFeatures.joined(separator: ", ")) on"
        let custom =
            inputs.customGestureCount == 0
            ? "None yet" : "\(inputs.enabledCustomGestureCount) of \(inputs.customGestureCount) running"
        return [
            .init(section: .shortcuts, summary: shortcuts, isOn: inputs.enabledShortcutCount > 0),
            .init(section: .gestures, summary: gestures, isOn: !inputs.enabledGestureFeatures.isEmpty),
            .init(
                section: .windowSwitcher,
                summary: inputs.windowSwitcherEnabled ? "On" : "Off",
                isOn: inputs.windowSwitcherEnabled),
            .init(section: .customGestures, summary: custom, isOn: inputs.enabledCustomGestureCount > 0),
            .init(section: .calibration, summary: inputs.calibrationSummary, isOn: true),
            .init(section: .updates, summary: inputs.updateSummary, isOn: true),
        ]
    }
}
