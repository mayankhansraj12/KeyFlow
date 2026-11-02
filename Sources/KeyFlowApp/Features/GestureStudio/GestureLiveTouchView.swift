import Foundation
import KeyFlowCore
import SwiftUI

struct GestureLiveTouchView: View {
    @ObservedObject var studio: GestureStudioModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var controlActiveState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                HStack(alignment: .top, spacing: 18) {
                    trackpadCard
                        .frame(maxWidth: .infinity)
                    metricsCard
                        .frame(width: 250)
                }

                privacyNotice
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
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

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Live Touch")
                    .font(.title2.weight(.semibold))
                Text("See how KeyFlow reads a multi-finger gesture before creating one.")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Label(
                studio.isInspecting ? "Inspecting" : "Unavailable",
                systemImage: studio.isInspecting ? "waveform.path.ecg" : "exclamationmark.triangle"
            )
            .font(.callout.weight(.medium))
            .foregroundStyle(studio.isInspecting ? Color.green : Color.orange)
        }
    }

    private var trackpadCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Virtual Trackpad", systemImage: "rectangle.and.hand.point.up.left")
                    .font(.headline)
                Spacer()
                Text("1–5 contacts")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            VirtualTrackpadView(
                snapshot: studio.snapshot,
                trails: studio.trails,
                showsTrails: !reduceMotion,
                accessibilityDescription: studio.accessibilityDescription
            )

            Text("The surface is normalized; marker spacing does not represent the trackpad's physical size.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Circle()
                    .fill(studio.isInspecting ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(studio.statusMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }

    private var metricsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label("Live Measurements", systemImage: "gauge.with.dots.needle.50percent")
                .font(.headline)
                .padding(.bottom, 14)
            metric("Contacts", value: "\(studio.snapshot?.contacts.count ?? 0)")
            Divider()
            metric("Engine", value: studio.snapshot?.engineState.displayName ?? "Idle")
            Divider()
            metric("Candidates", value: candidateDescription)
            Divider()
            metric("Direction", value: studio.snapshot?.features?.principalAxis.label ?? "—")
            Divider()
            metric("Centroid", value: point(studio.snapshot?.features?.centroid))
            Divider()
            metric("Distance", value: formatted(studio.snapshot?.features?.translation.magnitude))
            Divider()
            metric("Velocity", value: formatted(studio.snapshot?.features?.centroidVelocity.magnitude, suffix: "/s"))
            Divider()
            metric("Spread", value: formatted(studio.snapshot?.features?.spread))
            Divider()
            metric("Scale", value: formatted(studio.snapshot?.features?.scale, suffix: "×"))
            Divider()
            metric("Rotation", value: degrees(studio.snapshot?.features?.rotationRadians))
            Divider()
            metric("Zone", value: studio.snapshot?.features?.currentZone.label ?? "—")
        }
        .padding(18)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
    }

    private var privacyNotice: some View {
        Label {
            Text(
                "Inspection is temporary. KeyFlow does not execute actions, save coordinates, or request Screen Recording here."
            )
        } icon: {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(Color.accentColor)
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }

    private func metric(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.callout.monospacedDigit().weight(.medium))
                .lineLimit(1)
        }
        .padding(.vertical, 11)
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
