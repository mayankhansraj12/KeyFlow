import SwiftUI

/// Whether a Studio tool is reading the trackpad. One wording everywhere:
/// listening never runs actions.
struct TouchInputStatusLabel: View {
    let isListening: Bool
    var detail: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: KFSpacing.xxs) {
            StatusLabel(
                isListening ? "Listening, actions are off" : "Not listening",
                tone: isListening ? .positive : .caution
            )
            .font(.kfRowDetail.weight(.medium))
            if let detail {
                Text(detail).font(.kfRowDetail).foregroundStyle(.secondary)
            }
        }
    }
}

/// The reminder that Studio tools keep touch data only in memory.
struct StudioPrivacyFootnote: View {
    var text = "KeyFlow never runs actions, saves coordinates, or asks for Screen Recording here."

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "hand.raised").foregroundStyle(.secondary)
        }
        .font(.kfRowDetail)
        .foregroundStyle(.secondary)
    }
}
