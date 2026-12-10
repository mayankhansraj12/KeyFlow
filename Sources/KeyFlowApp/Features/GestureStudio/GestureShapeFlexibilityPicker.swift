import SwiftUI

enum GestureShapeFlexibility: String, CaseIterable, Identifiable {
    case taught
    case anySize
    case anyOrientation
    case freeTransform

    var id: Self { self }

    init(isScaleInvariant: Bool, isRotationInvariant: Bool) {
        switch (isScaleInvariant, isRotationInvariant) {
        case (false, false): self = .taught
        case (true, false): self = .anySize
        case (false, true): self = .anyOrientation
        case (true, true): self = .freeTransform
        }
    }

    var isScaleInvariant: Bool { self == .anySize || self == .freeTransform }
    var isRotationInvariant: Bool { self == .anyOrientation || self == .freeTransform }

    var title: String {
        switch self {
        case .taught: "Taught proportions"
        case .anySize: "Any size"
        case .anyOrientation: "Any angle (360°)"
        case .freeTransform: "Any size & angle"
        }
    }

    var explanation: String {
        switch self {
        case .taught: "Keep the taught size and direction."
        case .anySize: "Allow smaller and larger versions."
        case .anyOrientation: "Match the path at every angle across the full 360°."
        case .freeTransform: "Match at any size and every angle across the full 360°."
        }
    }

    /// One sentence describing the current choice, for a section footer.
    var summary: String { "\(title): \(explanation.prefix(1).lowercased())\(explanation.dropFirst())" }

    var systemImage: String {
        switch self {
        case .taught: "ruler"
        case .anySize: "arrow.up.left.and.arrow.down.right"
        case .anyOrientation: "rotate.right"
        case .freeTransform: "viewfinder"
        }
    }
}

/// Position, size, and angle as three rows for a `SettingsSection`. Pair it
/// with `GestureShapeFlexibility.summary` as the section footer.
struct GestureShapeFlexibilityPicker: View {
    @Binding var selection: GestureShapeFlexibility
    var unavailable: Set<GestureShapeFlexibility> = []
    var onUnavailableSelection: ((GestureShapeFlexibility) -> Void)?

    var body: some View {
        SettingsRow(
            "Position",
            detail: "Recognized anywhere on the trackpad.",
            systemImage: "location.slash"
        ) {
            StatusLabel("Anywhere", tone: .positive)
        }
        SettingsRow(
            "Size",
            detail: scaleRestriction ?? "Whether the path must keep its taught size.",
            systemImage: "arrow.up.left.and.arrow.down.right"
        ) {
            Picker("Size", selection: scaleInvariant) {
                Text("As Taught").tag(false)
                Text("Any Size").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: KFLayout.segmentedMaxWidth)
        }
        SettingsRow(
            "Angle",
            detail: rotationRestriction ?? "Whether the path must keep its taught angle.",
            systemImage: "rotate.right"
        ) {
            Picker("Angle", selection: rotationInvariant) {
                Text("As Taught").tag(false)
                Text("Any Angle").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: KFLayout.segmentedMaxWidth)
        }
    }

    private var scaleInvariant: Binding<Bool> {
        Binding(
            get: { selection.isScaleInvariant },
            set: { value in
                select(
                    GestureShapeFlexibility(
                        isScaleInvariant: value,
                        isRotationInvariant: selection.isRotationInvariant
                    )
                )
            }
        )
    }

    private var scaleRestriction: String? {
        let taughtSize = GestureShapeFlexibility(
            isScaleInvariant: false,
            isRotationInvariant: selection.isRotationInvariant
        )
        return unavailable.contains(taughtSize) ? "Keeping the taught size needs new examples." : nil
    }

    private var rotationRestriction: String? {
        let taughtOrientation = GestureShapeFlexibility(
            isScaleInvariant: selection.isScaleInvariant,
            isRotationInvariant: false
        )
        return unavailable.contains(taughtOrientation) ? "Keeping the taught angle needs new examples." : nil
    }

    private var rotationInvariant: Binding<Bool> {
        Binding(
            get: { selection.isRotationInvariant },
            set: { value in
                select(
                    GestureShapeFlexibility(
                        isScaleInvariant: selection.isScaleInvariant,
                        isRotationInvariant: value
                    )
                )
            }
        )
    }

    private func select(_ option: GestureShapeFlexibility) {
        if unavailable.contains(option) {
            onUnavailableSelection?(option)
        } else {
            selection = option
        }
    }
}
