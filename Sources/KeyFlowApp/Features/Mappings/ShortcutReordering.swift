import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A shortcut dragged within the Shortcuts list; declared in Info.plist.
    static let keyFlowShortcutRow = UTType(exportedAs: "app.keyflow.desktop.shortcut-row")
}

/// A drag in the Shortcuts list: which shortcut moves and where it would land.
struct ShortcutDragState: Equatable {
    /// The edge of a row a dropped shortcut would land beside.
    struct Target: Equatable {
        let rowID: UUID
        let isBelow: Bool
    }

    private(set) var draggedID: UUID?
    private(set) var target: Target?

    /// Starts a drag. Its payload holds only the identifier and is visible only
    /// to KeyFlow, so no other app accepts it.
    mutating func begin(_ id: UUID) -> NSItemProvider {
        draggedID = id
        target = nil
        let provider = NSItemProvider()
        provider.registerDataRepresentation(for: .keyFlowShortcutRow, visibility: .ownProcess) { completion in
            completion(Data(id.uuidString.utf8), nil)
            return nil
        }
        return provider
    }

    /// The half of the row under the pointer decides the side. A row is never
    /// a target for itself.
    mutating func hover(over rowID: UUID, pointerY: CGFloat, rowHeight: CGFloat) {
        target = rowID == draggedID ? nil : Target(rowID: rowID, isBelow: pointerY > rowHeight / 2)
    }

    /// Leaves a row, unless the next row has already become the target.
    mutating func leave(_ rowID: UUID) {
        if target?.rowID == rowID { target = nil }
    }

    /// Ends the drag and returns the move it asks for, if any.
    mutating func drop() -> (id: UUID, move: ShortcutListMove)? {
        defer { self = ShortcutDragState() }
        guard let draggedID, let target else { return nil }
        return (draggedID, target.isBelow ? .after(target.rowID) : .before(target.rowID))
    }
}

/// The grip at a row's leading edge. It is the only part of a row that starts
/// a drag, so the row's button, switch, and recorder keep their clicks.
struct ShortcutDragHandle: View {
    @Environment(\.colorSchemeContrast) private var contrast
    static let width: CGFloat = 20

    let title: String
    let keys: String?
    let onDrag: () -> NSItemProvider

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.caption)
            .foregroundStyle(contrast == .increased ? .secondary : .tertiary)
            .frame(width: Self.width)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .pointerStyle(.grabIdle)
            .help("Drag to reorder")
            .onDrag(onDrag) { ShortcutDragPreview(title: title, keys: keys) }
            // Keyboard and VoiceOver users have the row's Move commands.
            .accessibilityHidden(true)
    }
}

/// What follows the pointer while a shortcut is dragged. Its width is fixed:
/// otherwise the preview would be squeezed into the size of the grip.
struct ShortcutDragPreview: View {
    static let width: CGFloat = 280

    let title: String
    let keys: String?

    var body: some View {
        HStack(spacing: KFSpacing.m) {
            Text(title).font(.kfRowTitle).lineLimit(1)
            Spacer(minLength: 0)
            if let keys { KeyChip(keys).fixedSize() }
        }
        .padding(.horizontal, KFLayout.rowPaddingH)
        .padding(.vertical, KFLayout.rowPaddingV)
        .frame(width: Self.width)
        .kfCard()
        .background(
            Color(nsColor: .windowBackgroundColor),
            in: RoundedRectangle(cornerRadius: KFRadius.card, style: .continuous)
        )
    }
}

/// Accepts dragged shortcuts on a row and marks where they would land.
struct ShortcutDropModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rowHeight: CGFloat = 0

    let rowID: UUID
    let isEnabled: Bool
    @Binding var drag: ShortcutDragState
    let onMove: (UUID, ShortcutListMove) -> Void

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { rowHeight = $0 }
            .overlay(alignment: .top) { indicator(isBelow: false) }
            .overlay(alignment: .bottom) { indicator(isBelow: true) }
            .onDrop(
                of: [.keyFlowShortcutRow],
                delegate: ShortcutDropDelegate(
                    rowID: rowID, rowHeight: rowHeight, isEnabled: isEnabled, drag: $drag, onMove: onMove)
            )
    }

    private func indicator(isBelow: Bool) -> some View {
        let isShown = drag.target == ShortcutDragState.Target(rowID: rowID, isBelow: isBelow)
        return Capsule()
            .fill(Color.accentColor)
            .frame(height: 3)
            .padding(.horizontal, KFSpacing.xs)
            .opacity(isShown ? 1 : 0)
            .animation(KFMotion.animation(reduceMotion: reduceMotion), value: isShown)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct ShortcutDropDelegate: DropDelegate {
    let rowID: UUID
    let rowHeight: CGFloat
    let isEnabled: Bool
    @Binding var drag: ShortcutDragState
    let onMove: (UUID, ShortcutListMove) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        isEnabled && info.hasItemsConforming(to: [.keyFlowShortcutRow])
    }

    func dropEntered(info: DropInfo) {
        drag.hover(over: rowID, pointerY: info.location.y, rowHeight: rowHeight)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        drag.hover(over: rowID, pointerY: info.location.y, rowHeight: rowHeight)
        return DropProposal(operation: .move)
    }

    func dropExited(info _: DropInfo) {
        drag.leave(rowID)
    }

    func performDrop(info: DropInfo) -> Bool {
        drag.hover(over: rowID, pointerY: info.location.y, rowHeight: rowHeight)
        guard let drop = drag.drop() else { return false }
        onMove(drop.id, drop.move)
        return true
    }
}
