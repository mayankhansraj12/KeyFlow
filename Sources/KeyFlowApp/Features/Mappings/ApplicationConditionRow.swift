import KeyFlowCore
import SwiftUI

/// Where a shortcut works: everywhere, only in some apps, or everywhere except
/// some apps.
struct ApplicationConditionRow: View {
    enum Scope: Hashable {
        case everywhere
        case onlyIn
        case exceptIn
    }

    let condition: ApplicationCondition?
    let onChange: (ApplicationCondition?) -> Void

    var body: some View {
        SettingsRow("Works in", detail: detail) {
            Picker("Works in", selection: scopeBinding) {
                Text("Every App").tag(Scope.everywhere)
                Text("Only These Apps").tag(Scope.onlyIn)
                Text("All Apps Except").tag(Scope.exceptIn)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: KFLayout.menuControlWidth, alignment: .trailing)
        }
        if let condition {
            ApplicationChipList(
                bundleIdentifiers: condition.bundleIdentifiers,
                onAdd: { identifier in
                    guard
                        !condition.bundleIdentifiers.contains(where: {
                            $0.caseInsensitiveCompare(identifier) == .orderedSame
                        })
                    else { return }
                    var updated = condition
                    updated.bundleIdentifiers.append(identifier)
                    onChange(updated)
                },
                onRemove: { identifier in
                    var updated = condition
                    updated.bundleIdentifiers.removeAll { $0 == identifier }
                    onChange(updated)
                }
            )
        }
    }

    private var detail: String {
        switch condition?.mode {
        case nil: "The shortcut works whichever app is in front."
        case .onlyIn?: "Only while one of these apps is in front. It takes priority over the same keys elsewhere."
        case .exceptIn?: "Everywhere except while one of these apps is in front."
        }
    }

    private var scopeBinding: Binding<Scope> {
        Binding(
            get: {
                switch condition?.mode {
                case nil: .everywhere
                case .onlyIn?: .onlyIn
                case .exceptIn?: .exceptIn
                }
            },
            set: { scope in
                let identifiers = condition?.bundleIdentifiers ?? []
                switch scope {
                case .everywhere: onChange(nil)
                case .onlyIn: onChange(ApplicationCondition(mode: .onlyIn, bundleIdentifiers: identifiers))
                case .exceptIn: onChange(ApplicationCondition(mode: .exceptIn, bundleIdentifiers: identifiers))
                }
            }
        )
    }
}

/// Apps as removable chips, with a button to add another.
struct ApplicationChipList: View {
    let bundleIdentifiers: [String]
    let onAdd: (String) -> Void
    let onRemove: (String) -> Void

    var body: some View {
        SettingsRow("Apps", detail: bundleIdentifiers.isEmpty ? "Add at least one app." : nil) {
            HStack(spacing: KFSpacing.s) {
                ForEach(bundleIdentifiers, id: \.self) { identifier in
                    chip(identifier)
                }
                Button("Add App…") {
                    if let value = ActionArgumentRow.chooseApplication(), !value.hasPrefix("/") {
                        onAdd(value)
                    }
                }
            }
        }
    }

    private func chip(_ identifier: String) -> some View {
        let selection = ApplicationSelectionCache.shared.selection(for: identifier)
        return HStack(spacing: KFSpacing.xxs) {
            ApplicationIconView(selection: selection, size: 16)
            Text(selection?.name ?? identifier).font(.kfRowDetail).lineLimit(1)
            Button {
                onRemove(identifier)
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(selection?.name ?? identifier)")
        }
        .padding(.horizontal, KFSpacing.s)
        .padding(.vertical, KFSpacing.xxs)
        .kfCard()
    }
}

/// Short labels for where a shortcut works, for list rows.
@MainActor
enum ApplicationConditionPresentation {
    static func label(for condition: ApplicationCondition?) -> String? {
        guard let condition, let first = condition.bundleIdentifiers.first else { return nil }
        let name = applicationName(for: first)
        let extra = condition.bundleIdentifiers.count - 1
        let apps = extra > 0 ? "\(name) +\(extra)" : name
        return condition.mode == .onlyIn ? "Only in \(apps)" : "Not in \(apps)"
    }

    /// An app's name, or its bundle identifier when it isn't installed.
    static func applicationName(for bundleIdentifier: String) -> String {
        ApplicationSelectionCache.shared.selection(for: bundleIdentifier)?.name ?? bundleIdentifier
    }
}
