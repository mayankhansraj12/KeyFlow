import KeyFlowCore

/// Words and symbols for the fixed gesture features on the Gestures page.
enum GestureFeaturePresentation {
    static func systemImage(for feature: GestureFeature) -> String {
        switch feature {
        case .mute: "speaker.slash.fill"
        case .playPause: "playpause.fill"
        case .screenshot: "camera.viewfinder"
        case .customScreenshot: "rectangle.dashed"
        }
    }

    static func detail(for feature: GestureFeature) -> String {
        switch feature {
        case .mute: "Mute or restore the sound."
        case .playPause: "Play or pause the app playing media."
        case .screenshot: "Capture the whole screen."
        case .customScreenshot: "Select an area or a window to capture."
        }
    }

    static let conflictMessage = "This gesture is used by another feature. Choose a different one."

    /// A response delay of zero reads as "None".
    static func responseDelayLabel(milliseconds: Int) -> String {
        milliseconds == 0 ? "None" : "\(milliseconds) ms"
    }

    static func speedLabel(_ multiplier: Double) -> String {
        String(format: "%.2f×", multiplier)
    }
}
