import KeyFlowCore
import SwiftUI

/// One fixed feature (Mute, Play/Pause, or a screenshot): what it does, which
/// gesture runs it, and whether it is on.
struct DiscreteGestureRow: View {
    @EnvironmentObject private var model: AppModel
    let feature: GestureFeature

    var body: some View {
        let setting = model.discreteSetting(for: feature)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: KFSpacing.m) {
                IconTile(systemImage: GestureFeaturePresentation.systemImage(for: feature), size: .medium)
                VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                    Text(feature.displayName).font(.kfRowTitle)
                    Text(GestureFeaturePresentation.detail(for: feature))
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: KFSpacing.m)
                GestureTriggerPicker(
                    feature: feature,
                    settings: model.gestureSettings,
                    selection: Binding(
                        get: { model.discreteSetting(for: feature).trigger },
                        set: { model.setGestureFeatureTrigger(feature, trigger: $0) }
                    )
                )
                Toggle(
                    "Turn on \(feature.displayName)",
                    isOn: Binding(
                        get: { setting.isEnabled },
                        set: { model.setGestureFeatureEnabled(feature, enabled: $0) }
                    )
                )
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            }
            if model.gestureSettings.conflictingFeatures.contains(feature) {
                Label(GestureFeaturePresentation.conflictMessage, systemImage: KFStatusTone.caution.symbol)
                    .font(.kfRowDetail)
                    .foregroundStyle(.orange)
                    .padding(.top, KFSpacing.s)
                    .padding(.leading, 32 + KFSpacing.m)
            }
        }
        .padding(.horizontal, KFLayout.rowPaddingH)
        .padding(.vertical, KFLayout.rowPaddingV)
        .accessibilityElement(children: .contain)
    }
}
