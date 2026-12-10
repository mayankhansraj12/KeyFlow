import KeyFlowCore
import SwiftUI

struct GestureLibraryView: View {
    @ObservedObject var library: GestureLibraryModel
    let onCreate: () -> Void
    let onTest: (UUID) -> Void
    let onReteach: (CustomGestureDefinition) -> Void
    @State private var pendingDeletion: CustomGestureDefinition?

    // A SwiftUI split, not HSplitView: HSplitView hosts each pane in its own
    // AppKit hosting view, whose text field and pop-up button enqueue state
    // updates outside any SwiftUI update when rendered offscreen.
    var body: some View {
        HStack(spacing: 0) {
            list
                .frame(width: KFLayout.libraryListWidth)
            Divider()
            detail
                .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { library.reload() }
        .toolbar { toolbar }
        .confirmationDialog(
            "Delete \(pendingDeletion?.displayName ?? "Gesture")?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { definition in
            Button("Delete", role: .destructive) {
                Task { await library.delete(id: definition.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(
                "The gesture stops working right away. To get it back you would need to restore a configuration backup."
            )
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button(action: onCreate) {
                Label("New Gesture", systemImage: "plus")
            }
            .help("Teach KeyFlow a new gesture")
            Button {
                if let id = library.selectedDefinition?.id { onTest(id) }
            } label: {
                Label("Test in Test Lab", systemImage: "testtube.2")
            }
            .help("Test the selected gesture in Test Lab")
            .disabled(library.selectedDefinition?.canOpenInTestLab != true)
            Button {
                if let id = library.selectedDefinition?.id { Task { await library.duplicate(id: id) } }
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            .help("Duplicate the selected gesture")
            .disabled(library.selectedDefinition == nil || library.isSaving)
            Button {
                pendingDeletion = library.selectedDefinition
            } label: {
                Label("Delete…", systemImage: "trash")
            }
            .help("Delete the selected gesture")
            .disabled(library.selectedDefinition == nil || library.isSaving)
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            if library.definitions.isEmpty {
                ContentUnavailableView {
                    Label("No Custom Gestures", systemImage: "hand.draw")
                } description: {
                    Text("Teach KeyFlow a gesture and it appears here once it passes its tests.")
                } actions: {
                    Button("New Gesture", action: onCreate)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(library.definitions, selection: $library.selectedDefinitionID) { definition in
                    GestureLibraryRow(definition: definition, status: library.runtimeStatus(for: definition))
                        .tag(definition.id)
                }
                .listStyle(.inset)
            }
            Divider()
            Text("\(library.definitions.count) of \(CompiledGestureSnapshot.maximumGestureCount) gestures")
                .font(.kfRowDetail)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, KFSpacing.m)
                .padding(.vertical, KFSpacing.s)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let definition = library.selectedDefinition {
            GestureDefinitionInspector(
                definition: definition,
                library: library,
                onTest: onTest,
                onReteach: onReteach
            )
            .id(definition.id.uuidString + "-\(definition.revision)")
        } else {
            ContentUnavailableView {
                Label("Select a Gesture", systemImage: "sidebar.left")
            } description: {
                Text("Choose a gesture to review its action, recognition, and status.")
            }
        }
    }
}

private struct GestureLibraryRow: View {
    let definition: CustomGestureDefinition
    let status: GestureRuntimeStatus

    var body: some View {
        HStack(spacing: KFSpacing.s) {
            Image(systemName: definition.gestureSymbolName)
                .font(.title3)
                .foregroundStyle(definition.isEnabled ? Color.accentColor : Color.secondary)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: KFSpacing.xxs) {
                Text(definition.displayName)
                    .font(.kfRowTitle.weight(.medium))
                    .lineLimit(1)
                Text(definition.librarySummary)
                    .font(.kfRowDetail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: KFSpacing.xs)
            StatusBadge(status.badgeText(for: definition), tone: status.tone)
        }
        .contentShape(Rectangle())
        .padding(.vertical, KFSpacing.xxs)
    }
}
