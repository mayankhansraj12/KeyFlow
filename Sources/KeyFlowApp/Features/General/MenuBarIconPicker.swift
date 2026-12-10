import KeyFlowCore
import SwiftUI

/// Chooses the monochrome menu-bar icon.
struct MenuBarIconPicker: View {
    let selection: MenuBarIconStyle
    let select: (MenuBarIconStyle) -> Void

    var body: some View {
        HStack(spacing: KFSpacing.s) {
            ForEach(MenuBarIconStyle.selectableCases) { style in
                Button {
                    select(style)
                } label: {
                    VStack(spacing: KFSpacing.xs) {
                        Image(systemName: style.systemSymbolName)
                            .font(.title3)
                            .symbolRenderingMode(.monochrome)
                            .frame(height: 24)
                        Text(style.displayName).font(.kfRowDetail).lineLimit(1)
                    }
                    .frame(minWidth: 56)
                }
                .buttonStyle(KFSelectableTileStyle(isSelected: style == selection))
                .help("Use the \(style.displayName) menu-bar icon")
                .accessibilityLabel("\(style.displayName) menu-bar icon")
            }
        }
    }
}
