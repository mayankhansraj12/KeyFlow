import AppKit
import KeyFlowCore
import SwiftUI

/// The Software Update window: what was found, its release notes, and the
/// actions that apply right now.
struct SoftwareUpdatePromptView: View {
    @ObservedObject var updates: SoftwareUpdateController
    let close: () -> Void

    private var presentation: SoftwareUpdatePresentation {
        SoftwareUpdatePresentation(state: updates.state, installedVersion: updates.configuration.version)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(presentation.title)
                        .font(.title3.weight(.semibold))
                    Text(presentation.message)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            progress
            if let notes = SoftwareUpdatePresentation.releaseNotes(for: updates.state) {
                ScrollView {
                    Text(notes)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(minHeight: 140, maxHeight: 260)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                leadingActions
                Spacer()
                trailingActions
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    @ViewBuilder
    private var progress: some View {
        switch updates.state {
        case .checking, .installing:
            ProgressView().progressViewStyle(.linear)
        case let .downloading(_, fraction):
            ProgressView(value: fraction).progressViewStyle(.linear)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var leadingActions: some View {
        switch updates.state {
        case .available, .readyToInstall:
            Button("Skip This Version") {
                updates.skipThisVersion()
                close()
            }
        case .failed:
            if let url = releasePageURL {
                Link("Open Releases on GitHub", destination: url)
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var trailingActions: some View {
        switch updates.state {
        case .available, .readyToInstall:
            Button("Remind Me Later", action: close)
            Button("Install and Relaunch") { updates.installUpdate() }
                .keyboardShortcut(.defaultAction)
        case .downloading:
            Button("Cancel") { updates.cancelDownload() }
        case .installing, .checking:
            Button("Hide", action: close)
        case .installed:
            Button("Later", action: close)
            Button("Relaunch Now") { updates.relaunchNow() }
                .keyboardShortcut(.defaultAction)
        case .idle, .upToDate, .unavailable, .requiresNewerSystem, .failed:
            Button("OK", action: close)
                .keyboardShortcut(.defaultAction)
        }
    }

    private var releasePageURL: URL? {
        URL(string: "https://github.com/mayankhansraj12/KeyFlow/releases/latest")
    }
}
