import KeyFlowCore
import SwiftUI

/// One shortcut in the list: what it does, its keys, status, and switch,
/// expanding in place into its editor. Only the expanded row contains a recorder.
struct ShortcutListRow: View {
    let mapping: Mapping
    let application: ApplicationSelection?
    let hasConflict: Bool
    let isExpanded: Bool
    let onToggleExpanded: () -> Void
    let isEnabled: Binding<Bool>
    /// Starts dragging the row to another place; without it there is no grip.
    var onDrag: (() -> NSItemProvider)?
    /// The moves offered to VoiceOver as actions of the row.
    var availableMoves: [ShortcutListMove] = []
    var onMove: (ShortcutListMove) -> Void = { _ in }

    /// Lines text under the row up with its title.
    private static let detailInset = ShortcutDragHandle.width + 28 + KFSpacing.m

    private var status: ShortcutStatus {
        ShortcutPresentation.status(for: mapping, hasConflict: hasConflict)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summary
            if let message = status.message, !isExpanded {
                Label(message, systemImage: status.tone == .caution ? status.tone.symbol : "info.circle")
                    .font(.kfRowDetail)
                    .foregroundStyle(status.tone == .caution ? Color.orange : Color.secondary)
                    .padding(.trailing, KFLayout.rowPaddingH)
                    .padding(.bottom, KFLayout.rowPaddingV)
                    .padding(.leading, Self.detailInset)
            }
            if isExpanded {
                ShortcutEditorRows(mapping: mapping, hasConflict: hasConflict)
                    .padding(.leading, Self.detailInset - KFLayout.rowPaddingH)
                    .transition(.opacity)
            }
        }
    }

    private var summary: some View {
        HStack(spacing: KFSpacing.m) {
            Button(action: onToggleExpanded) {
                HStack(spacing: KFSpacing.m) {
                    icon
                    VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                        Text(actionSummary.title)
                            .font(.kfRowTitle)
                            .foregroundStyle(actionSummary.isIncomplete ? Color.secondary : Color.primary)
                            .lineLimit(1)
                        HStack(spacing: KFSpacing.xs) {
                            StatusBadge(status.badgeText, tone: status.tone)
                            if let apps = ApplicationConditionPresentation.label(for: mapping.applicationCondition) {
                                StatusBadge(apps, tone: .info)
                            }
                        }
                    }
                    Spacer(minLength: KFSpacing.m)
                    if let keys = ShortcutPresentation.shortcutText(for: mapping) {
                        KeyChip(keys)
                    } else {
                        KeyChip("", isPlaceholder: true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilitySummary)
            .accessibilityHint(isExpanded ? "Collapses the shortcut editor" : "Expands the shortcut editor")
            .accessibilityActions {
                ForEach(availableMoves, id: \.self) { move in
                    Button(move.title) { onMove(move) }
                }
            }

            Toggle("Turn on \(actionSummary.title)", isOn: isEnabled)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            Button(action: onToggleExpanded) {
                Image(systemName: "chevron.down")
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "Hide details" : "Show details")
            .accessibilityLabel(isExpanded ? "Hide details" : "Show details")
        }
        .padding(.leading, ShortcutDragHandle.width)
        .padding(.trailing, KFLayout.rowPaddingH)
        .padding(.vertical, KFLayout.rowPaddingV)
        .frame(minHeight: KFLayout.rowMinHeight + 8)
        .overlay(alignment: .leading) {
            if let onDrag {
                ShortcutDragHandle(
                    title: actionSummary.title, keys: ShortcutPresentation.shortcutText(for: mapping), onDrag: onDrag)
            }
        }
    }

    private var actionSummary: ActionPresentation.Summary {
        ActionPresentation.summary(for: mapping.action)
    }

    @ViewBuilder
    private var icon: some View {
        if mapping.action.kind == .launchApplication {
            ApplicationIconView(selection: application, size: 28)
        } else {
            IconTile(
                systemImage: actionSummary.symbolName, size: .small, tone: actionSummary.isIncomplete ? .neutral : .info
            )
            .frame(width: 28, height: 28)
        }
    }

    private var accessibilitySummary: String {
        let keys = ShortcutPresentation.shortcutText(for: mapping) ?? "no shortcut"
        return "\(actionSummary.title), \(keys), \(status.badgeText)"
    }
}
