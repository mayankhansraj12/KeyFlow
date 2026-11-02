import KeyFlowCore
import SwiftUI

extension GestureCreatorView {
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
