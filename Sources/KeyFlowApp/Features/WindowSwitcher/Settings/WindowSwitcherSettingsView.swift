import KeyFlowCore
import SwiftUI

struct WindowSwitcherSettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                pageHeader
                SwitcherAppearancePreview(
                    preferences: model.windowSwitcherPreferences,
                    appearance: model.windowSwitcherPreferences.appearance
                )
                settingsLayout
            }
            .frame(maxWidth: 960, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.vertical, 26)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.top)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var pageHeader: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "rectangle.3.group.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: 44)
                .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 5) {
                Text("Window Switcher")
                    .font(.title2.weight(.semibold))
                Text("Move through open windows in any direction with a four-finger swipe.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 16)
            Text(model.gestureSettings.interactiveWindowSwitcherEnabled ? "On" : "Off")
                .font(.caption.weight(.semibold))
                .foregroundStyle(model.gestureSettings.interactiveWindowSwitcherEnabled ? .green : .secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.quaternary, in: Capsule())
            Toggle("Window Switcher", isOn: windowSwitcherEnabledBinding)
                .labelsHidden()
                .toggleStyle(.switch)
            Button("Restore Defaults") {
                model.resetWindowSwitcherPreferences()
            }
            .disabled(model.windowSwitcherPreferences == .default)
        }
        .padding(16)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 1)
        }
    }

    private var settingsLayout: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    layoutSettings
                    windowSettings
                }
                VStack(spacing: 16) {
                    appearanceSettings
                    detailSettings
                }
            }
            VStack(spacing: 16) {
                layoutSettings
                windowSettings
                appearanceSettings
                detailSettings
            }
        }
    }

    private var layoutSettings: some View {
        settingsCard(
            title: "Layout & Movement",
            detail: "Control the overlay scale and tracking response.",
            icon: "rectangle.resize"
        ) {
            settingRow(title: "Card size", detail: "Scale each window preview.") {
                Picker("Card size", selection: cardSizeBinding) {
                    ForEach(WindowSwitcherCardSize.allCases) { size in
                        Text(size.displayName).tag(size)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 235)
            }

            Divider().padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 9) {
                settingLabel("Movement speed", detail: navigationSpeedHelp)
                HStack(spacing: 10) {
                    Text("0.25×")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: navigationSpeedBinding, in: 0.25...2.5, step: 0.05)
                    Text("2.5×")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(model.windowSwitcherPreferences.navigationSpeed, specifier: "%.2f")×")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
            }
        }
    }

    private var windowSettings: some View {
        settingsCard(
            title: "Windows",
            detail: "Choose which real open windows are included.",
            icon: "macwindow.on.rectangle"
        ) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Windows shown", selection: windowScopeBinding) {
                    ForEach(WindowSwitcherWindowScope.allCases) { scope in
                        Text(scope.displayName).tag(scope)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                Text(windowScopeHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().padding(.vertical, 2)

            settingRow(title: "Preview fit", detail: previewStyleHelp) {
                Picker("Preview fit", selection: previewStyleBinding) {
                    ForEach(WindowSwitcherPreviewStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 210)
            }
        }
    }

    private var appearanceSettings: some View {
        settingsCard(
            title: "Appearance",
            detail: "Style only the Window Switcher overlay.",
            icon: "paintpalette.fill"
        ) {
            settingRow(title: "Theme", detail: "Follow the system or set a fixed contrast.") {
                Picker("Theme", selection: switcherThemeBinding) {
                    ForEach(OverlayTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            settingRow(title: "Surface", detail: "Use translucency or a solid panel.") {
                Picker("Surface", selection: switcherSurfaceBinding) {
                    ForEach(OverlaySurfaceStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            settingRow(title: "Colors", detail: "Set the surface and selection color.") {
                HStack(spacing: 8) {
                    Picker("Background", selection: switcherBackgroundBinding) {
                        ForEach(OverlayBackgroundColor.allCases) { color in
                            Text(color.displayName).tag(color)
                        }
                    }
                    .pickerStyle(.menu)
                    Picker("Accent", selection: switcherAccentBinding) {
                        ForEach(WindowSwitcherAccent.allCases) { accent in
                            Text(accent.displayName).tag(accent)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            Divider().padding(.vertical, 2)

            settingLabel("Background opacity", detail: "Window previews and the selection color remain clear.")
            HStack(spacing: 8) {
                Slider(value: switcherOpacityBinding, in: 0.45...1, step: 0.05)
                Text("\(Int((switcherAppearance.backgroundOpacity * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .frame(width: 34, alignment: .trailing)
            }

            HStack {
                Toggle("Subtle border", isOn: switcherBorderBinding)
                    .toggleStyle(.checkbox)
                Spacer()
                Text("Corner radius")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Stepper(
                    "\(Int(switcherAppearance.cornerRadius.rounded()))",
                    value: switcherCornerRadiusBinding,
                    in: 10...30,
                    step: 1
                )
                .fixedSize()
            }
        }
    }

    private var detailSettings: some View {
        settingsCard(
            title: "Preview Details",
            detail: "Keep only the information that helps you identify a window.",
            icon: "switch.2"
        ) {
            preferenceToggle(
                "Window titles",
                icon: "textformat",
                isOn: showTitlesBinding
            )
            preferenceToggle(
                "Application icons",
                icon: "app.dashed",
                isOn: showIconsBinding
            )
            preferenceToggle(
                "Preview backdrop",
                icon: "square.3.layers.3d",
                isOn: backdropBinding,
                isDisabled: model.windowSwitcherPreferences.previewStyle == .edgeToEdge
            )
        }
    }

    private func settingsCard<Content: View>(
        title: String,
        detail: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24, height: 24)
                    .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.72))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 1)
        }
    }

    private func settingRow<Content: View>(
        title: String,
        detail: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: 16) {
            settingLabel(title, detail: detail)
            Spacer(minLength: 12)
            content()
        }
    }

    private func settingLabel(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.callout.weight(.semibold))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func preferenceToggle(
        _ title: String,
        icon: String,
        isOn: Binding<Bool>,
        isDisabled: Bool = false
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Text(title)
                .font(.callout)
            Spacer()
            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .disabled(isDisabled)
    }

    private var previewStyleHelp: String {
        switch model.windowSwitcherPreferences.previewStyle {
        case .fullWindow: "Show the complete window without cropping."
        case .edgeToEdge: "Fill each card, cropping edges when necessary."
        }
    }

    private var navigationSpeedHelp: String {
        "Adjust finger travel per card. Hold at the trackpad edge to keep moving."
    }

    private var windowScopeHelp: String {
        switch model.windowSwitcherPreferences.windowScope {
        case .standardApplications: "Only real windows belonging to regular Dock applications."
        case .allActiveWindows:
            "Real open windows from Dock, accessory, menu-bar, and background applications."
        }
    }
}
