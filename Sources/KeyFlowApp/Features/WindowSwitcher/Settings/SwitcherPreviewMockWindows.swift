import SwiftUI

/// Stand-in windows drawn inside the switcher preview.
enum MockWindowKind {
    case notes
    case browser
    case editor

    var title: String {
        switch self {
        case .notes: "Notes"
        case .browser: "Browser"
        case .editor: "Editor"
        }
    }

    var symbol: String {
        switch self {
        case .notes: "note.text"
        case .browser: "safari.fill"
        case .editor: "chevron.left.forwardslash.chevron.right"
        }
    }

    var tint: Color {
        switch self {
        case .notes: .orange
        case .browser: .blue
        case .editor: .indigo
        }
    }
}

struct MockWindowContent: View {
    let kind: MockWindowKind

    var body: some View {
        GeometryReader { proxy in
            switch kind {
            case .notes:
                notesWindow(size: proxy.size)
            case .browser:
                browserWindow(size: proxy.size)
            case .editor:
                editorWindow(size: proxy.size)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }

    private func notesWindow(size: CGSize) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: max(2, size.height * 0.05)) {
                mockLine(width: 0.65, color: .orange.opacity(0.65))
                mockLine(width: 0.8)
                mockLine(width: 0.56)
                Spacer()
            }
            .padding(size.width * 0.045)
            .frame(width: size.width * 0.3)
            .background(Color.orange.opacity(0.13))

            VStack(alignment: .leading, spacing: max(2, size.height * 0.065)) {
                mockLine(width: 0.48, color: .primary.opacity(0.55), height: 5)
                mockLine(width: 0.94)
                mockLine(width: 0.82)
                mockLine(width: 0.9)
                mockLine(width: 0.62)
                Spacer()
            }
            .padding(size.width * 0.055)
        }
    }

    private func browserWindow(size: CGSize) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Circle().fill(.red.opacity(0.7)).frame(width: 4, height: 4)
                Circle().fill(.yellow.opacity(0.7)).frame(width: 4, height: 4)
                Circle().fill(.green.opacity(0.7)).frame(width: 4, height: 4)
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                    .frame(maxWidth: .infinity, maxHeight: 9)
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 7)
            .frame(height: max(16, size.height * 0.19))
            .background(Color.primary.opacity(0.06))

            HStack(alignment: .top, spacing: size.width * 0.04) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.blue.opacity(0.65))
                    .frame(width: size.width * 0.36)
                VStack(alignment: .leading, spacing: max(2, size.height * 0.06)) {
                    mockLine(width: 0.72, color: .blue.opacity(0.65), height: 5)
                    mockLine(width: 0.95)
                    mockLine(width: 0.78)
                    mockLine(width: 0.88)
                }
            }
            .padding(size.width * 0.06)
        }
    }

    private func editorWindow(size: CGSize) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: max(3, size.height * 0.055)) {
                ForEach(0..<5, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(index == 1 ? Color.indigo.opacity(0.75) : Color.primary.opacity(0.14))
                        .frame(width: size.width * 0.12, height: 3)
                }
                Spacer()
            }
            .padding(.top, size.height * 0.1)
            .frame(width: size.width * 0.22)
            .background(Color.primary.opacity(0.06))

            VStack(alignment: .leading, spacing: max(2, size.height * 0.05)) {
                mockLine(width: 0.58, color: .purple.opacity(0.75))
                mockLine(width: 0.86, color: .blue.opacity(0.65))
                mockLine(width: 0.68)
                mockLine(width: 0.78, color: .green.opacity(0.6))
                mockLine(width: 0.52)
                Spacer()
            }
            .padding(size.width * 0.055)
        }
    }

    private func mockLine(
        width: CGFloat,
        color: Color = .secondary.opacity(0.32),
        height: CGFloat = 3
    ) -> some View {
        GeometryReader { proxy in
            Capsule()
                .fill(color)
                .frame(width: proxy.size.width * width, height: height)
        }
        .frame(height: height)
    }
}
