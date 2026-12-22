import AppKit
import SwiftUI

extension EnvironmentValues {
    /// The What's New controller, absent in previews and render tests, where
    /// its banner and buttons draw nothing.
    @Entry var whatsNew: WhatsNewController?
}

/// The What's New window: the running version's release notes.
struct WhatsNewView: View {
    static let size = CGSize(width: 520, height: 480)

    let version: String
    let notes: ReleaseNotesDocument
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KFSpacing.l) {
            HStack(spacing: KFSpacing.l) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .accessibilityHidden(true)
                Text("What's New in KeyFlow \(version)")
                    .font(.kfHero)
                    .accessibilityAddTraits(.isHeader)
            }
            ScrollView {
                ReleaseNotesView(notes: notes)
                    .padding(KFSpacing.l)
            }
            .kfCard()
            HStack {
                Spacer()
                Button("Done", action: close)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(KFSpacing.xl)
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

/// Release notes laid out as headings, paragraphs, and bullets.
struct ReleaseNotesView: View {
    let notes: ReleaseNotesDocument

    var body: some View {
        VStack(alignment: .leading, spacing: KFSpacing.s) {
            ForEach(Array(notes.blocks.enumerated()), id: \.offset) { index, block in
                switch block {
                case let .heading(title):
                    Text(ReleaseNotesDocument.inlineText(title))
                        .font(.kfSectionHeader)
                        .padding(.top, index == 0 ? 0 : KFSpacing.s)
                        .accessibilityAddTraits(.isHeader)
                case let .paragraph(text):
                    bodyText(text)
                case let .bullet(text):
                    HStack(alignment: .firstTextBaseline, spacing: KFSpacing.s) {
                        Text("•")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        bodyText(text)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bodyText(_ markdown: String) -> some View {
        Text(ReleaseNotesDocument.inlineText(markdown))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The Overview notice after an update, until the notes are opened or it is
/// dismissed.
struct WhatsNewBanner: View {
    @ObservedObject var controller: WhatsNewController

    var body: some View {
        if controller.isUnseen {
            InlineBanner(
                tone: .positive,
                title: "Updated to KeyFlow \(controller.version)",
                message: "See what's new in this version."
            ) {
                Button("What's New") { controller.show() }
                Button("Dismiss") { controller.markSeen() }
            }
        }
    }
}

/// The menu-bar item shown until the notes are seen.
struct WhatsNewMenuItem: View {
    @ObservedObject var controller: WhatsNewController

    var body: some View {
        if let title = controller.menuItemTitle {
            Button(title) { controller.show() }
        }
    }
}
