import KeyFlowCore
import SwiftUI

struct GestureCreatorAttemptCompactView: View {
    let result: GestureCreatorAttemptResult

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: result.verdict.icon)
                .foregroundStyle(result.verdict.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.title)
                    .font(.callout.weight(.semibold))
                Text(result.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(result.verdict.color.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct GestureCreatorAttemptEvidenceView: View {
    let results: [GestureCreatorAttemptResult]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Attempt Evidence", systemImage: "list.bullet.clipboard")
                    .font(.headline)
                Spacer()
                Text("Last \(results.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(results.suffix(8).reversed().enumerated()), id: \.element.id) {
                index, result in
                if index > 0 { Divider() }
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: result.verdict.icon)
                        .foregroundStyle(result.verdict.color)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(result.title)
                                .font(.callout.weight(.semibold))
                            Spacer()
                            Text("#\(result.sequenceNumber)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text(result.detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if let metrics = result.metrics {
                            Text(metrics.summary)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct GestureTestLabEvidenceView: View {
    let report: GestureTestLabReport

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Test Lab Evidence", systemImage: "checklist.checked")
                    .font(.headline)
                Spacer()
                Text(report.outcome.label)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(report.outcome == .passed ? Color.green : Color.orange)
            }
            HStack(spacing: 24) {
                evidenceMetric(
                    "Positive passes",
                    attempts: report.attempts.filter { $0.expectation == .shouldMatch }
                )
                evidenceMetric(
                    "Ambiguous",
                    value: report.attempts.contains { $0.wasAmbiguous } ? "Yes" : "No"
                )
                evidenceMetric(
                    "Blocking conflicts",
                    value:
                        "\(report.conflictReport.conflicts.count { $0.severity >= .needsChange })"
                )
                evidenceMetric(
                    "Compatibility notes",
                    value:
                        "\(report.conflictReport.conflicts.count { $0.severity < .needsChange })"
                )
            }
            if let average = averageCommitTime {
                Text("Average positive commit: \(Int(average * 1_000)) ms")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if let shapeSummary {
                Text(shapeSummary)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            conflictGuidance
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder
    private var conflictGuidance: some View {
        if !report.conflictReport.conflicts.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("Compatibility and conflict checks")
                    .font(.callout.weight(.semibold))
                ForEach(Array(report.conflictReport.conflicts.enumerated()), id: \.offset) {
                    _, conflict in
                    VStack(alignment: .leading, spacing: 3) {
                        Label(
                            conflict.title,
                            systemImage: conflict.severity >= .needsChange
                                ? "exclamationmark.octagon.fill" : "info.circle.fill"
                        )
                        .font(.callout.weight(.medium))
                        .foregroundStyle(
                            conflict.severity >= .needsChange ? Color.orange : Color.secondary
                        )
                        Text(conflict.explanation)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(conflict.suggestion)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(
                                conflict.severity >= .needsChange ? Color.orange : Color.secondary
                            )
                    }
                }
            }
        }
    }

    private var averageCommitTime: TimeInterval? {
        let values = report.attempts.compactMap(\.timeToCommit)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private var shapeSummary: String? {
        let assessments = report.attempts.compactMap(\.shapeAssessment)
        guard let required = assessments.first?.requiredSimilarity, !assessments.isEmpty else {
            return nil
        }
        let similarities = assessments.map(\.similarity)
        guard let minimum = similarities.min(), let maximum = similarities.max() else { return nil }
        return
            "Release-time shape similarity: \(percent(minimum))–\(percent(maximum)); pass threshold \(percent(required))."
    }

    private func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }

    private func evidenceMetric(_ label: String, attempts: [GestureTestAttempt]) -> some View {
        evidenceMetric(label, value: "\(attempts.count(where: \.passed)) / \(attempts.count)")
    }

    private func evidenceMetric(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.headline.monospacedDigit())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

extension GestureCreatorAttemptVerdict {
    var icon: String {
        switch self {
        case .accepted: "checkmark.circle.fill"
        case .rejected: "arrow.counterclockwise.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .accepted: .green
        case .rejected: .orange
        }
    }
}

extension GestureExampleMetrics {
    var summary: String {
        let duration = Int((self.duration * 1_000).rounded())
        let movement = Int((maximumMovement * 100).rounded())
        let distance = Int((translation.magnitude * 100).rounded())
        return
            "\(fingerCount) fingers • \(frameCount) frames • \(duration) ms • distance \(distance)% • drift \(movement)%"
    }
}
