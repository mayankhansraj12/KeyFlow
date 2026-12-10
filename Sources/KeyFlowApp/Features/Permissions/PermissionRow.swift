import SwiftUI

/// A permission with its purpose, whether it is required, and a way to grant it.
struct PermissionRow: View {
    let item: PermissionItem
    let grant: () -> Void

    var body: some View {
        SettingsRow(
            item.title,
            detail: item.purpose,
            systemImage: item.isGranted ? "checkmark.shield.fill" : "exclamationmark.shield"
        ) {
            HStack(spacing: KFSpacing.s) {
                StatusBadge(item.badgeText, tone: item.isOptional ? .neutral : .info)
                if item.isGranted {
                    StatusBadge("Granted", tone: .positive, systemImage: "checkmark")
                } else {
                    Button("Grant Access…", action: grant)
                }
            }
        }
    }
}
