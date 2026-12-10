import Foundation
import KeyFlowCore
import SwiftUI

struct GestureLiveTouchView: View {
    @ObservedObject var studio: GestureStudioModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState

    var body: some View {
        StudioPage(
            "Live Touch",
            subtitle: "See how KeyFlow reads a multi-finger gesture before creating one.",
            status: { TouchInputStatusLabel(isListening: studio.isInspecting) },
            content: {
                StudioWorkspace {
                    trackpadCard
                } panel: {
                    metricsCard
                }
                StudioPrivacyFootnote()
            }
        )
        .onAppear {
            studio.setWindowActive(controlActiveState != .inactive)
            studio.start(maximumFramesPerSecond: reduceMotion ? 30 : 60)
        }
        .onDisappear { studio.stop() }
        .onChange(of: reduceMotion) { _, newValue in
            studio.start(maximumFramesPerSecond: newValue ? 30 : 60)
        }
        .onChange(of: controlActiveState) { _, state in
            studio.setWindowActive(state != .inactive)
        }
    }

    private var trackpadCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Trackpad").font(.kfSectionHeader)
                Spacer()
                Text("1–5 fingers")
                    .font(.kfRowDetail.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            VirtualTrackpadView(
                snapshot: studio.snapshot,
                trails: studio.trails,
                showsTrails: !reduceMotion,
                accessibilityDescription: studio.accessibilityDescription
            )

            Text("The surface is normalized; marker spacing does not show the trackpad's physical size.")
                .font(.kfRowDetail)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                StatusLabel(studio.statusMessage, tone: studio.isInspecting ? .positive : .caution)
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(KFSpacing.l)
        .kfCard()
    }

    private var metricsCard: some View {
        SettingsSection("Measurements") {
            SettingsValueRow(title: "Fingers", value: "\(studio.snapshot?.contacts.count ?? 0)")
            SettingsValueRow(title: "Recognizer", value: studio.snapshot?.engineState.displayName ?? "Idle")
            SettingsValueRow(title: "Possible matches", value: candidateDescription)
            SettingsValueRow(title: "Direction", value: studio.snapshot?.features?.principalAxis.label ?? "—")
            SettingsValueRow(title: "Centroid", value: point(studio.snapshot?.features?.centroid))
            SettingsValueRow(title: "Distance", value: formatted(studio.snapshot?.features?.translation.magnitude))
            SettingsValueRow(
                title: "Velocity",
                value: formatted(studio.snapshot?.features?.centroidVelocity.magnitude, suffix: "/s")
            )
            SettingsValueRow(title: "Spread", value: formatted(studio.snapshot?.features?.spread))
            SettingsValueRow(title: "Scale", value: formatted(studio.snapshot?.features?.scale, suffix: "×"))
            SettingsValueRow(title: "Rotation", value: degrees(studio.snapshot?.features?.rotationRadians))
            SettingsValueRow(title: "Zone", value: studio.snapshot?.features?.currentZone.label ?? "—")
        }
    }

    private func formatted(_ value: Double?, suffix: String = "") -> String {
        guard let value, value.isFinite else { return "—" }
        return String(format: "%.2f%@", value, suffix)
    }

    private func degrees(_ radians: Double?) -> String {
        guard let radians, radians.isFinite else { return "—" }
        return String(format: "%.0f°", radians * 180 / .pi)
    }

    private func point(_ point: NormalizedPoint?) -> String {
        guard let point else { return "—" }
        return String(format: "%.2f, %.2f", point.x, point.y)
    }

    private var candidateDescription: String {
        guard let candidates = studio.snapshot?.candidates, !candidates.isEmpty else { return "None" }
        return candidates.prefix(2).map(\.displayName).joined(separator: ", ")
    }
}

private extension GestureLiveTouchEngineState {
    var displayName: String {
        switch self {
        case .idle: "Idle"
        case .possible: "Possible"
        case .committed: "Committed"
        case .ended: "Ended"
        case .ambiguous: "Ambiguous"
        case .noMatch: "No match"
        case .cancelled: "Cancelled"
        }
    }
}

private extension GesturePrincipalAxis {
    var label: String { rawValue.capitalized }
}

private extension GestureSurfaceZone {
    var label: String {
        rawValue
            .replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
            .capitalized
    }
}
