import KeyFlowCore
import SwiftUI

extension GestureCreatorView {
    var shapeOptions: some View {
        VStack(alignment: .leading, spacing: KFLayout.sectionSpacing) {
            SettingsSection(
                "Path Flexibility",
                footer: "Used only when the recording is learned as a shape. "
                    + "Position is always ignored, and raw paths are never saved."
            ) {
                GestureShapeFlexibilityPicker(selection: shapeFlexibility)
            }
            SettingsSection("Match Requirement") {
                GestureMatchThresholdControl(percentage: $creator.shapeMatchThresholdPercentage)
                    .padding(.horizontal, KFLayout.rowPaddingH)
                    .padding(.vertical, KFSpacing.m)
            }
            if creator.coexistence == .earlyReservation {
                InlineBanner(
                    tone: .caution,
                    title: "Start area still applies",
                    message: "The path works anywhere, but \"From First Touch\" still needs its start area. "
                        + "Choose \"After a Match\" to start anywhere."
                )
            }
        }
        .disabled(!(creator.canEditSetup || creator.canEditLearnedPatternSettings))
    }

    var shapeFlexibility: Binding<GestureShapeFlexibility> {
        Binding(
            get: {
                GestureShapeFlexibility(
                    isScaleInvariant: creator.shapeIsScaleInvariant,
                    isRotationInvariant: creator.shapeIsRotationInvariant
                )
            },
            set: { option in
                if option == .freeTransform {
                    creator.usesFreeTransform = true
                } else {
                    creator.shapeIsScaleInvariant = option == .anySize
                    creator.shapeIsRotationInvariant = option == .anyOrientation
                }
            }
        )
    }
}
