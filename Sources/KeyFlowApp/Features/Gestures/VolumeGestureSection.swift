import KeyFlowCore
import SwiftUI

/// Volume: the continuous swipe, how it responds, and a link to the Sound Bar.
struct VolumeGestureSection: View {
    @EnvironmentObject private var model: AppModel
    let openSoundBar: () -> Void

    private var preferences: VolumeAdjustmentPreferences { model.gestureSettings.volumePreferences }
    private var isOn: Bool { model.gestureSettings.volumeAdjustment.isEnabled }

    var body: some View {
        SettingsSection {
            FeatureHeader(
                title: "Volume",
                detail: "Swipe up or down to change the volume.",
                systemImage: "speaker.wave.3.fill",
                isOn: Binding(get: { isOn }, set: { model.setVolumeAdjustmentEnabled($0) })
            )
            Group {
                SettingsPickerRow(
                    title: "Gesture",
                    selection: Binding(
                        get: { model.gestureSettings.volumeAdjustment.trigger },
                        set: { model.setVolumeAdjustmentTrigger($0) }
                    )
                ) {
                    ForEach(VerticalGestureTrigger.volumeAdjustmentCases) { trigger in
                        Text(trigger.displayName).tag(trigger)
                    }
                }
                SettingsSliderRow(
                    title: "Speed",
                    detail: "How much the volume changes for the same finger movement.",
                    value: Binding(
                        get: { preferences.speedMultiplier },
                        set: { model.setVolumeAdjustmentSpeed($0) }
                    ),
                    range: 0.5...2.5,
                    step: 0.25,
                    valueLabel: GestureFeaturePresentation.speedLabel
                )
                SettingsPickerRow(
                    title: "Response delay",
                    detail: "Wait briefly before reacting, to ignore accidental swipes.",
                    selection: Binding(
                        get: { preferences.responseMilliseconds },
                        set: { model.setVolumeResponseMilliseconds($0) }
                    )
                ) {
                    ForEach(VolumeAdjustmentPreferences.allowedResponseMilliseconds, id: \.self) { milliseconds in
                        Text(GestureFeaturePresentation.responseDelayLabel(milliseconds: milliseconds))
                            .tag(milliseconds)
                    }
                }
                SettingsPickerRow(
                    title: "Step size",
                    style: .segmented,
                    selection: Binding(
                        get: { preferences.stepPercentage },
                        set: { model.setVolumeStepPercentage($0) }
                    )
                ) {
                    ForEach(VolumeAdjustmentPreferences.allowedStepPercentages, id: \.self) { percentage in
                        Text("\(percentage)%").tag(percentage)
                    }
                }
            }
            .disabled(!isOn)
            SettingsNavigationRow(
                title: "Sound Bar",
                detail: "Customize the on-screen volume indicator.",
                systemImage: "speaker.wave.2",
                action: openSoundBar
            )
        }
    }
}
