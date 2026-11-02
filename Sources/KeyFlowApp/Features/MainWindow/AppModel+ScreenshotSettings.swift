import Foundation

extension AppModel {
    var screenshotStorageStatusDescription: String {
        ScreenshotCopyStatus.describe(
            storage: gestureSettings.screenshotStorage,
            system: SystemScreenshotSettings.current(),
            screenRecordingGranted: screenRecordingGranted
        )
    }
}
