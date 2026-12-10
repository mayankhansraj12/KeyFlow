import KeyFlowCore
import SwiftUI

/// Theme, surface, colors, opacity, corner radius, and border for an on-screen
/// overlay. The Window Switcher and the Sound Bar use the same editor.
struct OverlayAppearanceEditor: View {
    @Binding var appearance: OverlayAppearancePreferences
    let allowsCustomAccent: Bool
    var onPickCustomAccent: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            SettingsPickerRow(title: "Theme", style: .segmented, selection: $appearance.theme) {
                ForEach(OverlayTheme.allCases) { Text($0.displayName).tag($0) }
            }
            Divider().padding(.leading, KFLayout.rowPaddingH)
            SettingsPickerRow(title: "Surface", style: .segmented, selection: $appearance.surfaceStyle) {
                ForEach(OverlaySurfaceStyle.allCases) { Text($0.displayName).tag($0) }
            }
            Divider().padding(.leading, KFLayout.rowPaddingH)
            SettingsRow("Background") {
                SwatchPicker(items: backgroundSwatches, selection: backgroundSelection, shape: .roundedSquare)
            }
            Divider().padding(.leading, KFLayout.rowPaddingH)
            SettingsRow("Accent") {
                HStack(spacing: KFSpacing.s) {
                    SwatchPicker(items: accentSwatches, selection: accentSelection)
                    if allowsCustomAccent, let onPickCustomAccent {
                        customAccentButton(action: onPickCustomAccent)
                    }
                }
            }
            Divider().padding(.leading, KFLayout.rowPaddingH)
            SettingsSliderRow(
                title: "Background opacity",
                value: $appearance.backgroundOpacity,
                range: OverlayAppearanceEditing.opacityRange,
                step: 0.05,
                valueLabel: OverlayAppearanceEditing.opacityLabel
            )
            Divider().padding(.leading, KFLayout.rowPaddingH)
            SettingsSliderRow(
                title: "Corner radius",
                value: $appearance.cornerRadius,
                range: OverlayAppearanceEditing.cornerRadiusRange,
                step: 1,
                valueLabel: OverlayAppearanceEditing.cornerRadiusLabel
            )
            Divider().padding(.leading, KFLayout.rowPaddingH)
            SettingsToggleRow(title: "Border", isOn: $appearance.showsBorder)
        }
    }

    private var backgroundSwatches: [KFSwatch<OverlayBackgroundColor>] {
        OverlayBackgroundColor.allCases.map { background in
            var candidate = appearance
            candidate.backgroundColor = background
            return KFSwatch(value: background, name: background.displayName, color: candidate.swiftUIBackgroundColor)
        }
    }

    private var accentSwatches: [KFSwatch<WindowSwitcherAccent>] {
        WindowSwitcherAccent.allCases.map { KFSwatch(value: $0, name: $0.displayName, color: Color($0)) }
    }

    private var backgroundSelection: Binding<OverlayBackgroundColor?> {
        Binding(
            get: { appearance.backgroundColor },
            set: { value in
                guard let value else { return }
                appearance = OverlayAppearanceEditing.applyingBackground(value, to: appearance)
            }
        )
    }

    private var accentSelection: Binding<WindowSwitcherAccent?> {
        Binding(
            get: { appearance.customAccentColor == nil ? appearance.accent : nil },
            set: { value in
                guard let value else { return }
                appearance = OverlayAppearanceEditing.applyingAccent(value, to: appearance)
            }
        )
    }

    private func customAccentButton(action: @escaping () -> Void) -> some View {
        let isSelected = appearance.customAccentColor != nil
        return Button(action: action) {
            Circle()
                .fill(
                    AngularGradient(
                        colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                        center: .center
                    )
                )
                .overlay {
                    if isSelected {
                        Circle().fill(appearance.swiftUIAccentColor).padding(5)
                    }
                }
                .frame(width: 22, height: 22)
                .padding(3)
                .overlay {
                    if isSelected { Circle().strokeBorder(Color.accentColor, lineWidth: 2) }
                }
        }
        .buttonStyle(.plain)
        .help("Custom Color…")
        .accessibilityLabel("Custom Color")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
