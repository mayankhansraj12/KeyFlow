import SwiftUI

/// One result in the Activity list: what ran, how it was triggered, and whether
/// it worked.
struct ActivityRow: View {
    let record: ActivityRecord

    var body: some View {
        SettingsRow(record.mappingName, detail: detail, systemImage: symbol) {
            HStack(spacing: KFSpacing.s) {
                if record.occurrenceCount > 1 {
                    Text("×\(record.occurrenceCount)").font(.kfValue).foregroundStyle(.secondary)
                }
                switch record.outcome {
                case .succeeded: StatusBadge("Done", tone: .positive)
                case .failed: StatusBadge("Failed", tone: .critical)
                }
                Text(record.timestamp, style: .time)
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }

    private var detail: String {
        let source = "\(record.trigger) → \(record.action)"
        if case let .failed(message) = record.outcome { return "\(source)\n\(message)" }
        return source
    }

    private var symbol: String {
        switch record.outcome {
        case .succeeded: "checkmark.circle"
        case .failed: "xmark.octagon"
        }
    }
}
