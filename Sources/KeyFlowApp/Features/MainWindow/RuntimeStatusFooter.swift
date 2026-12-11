import SwiftUI

extension AppModel {
    /// The current answer to "is KeyFlow working?".
    var runtimeStatus: RuntimeStatusPresentation {
        RuntimeStatusPresentation(
            .init(
                configurationStatus: configurationStatus,
                isPaused: isPaused,
                isRecording: isRecording,
                engineStatus: engineStatus,
                multitouchStatus: multitouchStatus
            )
        )
    }
}

/// The bottom of the sidebar: KeyFlow's status in a word and a pause button.
struct RuntimeStatusFooter: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let status = model.runtimeStatus
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: KFSpacing.s) {
                VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                    StatusLabel(status.shortTitle, tone: status.tone)
                        .font(.kfRowTitle.weight(.medium))
                    Text(status.detail)
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(status.detail)
                }
                Spacer(minLength: KFSpacing.s)
                if status.canTogglePause {
                    let title = model.isPaused ? "Resume KeyFlow" : "Pause KeyFlow"
                    Button {
                        model.setPaused(!model.isPaused)
                    } label: {
                        Image(systemName: model.isPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(.borderless)
                    .help(title)
                    .accessibilityLabel(title)
                }
            }
            .padding(.horizontal, KFSpacing.m)
            .padding(.vertical, KFSpacing.s + 2)
        }
    }
}
