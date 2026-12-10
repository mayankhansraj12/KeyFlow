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
        .padding(KFSpacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kfCard()
    }
}

struct GestureCreatorAttemptEvidenceView: View {
    let results: [GestureCreatorAttemptResult]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Recorded Attempts")
                    .font(.kfSectionHeader)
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
        .padding(KFSpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kfCard()
    }
}

struct GestureTestLabEvidenceView: View {
    let report: GestureTestLabReport

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Check Results")
                    .font(.kfSectionHeader)
                Spacer()
                StatusBadge(report.outcome.label, tone: report.outcome == .passed ? .positive : .caution)
            }
            HStack(spacing: 24) {
                evidenceMetric(
                    "Examples passed",
                    attempts: report.attempts.filter { $0.expectation == .shouldMatch }
                )
                evidenceMetric(
                    "Ambiguous",
                    value: report.attempts.contains { $0.wasAmbiguous } ? "Yes" : "No"
                )
                evidenceMetric(
                    "Conflicts",
                    value:
                        "\(report.conflictReport.conflicts.count { $0.severity >= .needsChange })"
                )
                evidenceMetric(
                    "Notes",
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
        .padding(KFSpacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kfCard()
    }

    @ViewBuilder
    private var conflictGuidance: some View {
        if !report.conflictReport.conflicts.isEmpty {
            Divider()
            Text("Conflicts and notes").font(.kfRowTitle.weight(.semibold))
            GestureConflictList(conflicts: report.conflictReport.conflicts)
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
                .font(.kfMetric)
            Text(label)
                .font(.kfRowDetail)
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
