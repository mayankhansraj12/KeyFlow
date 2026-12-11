import KeyFlowCore

/// The rules both overlay editors apply when a choice changes another setting.
enum OverlayAppearanceEditing {
    /// A light background forces the light theme; graphite and midnight force
    /// the dark theme, so text stays readable.
    static func applyingBackground(
        _ background: OverlayBackgroundColor,
        to appearance: OverlayAppearancePreferences
    ) -> OverlayAppearancePreferences {
        var updated = appearance
        updated.backgroundColor = background
        switch background {
        case .light: updated.theme = .light
        case .graphite, .midnight: updated.theme = .dark
        default: break
        }
        return updated
    }

    /// Choosing a preset accent clears a custom color.
    static func applyingAccent(
        _ accent: WindowSwitcherAccent,
        to appearance: OverlayAppearancePreferences
    ) -> OverlayAppearancePreferences {
        var updated = appearance
        updated.accent = accent
        updated.customAccentColor = nil
        return updated
    }

    static func opacityLabel(_ opacity: Double) -> String {
        "\(Int((opacity * 100).rounded()))%"
    }

    static func cornerRadiusLabel(_ radius: Double) -> String {
        "\(Int(radius.rounded())) pt"
    }

    static let opacityRange = 0.45...1.0
    static let cornerRadiusRange = 10.0...30.0
}
