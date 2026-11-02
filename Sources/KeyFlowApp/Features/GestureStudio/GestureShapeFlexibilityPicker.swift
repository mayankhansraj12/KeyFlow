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

    var systemImage: String {
        switch self {
        case .taught: "ruler"
        case .anySize: "arrow.up.left.and.arrow.down.right"
        case .anyOrientation: "rotate.right"
        case .freeTransform: "viewfinder"
        }
    }
}

struct GestureShapeFlexibilityPicker: View {
    @Binding var selection: GestureShapeFlexibility
    var unavailable: Set<GestureShapeFlexibility> = []
    var onUnavailableSelection: ((GestureShapeFlexibility) -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            propertyRow(
                title: "Position",
                explanation: "Recognize the path anywhere on the trackpad.",
                systemImage: "location.slash",
                restriction: nil
            ) {
                Label("Anywhere", systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Color.green)
            }
            Divider().padding(.leading, 44)
            propertyRow(
                title: "Size",
                explanation: "Choose whether the path must keep its taught dimensions.",
                systemImage: "arrow.up.left.and.arrow.down.right",
                restriction: scaleRestriction
            ) {
                Picker("Size", selection: scaleInvariant) {
                    Text("Taught size").tag(false)
                    Text("Any size").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
            }
            Divider().padding(.leading, 44)
            propertyRow(
                title: "Orientation",
                explanation: "Choose whether the path matches at its taught angle or across the full 360°.",
                systemImage: "rotate.right",
                restriction: rotationRestriction
            ) {
                Picker("Orientation", selection: rotationInvariant) {
                    Text("Taught angle").tag(false)
                    Text("Any angle (360°)").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 250)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
        }
        HStack(spacing: 8) {
            Image(systemName: selection.systemImage)
                .foregroundStyle(Color.accentColor)
            Text(selection.title)
                .font(.callout.weight(.semibold))
            Text("— \(selection.explanation)")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .accessibilityElement(children: .combine)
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
        return unavailable.contains(taughtSize) ? "Taught size requires re-teaching" : nil
    }

    private var rotationRestriction: String? {
        let taughtOrientation = GestureShapeFlexibility(
            isScaleInvariant: selection.isScaleInvariant,
            isRotationInvariant: false
        )
        return unavailable.contains(taughtOrientation) ? "Taught angle requires re-teaching" : nil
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

    private func propertyRow<Control: View>(
        title: String,
        explanation: String,
        systemImage: String,
        restriction: String?,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 32, height: 32)
                .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                if let restriction {
                    Text(restriction)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.orange)
                }
            }
            Spacer(minLength: 12)
            control()
        }
        .padding(12)
    }
}
