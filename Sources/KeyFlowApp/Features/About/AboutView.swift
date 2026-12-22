import AppKit
import SwiftUI

/// About: version, license, links, and diagnostics.
struct AboutView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var updates: SoftwareUpdateController
    @Environment(\.whatsNew) private var whatsNew
    var showWelcomeGuide: (() -> Void)?

    var body: some View {
        SettingsPage("About") {
            HStack(spacing: KFSpacing.l) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 72, height: 72)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: KFSpacing.xs) {
                    Text("KeyFlow").font(.kfHero)
                    Text("Version \(updates.configuration.version) (\(updates.configuration.build))")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Text("Keyboard shortcuts, trackpad gestures, and fluid window switching for macOS.")
                        .font(.kfRowDetail)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(KFSpacing.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .kfCard()
            SettingsSection("Help") {
                if let whatsNew, whatsNew.notes != nil {
                    SettingsNavigationRow(title: "What's New", systemImage: "newspaper") { whatsNew.show() }
                }
                if let support = KeyFlowExternalLinks.supportURL {
                    link("Support", systemImage: "questionmark.circle", url: support)
                }
                if let privacy = KeyFlowExternalLinks.privacyPolicyURL {
                    link("Privacy Policy", systemImage: "hand.raised", url: privacy)
                }
                if let repository = URL(string: "https://github.com/mayankhansraj12/KeyFlow") {
                    link(
                        "Source Code on GitHub", systemImage: "chevron.left.forwardslash.chevron.right", url: repository
                    )
                }
                if let showWelcomeGuide {
                    SettingsNavigationRow(
                        title: "Show Welcome Guide", systemImage: "sparkles", action: showWelcomeGuide)
                }
            }
            SettingsSection("Legal") {
                resource("License", systemImage: "doc.text", file: "License")
                resource("Third-Party Notices", systemImage: "doc.on.doc", file: "ThirdPartyNotices")
            }
            SettingsSection(
                "Diagnostics",
                footer: "The report includes versions, counts, and status only. It never includes shortcut names, "
                    + "typed text, action values, or touch data."
            ) {
                SettingsRow("Diagnostics report", detail: "Save a privacy-redacted report to attach to a bug report.") {
                    Button("Export Diagnostics…") { model.exportDiagnostics() }
                }
            }
        }
    }

    private func link(_ title: String, systemImage: String, url: URL) -> some View {
        SettingsNavigationRow(title: title, systemImage: systemImage) { NSWorkspace.shared.open(url) }
    }

    @ViewBuilder
    private func resource(_ title: String, systemImage: String, file: String) -> some View {
        if let url = Bundle.main.url(forResource: file, withExtension: "txt") {
            SettingsNavigationRow(title: title, systemImage: systemImage) { NSWorkspace.shared.open(url) }
        } else {
            SettingsRow(title, detail: "Included with the packaged app.", systemImage: systemImage)
        }
    }
}
