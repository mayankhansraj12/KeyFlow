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
        VStack(alignment: .leading, spacing: KFSpacing.l) {
            HStack(alignment: .top, spacing: KFSpacing.l) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: KFSpacing.xs) {
                    Text(presentation.title).font(.kfHero)
                    if !isFailed {
                        Text(presentation.message)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if case let .failed(reason) = updates.state {
                InlineBanner(tone: .critical, title: "The update was not installed", message: reason)
            }
            progress
            if let notes = SoftwareUpdatePresentation.releaseNotes(for: updates.state) {
                VStack(alignment: .leading, spacing: KFSpacing.s) {
                    Text("What's New").font(.kfSectionHeader)
                    ScrollView {
                        Text(notes)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(KFSpacing.m)
                    }
                    .frame(minHeight: 140, maxHeight: 260)
                    .kfCard()
                }
            }
            HStack {
                leadingActions
                Spacer()
                trailingActions
            }
        }
        .padding(KFSpacing.xl)
        .frame(width: 520)
    }

    private var isFailed: Bool {
        if case .failed = updates.state { return true }
        return false
    }

    @ViewBuilder
    private var progress: some View {
        switch updates.state {
        case .checking, .installing:
            ProgressView(presentation.title).progressViewStyle(.linear)
        case let .downloading(_, fraction):
            ProgressView(value: fraction) {
                Text("Downloading")
            } currentValueLabel: {
                Text("\(Int((fraction * 100).rounded()))%").monospacedDigit()
            }
            .progressViewStyle(.linear)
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
