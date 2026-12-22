import KeyFlowCore
import SwiftUI

/// Window Layouts: shortcuts that move the focused window into place.
struct WindowLayoutsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var recordingLayout: WindowLayout?
    @State private var showsRecommended = false

    private static let placedLayouts = WindowLayout.allCases.filter(\.placesWindow)
    private static let movementLayouts: [WindowLayout] = [.restore, .nextDisplay, .previousDisplay]

    var body: some View {
        SettingsPage("Window Layouts") {
            InlineBanner(
                tone: .info,
                title: "Move the focused window with a shortcut",
                message: "Give a layout keys below, or add KeyFlow's recommended ⌃⌥ shortcuts in one step. "
                    + "Window layouts need Accessibility access."
            ) {
                Button("Add Recommended…") { showsRecommended = true }
            }
            SettingsSection("Layouts") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: KFSpacing.m)], spacing: KFSpacing.m) {
                    ForEach(Self.placedLayouts) { tile(for: $0) }
                }
                .padding(KFSpacing.m)
            }
            SettingsSection("Restore and Displays") {
                ForEach(Self.movementLayouts) { layout in
                    SettingsRow(layout.displayName, detail: detail(for: layout)) { recorder(for: layout) }
                }
            }
            behavior
        }
        .sheet(isPresented: $showsRecommended) {
            RecommendedWindowShortcutsSheet(outcomes: RecommendedWindowShortcuts.outcomes(for: model.mappings)) {
                model.addRecommendedWindowShortcuts()
            }
        }
    }

    private func tile(for layout: WindowLayout) -> some View {
        VStack(alignment: .leading, spacing: KFSpacing.s) {
            WindowLayoutGlyph(layout: layout)
                .frame(height: 54)
            Text(layout.displayName).font(.kfRowTitle.weight(.medium))
            recorder(for: layout)
        }
        .padding(KFSpacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kfCard()
    }

    private func recorder(for layout: WindowLayout) -> some View {
        let shortcut = model.layoutShortcut(for: layout)
        return HStack(spacing: KFSpacing.xs) {
            ShortcutRecorder(
                shortcutLabel: shortcut?.trigger.localizedName ?? "Set Shortcut",
                isRecording: model.isRecording && recordingLayout == layout,
                onRecordingChanged: { value in
                    recordingLayout = value ? layout : nil
                    model.setRecording(value)
                },
                onCapture: { keyCode, modifiers in
                    model.setLayoutShortcut(layout, keyCode: keyCode, modifiers: modifiers)
                }
            )
            if shortcut != nil {
                Button {
                    model.removeLayoutShortcut(layout)
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Remove this shortcut")
                .accessibilityLabel("Remove the \(layout.displayName) shortcut")
            }
        }
    }

    private func detail(for layout: WindowLayout) -> String {
        switch layout {
        case .restore: "Puts the window back where it was before KeyFlow last moved it."
        case .nextDisplay: "Moves the window to the display on the right, keeping its relative place."
        case .previousDisplay: "Moves the window to the display on the left."
        default: ""
        }
    }

    private var behavior: some View {
        let settings = model.applicationPreferences.windowManagement
        return SettingsSection("Behavior", footer: "Full-screen windows and moving between Spaces aren't supported.") {
            SettingsSliderRow(
                title: "Gap between windows",
                value: Binding(
                    get: { Double(settings.gapPoints) },
                    set: {
                        var updated = settings
                        updated.gapPoints = Int($0.rounded())
                        model.setWindowManagement(updated)
                    }
                ),
                range: 0...32,
                step: 1,
                valueLabel: { "\(Int($0)) pt" }
            )
            SettingsPickerRow(
                title: "Repeating a half",
                selection: Binding(
                    get: { settings.repeatBehavior },
                    set: {
                        var updated = settings
                        updated.repeatBehavior = $0
                        model.setWindowManagement(updated)
                    }
                )
            ) {
                ForEach(WindowRepeatBehavior.allCases) { Text($0.displayName).tag($0) }
            }
        }
        .disabled(!model.isConfigurationEditable)
    }
}

/// A small drawing of where a layout puts the window.
struct WindowLayoutGlyph: View {
    let layout: WindowLayout

    var body: some View {
        Canvas { context, size in
            let screen = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            context.stroke(Path(roundedRect: screen, cornerRadius: 4), with: .color(.secondary.opacity(0.5)))
            let visible = LayoutRect(x: 0, y: 0, width: screen.width, height: screen.height)
            let current = LayoutRect(x: 0, y: 0, width: screen.width * 0.5, height: screen.height * 0.6)
            guard let frame = WindowLayoutCalculator.frame(for: layout, visible: visible, gap: 3, current: current)
            else { return }
            let rect = CGRect(x: frame.x + 1, y: frame.y + 1, width: frame.width, height: frame.height)
            context.fill(
                Path(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: 3), with: .color(.accentColor.opacity(0.8)))
        }
        .accessibilityHidden(true)
    }
}

/// Confirms which recommended shortcuts will be added.
struct RecommendedWindowShortcutsSheet: View {
    let outcomes: [(entry: RecommendedWindowShortcuts.Entry, outcome: RecommendedWindowShortcuts.Outcome)]
    let onAdd: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: KFLayout.sectionSpacing) {
                    Text("Recommended Shortcuts").font(.kfCardTitle)
                    Text("Shortcuts whose keys are already used are left alone.")
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                    SettingsSection {
                        ForEach(Array(outcomes.enumerated()), id: \.offset) { _, item in
                            SettingsRow(item.entry.layout.displayName) {
                                HStack(spacing: KFSpacing.s) {
                                    KeyChip(
                                        KeyStroke(keyCode: item.entry.keyCode, modifiers: item.entry.modifiers)
                                            .localizedName)
                                    badge(item.outcome)
                                }
                            }
                        }
                    }
                }
                .padding(KFSpacing.xl)
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add \(addCount) Shortcut\(addCount == 1 ? "" : "s")") {
                    onAdd()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(addCount == 0)
            }
            .padding(KFSpacing.l)
        }
        .frame(minWidth: 460, idealWidth: 500, minHeight: 420, idealHeight: 540)
    }

    private var addCount: Int { outcomes.count { $0.outcome == .willAdd } }

    @ViewBuilder
    private func badge(_ outcome: RecommendedWindowShortcuts.Outcome) -> some View {
        switch outcome {
        case .willAdd: StatusBadge("Will Add", tone: .positive)
        case .alreadySet: StatusBadge("Already Set", tone: .neutral)
        case .conflict: StatusBadge("Keys in Use", tone: .caution)
        }
    }
}
