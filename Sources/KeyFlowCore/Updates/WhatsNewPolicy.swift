/// Decides whether the release notes of the running build are news to the
/// person using it.
public enum WhatsNewPolicy {
    /// - Parameters:
    ///   - previousBuild: The build recorded by the last launch, or nil when no
    ///     launch recorded one: a new installation, or an upgrade from a
    ///     version that didn't record it yet.
    ///   - currentBuild: The running build; betas of one version each have
    ///     their own, higher build.
    ///   - unseenBuild: The build whose notes were offered but not seen yet.
    ///   - isNewInstallation: Whether the welcome guide introduces KeyFlow
    ///     instead, in which case nothing counts as an update.
    public static func showsNotes(
        previousBuild: Int?,
        currentBuild: Int,
        unseenBuild: Int?,
        isNewInstallation: Bool
    ) -> Bool {
        guard currentBuild > 0, !isNewInstallation else { return false }
        guard let previousBuild else { return true }
        // An older build never matches: unseen notes belong to the newer one.
        return currentBuild > previousBuild || currentBuild == unseenBuild
    }
}
