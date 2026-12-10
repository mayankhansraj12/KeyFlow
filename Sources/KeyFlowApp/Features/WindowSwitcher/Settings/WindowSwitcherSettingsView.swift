import KeyFlowCore
import SwiftUI

/// Window Switcher: the four-finger switcher, a live preview of its look, and
/// its layout, scope, card details, and appearance.
struct WindowSwitcherSettingsView: View {
    @EnvironmentObject var model: AppModel
    @State private var confirmsRestore = false

    private var preferences: WindowSwitcherPreferences { model.windowSwitcherPreferences }

    var body: some View {
        SettingsPage("Window Switcher") {
            SettingsSection {
                FeatureHeader(
                    title: "Window Switcher",
                    detail: "Swipe sideways with four fingers, then move in any direction to pick a window. "
                        + "Lift to switch.",
                    systemImage: MainSection.windowSwitcher.systemImage,
                    isOn: windowSwitcherEnabledBinding
                )
            }
            PreviewStage {
                SwitcherAppearancePreview(preferences: preferences, appearance: preferences.appearance)
            }
            SettingsSection("Layout") {
                SettingsPickerRow(title: "Card size", style: .segmented, selection: cardSizeBinding) {
                    ForEach(WindowSwitcherCardSize.allCases) { Text($0.displayName).tag($0) }
                }
                SettingsSliderRow(
                    title: "Movement speed",
                    detail: "How far your fingers travel per window. Hold at the trackpad edge to keep moving.",
                    value: navigationSpeedBinding,
                    range: 0.25...2.5,
                    step: 0.05,
                    valueLabel: { String(format: "%.2f×", $0) }
                )
            }
            SettingsSection("Which Windows") {
                SettingsPickerRow(
                    title: "Show",
                    detail: windowScopeHelp,
                    style: .segmented,
                    selection: windowScopeBinding
                ) {
                    ForEach(WindowSwitcherWindowScope.allCases) { Text($0.displayName).tag($0) }
                }
                SettingsPickerRow(
                    title: "Preview fit",
                    detail: previewStyleHelp,
                    style: .segmented,
                    selection: previewStyleBinding
                ) {
                    ForEach(WindowSwitcherPreviewStyle.allCases) { Text($0.displayName).tag($0) }
                }
            }
            SettingsSection("Card Details") {
                SettingsToggleRow(title: "Window titles", systemImage: "textformat", isOn: showTitlesBinding)
                SettingsToggleRow(title: "Application icons", systemImage: "app.dashed", isOn: showIconsBinding)
                SettingsToggleRow(
                    title: "Preview backdrop",
                    detail: preferences.previewStyle == .edgeToEdge ? "Available with Full Window previews." : nil,
                    systemImage: "square.3.layers.3d",
                    isOn: backdropBinding
                )
                .disabled(preferences.previewStyle == .edgeToEdge)
            }
            SettingsSection("Appearance", footer: "Styles only the Window Switcher, not the Sound Bar.") {
                OverlayAppearanceEditor(appearance: appearanceBinding, allowsCustomAccent: false)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Restore Defaults") { confirmsRestore = true }
                    .disabled(preferences == .default)
            }
        }
        .confirmationDialog(
            "Restore the Window Switcher's default settings?",
            isPresented: $confirmsRestore,
            titleVisibility: .visible
        ) {
            Button("Restore Defaults", role: .destructive) { model.resetWindowSwitcherPreferences() }
        } message: {
            Text(
                "Layout, windows, card details, and appearance return to their defaults. The switcher stays on or off.")
        }
    }

    private var appearanceBinding: Binding<OverlayAppearancePreferences> {
        Binding(
            get: { preferences.appearance },
            set: { value in model.updateWindowSwitcherPreferences { $0.appearance = value } }
        )
    }

    private var previewStyleHelp: String {
        switch preferences.previewStyle {
        case .fullWindow: "Show the complete window without cropping."
        case .edgeToEdge: "Fill each card, cropping edges when necessary."
        }
    }

    private var windowScopeHelp: String {
        switch preferences.windowScope {
        case .standardApplications: "Only windows of regular apps in the Dock."
        case .allActiveWindows: "Windows of every running app, including menu-bar and background apps."
        }
    }
}
