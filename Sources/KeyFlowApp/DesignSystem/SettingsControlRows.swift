import SwiftUI

/// A row with a switch. Switches are always small and carry their row's title
/// as their accessibility label.
struct SettingsToggleRow: View {
    let title: String
    var detail: String?
    var systemImage: String?
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title, detail: detail, systemImage: systemImage) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }
}

/// A row with a menu or segmented picker.
struct SettingsPickerRow<Value: Hashable, Options: View>: View {
    enum Style {
        case menu
        case segmented
    }

    let title: String
    var detail: String?
    var systemImage: String?
    var style: Style = .menu
    @Binding var selection: Value
    @ViewBuilder var options: () -> Options

    var body: some View {
        SettingsRow(title, detail: detail, systemImage: systemImage) {
            switch style {
            case .menu:
                Picker(title, selection: $selection, content: options)
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: KFLayout.menuControlWidth, alignment: .trailing)
            case .segmented:
                Picker(title, selection: $selection, content: options)
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: KFLayout.segmentedMaxWidth)
            }
        }
    }
}

/// A row with a slider and its formatted value.
struct SettingsSliderRow: View {
    let title: String
    var detail: String?
    var systemImage: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?
    let valueLabel: (Double) -> String

    var body: some View {
        SettingsRow(title, detail: detail, systemImage: systemImage) {
            HStack(spacing: KFSpacing.s) {
                slider
                    .frame(width: KFLayout.sliderWidth)
                    .accessibilityLabel(title)
                    .accessibilityValue(valueLabel(value))
                Text(valueLabel(value))
                    .font(.kfValue)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: KFLayout.valueWidth, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private var slider: some View {
        if let step {
            Slider(value: $value, in: range, step: step)
        } else {
            Slider(value: $value, in: range)
        }
    }
}

/// A row that shows a read-only value.
struct SettingsValueRow: View {
    let title: String
    var detail: String?
    var systemImage: String?
    let value: String
    var selectable = false

    var body: some View {
        SettingsRow(title, detail: detail, systemImage: systemImage) {
            valueText
        }
    }

    @ViewBuilder
    private var valueText: some View {
        let text = Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        if selectable {
            text.textSelection(.enabled)
        } else {
            text
        }
    }
}

/// A row that opens another page or window.
struct SettingsNavigationRow: View {
    let title: String
    var detail: String?
    var systemImage: String?
    var value: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SettingsRow(title, detail: detail, systemImage: systemImage) {
                HStack(spacing: KFSpacing.s) {
                    if let value {
                        Text(value).foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.kfRowDetail.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
