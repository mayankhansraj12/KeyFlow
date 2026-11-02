import KeyFlowCore
import SwiftUI

struct VirtualTrackpadView: View {
    let snapshot: GestureLiveTouchSnapshot?
    let trails: [Int: [NormalizedPoint]]
    let showsTrails: Bool
    let accessibilityDescription: String

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            let surface = Path(roundedRect: rect, cornerRadius: 24)
            context.fill(surface, with: .color(Color(nsColor: .controlBackgroundColor)))
            context.stroke(surface, with: .color(.secondary.opacity(0.3)), lineWidth: 1)
            drawGrid(in: &context, size: size)
            if showsTrails {
                drawTrails(in: &context, size: size)
            }
            drawCentroid(in: &context, size: size)
            drawContacts(in: &context, size: size)
        }
        .aspectRatio(1.62, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    private func drawGrid(in context: inout GraphicsContext, size: CGSize) {
        var path = Path()
        for fraction in [1.0 / 3.0, 2.0 / 3.0] {
            path.move(to: CGPoint(x: size.width * fraction, y: 16))
            path.addLine(to: CGPoint(x: size.width * fraction, y: size.height - 16))
            path.move(to: CGPoint(x: 16, y: size.height * fraction))
            path.addLine(to: CGPoint(x: size.width - 16, y: size.height * fraction))
        }
        context.stroke(path, with: .color(.secondary.opacity(0.1)), lineWidth: 1)
    }

    private func drawTrails(in context: inout GraphicsContext, size: CGSize) {
        for points in trails.values where points.count > 1 {
            var path = Path()
            path.move(to: displayPoint(points[0], size: size))
            for point in points.dropFirst() {
                path.addLine(to: displayPoint(point, size: size))
            }
            context.stroke(
                path,
                with: .color(Color.accentColor.opacity(0.38)),
                style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
            )
        }
    }

    private func drawContacts(in context: inout GraphicsContext, size: CGSize) {
        guard let snapshot else { return }
        for contact in snapshot.contacts {
            let center = displayPoint(contact.position, size: size)
            let diameter = 30 + contact.normalizedSize * 12
            let contactRect = CGRect(
                x: center.x - diameter / 2,
                y: center.y - diameter / 2,
                width: diameter,
                height: diameter
            )
            context.fill(
                Path(ellipseIn: contactRect),
                with: .color(contactColor(ordinal: contact.ordinal).opacity(0.9))
            )
            context.stroke(
                Path(ellipseIn: contactRect.insetBy(dx: -3, dy: -3)),
                with: .color(contactColor(ordinal: contact.ordinal).opacity(0.28)),
                lineWidth: 5
            )
            context.draw(
                Text("\(contact.ordinal)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white),
                at: center
            )
        }
    }

    private func drawCentroid(in context: inout GraphicsContext, size: CGSize) {
        guard let centroid = snapshot?.features?.centroid,
            !(snapshot?.contacts.isEmpty ?? true)
        else { return }
        let center = displayPoint(centroid, size: size)
        var crosshair = Path()
        crosshair.move(to: CGPoint(x: center.x - 12, y: center.y))
        crosshair.addLine(to: CGPoint(x: center.x + 12, y: center.y))
        crosshair.move(to: CGPoint(x: center.x, y: center.y - 12))
        crosshair.addLine(to: CGPoint(x: center.x, y: center.y + 12))
        context.stroke(crosshair, with: .color(.primary.opacity(0.75)), lineWidth: 1.5)
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)),
            with: .color(.primary.opacity(0.85))
        )
    }

    private func contactColor(ordinal: Int) -> Color {
        let palette: [Color] = [.blue, .orange, .green, .purple, .pink]
        return palette[max(ordinal - 1, 0) % palette.count]
    }

    private func displayPoint(_ point: NormalizedPoint, size: CGSize) -> CGPoint {
        GestureSurfaceProjection.displayPoint(point, size: size)
    }
}

enum GestureSurfaceProjection {
    static func displayPoint(_ point: NormalizedPoint, size: CGSize) -> CGPoint {
        let horizontalInset = 24.0
        let verticalInset = 24.0
        return CGPoint(
            x: horizontalInset + point.clamped.x * (size.width - horizontalInset * 2),
            y: verticalInset + (1 - point.clamped.y) * (size.height - verticalInset * 2)
        )
    }
}
