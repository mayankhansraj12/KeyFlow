import KeyFlowCore
import SwiftUI

/// Chooses the tap or click for one fixed feature. Gestures owned by another
/// feature stay visible but disabled, naming their owner.
struct GestureTriggerPicker: View {
    let feature: GestureFeature
    let settings: GestureSettings
    @Binding var selection: DiscreteGestureTrigger

    var body: some View {
        Picker("Gesture for \(feature.displayName)", selection: $selection) {
            ForEach(DiscreteGestureTrigger.allCases) { trigger in
                if let owner = settings.owner(of: trigger, excluding: feature) {
                    Text("\(trigger.displayName) — Used by \(owner.displayName)")
                        .tag(trigger)
                        .disabled(true)
                } else {
                    Text(trigger.displayName).tag(trigger)
                }
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(width: KFLayout.menuControlWidth)
    }
}
