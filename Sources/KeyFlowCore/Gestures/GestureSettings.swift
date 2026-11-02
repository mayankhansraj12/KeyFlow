import Foundation

public enum VerticalGestureTrigger: String, Codable, CaseIterable, Identifiable, Sendable {
    case threeFinger
    case fourFinger
    case fiveFinger

    public var id: String { rawValue }

    public static let volumeAdjustmentCases: [VerticalGestureTrigger] = [.fourFinger, .fiveFinger]

    public var isAvailableForVolumeAdjustment: Bool { self != .threeFinger }

    public var displayName: String {
        switch self {
        case .threeFinger: "Three-Finger Swipe Up / Down"
        case .fourFinger: "Four-Finger Swipe Up / Down"
        case .fiveFinger: "Five-Finger Swipe Up / Down"
        }
    }

    public var upTrigger: TriggerKind {
        switch self {
        case .threeFinger: .threeFingerSwipeUp
        case .fourFinger: .fourFingerSwipeUp
        case .fiveFinger: .fiveFingerSwipeUp
        }
    }

    public var downTrigger: TriggerKind {
        switch self {
        case .threeFinger: .threeFingerSwipeDown
        case .fourFinger: .fourFingerSwipeDown
        case .fiveFinger: .fiveFingerSwipeDown
        }
    }
}

public enum SoundBarPercentageAlignment: String, Codable, CaseIterable, Identifiable, Sendable {
    case left
    case center
    case right

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .left: "Left"
        case .center: "Center"
        case .right: "Right"
        }
    }
}

public struct VolumeAdjustmentPreferences: Codable, Equatable, Sendable {
    public static let allowedResponseMilliseconds = [0, 10, 20, 50, 100, 150, 200, 300, 400, 500]
    public static let allowedStepPercentages = [1, 2, 5]

    public var speedMultiplier: Double
    public var responseMilliseconds: Int
    public var stepPercentage: Int
    public var hudAppearance: OverlayAppearancePreferences
    public var percentageAlignment: SoundBarPercentageAlignment

    public init(
        speedMultiplier: Double = 1.25,
        responseMilliseconds: Int = 0,
        stepPercentage: Int = 2,
        hudAppearance: OverlayAppearancePreferences = .default,
        percentageAlignment: SoundBarPercentageAlignment = .left
    ) {
        self.speedMultiplier = min(max(speedMultiplier, 0.5), 2.5)
        self.responseMilliseconds = Self.closestAllowedResponse(to: responseMilliseconds)
        self.stepPercentage = Self.allowedStepPercentages.contains(stepPercentage) ? stepPercentage : 2
        self.hudAppearance = hudAppearance
        self.percentageAlignment = percentageAlignment
    }

    public static let `default` = VolumeAdjustmentPreferences()

    public var movementPerStep: Double {
        0.003125 / speedMultiplier
    }

    private enum CodingKeys: String, CodingKey {
        case speedMultiplier
        case responseMilliseconds
        case stepPercentage
        case hudAppearance
        case percentageAlignment
    }

    public init(from decoder: any Decoder) throws {
        let defaults = Self.default
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            speedMultiplier: try container.decodeIfPresent(Double.self, forKey: .speedMultiplier)
                ?? defaults.speedMultiplier,
            responseMilliseconds: try container.decodeIfPresent(Int.self, forKey: .responseMilliseconds)
                ?? defaults.responseMilliseconds,
            stepPercentage: try container.decodeIfPresent(Int.self, forKey: .stepPercentage)
                ?? defaults.stepPercentage,
            hudAppearance: try container.decodeIfPresent(OverlayAppearancePreferences.self, forKey: .hudAppearance)
                ?? defaults.hudAppearance,
            percentageAlignment: try container.decodeIfPresent(
                SoundBarPercentageAlignment.self,
                forKey: .percentageAlignment
            ) ?? defaults.percentageAlignment
        )
    }

    private static func closestAllowedResponse(to value: Int) -> Int {
        allowedResponseMilliseconds.min(by: { abs($0 - value) < abs($1 - value) }) ?? 0
    }
}

public enum DiscreteGestureTrigger: String, Codable, CaseIterable, Identifiable, Sendable {
    case threeFingerTap
    case threeFingerClick
    case fourFingerTap
    case fourFingerClick
    case fiveFingerTap
    case fiveFingerClick

    public var id: String { rawValue }

    public var displayName: String { triggerKind.displayName }

    public var triggerKind: TriggerKind {
        switch self {
        case .threeFingerTap: .threeFingerTap
        case .threeFingerClick: .threeFingerClick
        case .fourFingerTap: .fourFingerTap
        case .fourFingerClick: .fourFingerClick
        case .fiveFingerTap: .fiveFingerTap
        case .fiveFingerClick: .fiveFingerClick
        }
    }
}

public struct GestureFeatureSetting<Trigger: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var trigger: Trigger

    public init(isEnabled: Bool = false, trigger: Trigger) {
        self.isEnabled = isEnabled
        self.trigger = trigger
    }
}

public enum ScreenshotStorageMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case systemDefault
    case customFolder

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .systemDefault: "Default Folder"
        case .customFolder: "Custom Folder"
        }
    }
}

public struct ScreenshotStorageSettings: Codable, Equatable, Sendable {
    public var saveAdditionalCopy: Bool
    public var mode: ScreenshotStorageMode
    public var customFolderPath: String?

    public init(
        saveAdditionalCopy: Bool = false,
        mode: ScreenshotStorageMode = .systemDefault,
        customFolderPath: String? = nil
    ) {
        self.saveAdditionalCopy = saveAdditionalCopy
        self.mode = mode
        self.customFolderPath = customFolderPath
    }

    public static let `default` = ScreenshotStorageSettings()

    private enum CodingKeys: String, CodingKey {
        case saveAdditionalCopy
        case mode
        case customFolderPath
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        saveAdditionalCopy = try container.decodeIfPresent(Bool.self, forKey: .saveAdditionalCopy) ?? false
        mode = try container.decodeIfPresent(ScreenshotStorageMode.self, forKey: .mode) ?? .systemDefault
        customFolderPath = try container.decodeIfPresent(String.self, forKey: .customFolderPath)
    }
}

public enum GestureFeature: String, CaseIterable, Identifiable, Sendable {
    case mute
    case playPause
    case screenshot
    case customScreenshot

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .mute: "Mute / Unmute"
        case .playPause: "Play / Pause"
        case .screenshot: "Screenshot"
        case .customScreenshot: "Custom Screenshot"
        }
    }
}

public struct GestureSettings: Codable, Equatable, Sendable {
    public var volumeAdjustment: GestureFeatureSetting<VerticalGestureTrigger>
    public var volumePreferences: VolumeAdjustmentPreferences
    public var mute: GestureFeatureSetting<DiscreteGestureTrigger>
    public var playPause: GestureFeatureSetting<DiscreteGestureTrigger>
    public var screenshot: GestureFeatureSetting<DiscreteGestureTrigger>
    public var customScreenshot: GestureFeatureSetting<DiscreteGestureTrigger>
    public var screenshotStorage: ScreenshotStorageSettings
    public var interactiveWindowSwitcherEnabled: Bool
    public var calibrationProfile: GestureCalibrationProfile?
    public var customGestures: [CustomGestureDefinition]
    /// Stored content this version cannot decode or fully represent. It is
    /// re-emitted unchanged on save and never compiled.
    var preservedContent = PreservedGestureContent()

    public init(
        volumeAdjustment: GestureFeatureSetting<VerticalGestureTrigger> = .init(trigger: .fourFinger),
        volumePreferences: VolumeAdjustmentPreferences = .default,
        mute: GestureFeatureSetting<DiscreteGestureTrigger> = .init(trigger: .fiveFingerTap),
        playPause: GestureFeatureSetting<DiscreteGestureTrigger> = .init(trigger: .fourFingerTap),
        screenshot: GestureFeatureSetting<DiscreteGestureTrigger> = .init(trigger: .threeFingerClick),
        customScreenshot: GestureFeatureSetting<DiscreteGestureTrigger> = .init(trigger: .fiveFingerClick),
        screenshotStorage: ScreenshotStorageSettings = .default,
        interactiveWindowSwitcherEnabled: Bool = false,
        calibrationProfile: GestureCalibrationProfile? = nil,
        customGestures: [CustomGestureDefinition] = []
    ) {
        self.volumeAdjustment = volumeAdjustment
        self.volumePreferences = volumePreferences
        self.mute = mute
        self.playPause = playPause
        self.screenshot = screenshot
        self.customScreenshot = customScreenshot
        self.screenshotStorage = screenshotStorage
        self.interactiveWindowSwitcherEnabled = interactiveWindowSwitcherEnabled
        self.calibrationProfile = calibrationProfile
        self.customGestures = customGestures
    }

    public static let `default` = GestureSettings()

    public func owner(of trigger: DiscreteGestureTrigger, excluding excludedFeature: GestureFeature? = nil)
        -> GestureFeature?
    {
        let assignments: [(GestureFeature, GestureFeatureSetting<DiscreteGestureTrigger>)] = [
            (.mute, mute),
            (.playPause, playPause),
            (.screenshot, screenshot),
            (.customScreenshot, customScreenshot),
        ]
        return assignments.first {
            $0.0 != excludedFeature && $0.1.isEnabled && $0.1.trigger == trigger
        }?.0
    }

    public var conflictingFeatures: Set<GestureFeature> {
        let assignments: [(GestureFeature, GestureFeatureSetting<DiscreteGestureTrigger>)] = [
            (.mute, mute),
            (.playPause, playPause),
            (.screenshot, screenshot),
            (.customScreenshot, customScreenshot),
        ]
        let enabled = assignments.filter(\.1.isEnabled)
        let groups = Dictionary(grouping: enabled, by: { $0.1.trigger })
        return Set(groups.values.filter { $0.count > 1 }.flatMap { $0.map(\.0) })
    }

    private enum CodingKeys: String, CodingKey {
        case volumeAdjustment
        case volumePreferences
        case mute
        case playPause
        case screenshot
        case customScreenshot
        case screenshotStorage
        case interactiveWindowSwitcherEnabled
        case calibrationProfile
        case customGestures
    }

    public init(from decoder: any Decoder) throws {
        let defaults = GestureSettings.default
        let container = try decoder.container(keyedBy: CodingKeys.self)
        volumeAdjustment =
            try container.decodeIfPresent(
                GestureFeatureSetting<VerticalGestureTrigger>.self,
                forKey: .volumeAdjustment
            ) ?? defaults.volumeAdjustment
        volumePreferences =
            try container.decodeIfPresent(VolumeAdjustmentPreferences.self, forKey: .volumePreferences)
            ?? defaults.volumePreferences
        mute =
            try container.decodeIfPresent(
                GestureFeatureSetting<DiscreteGestureTrigger>.self,
                forKey: .mute
            ) ?? defaults.mute
        playPause =
            try container.decodeIfPresent(
                GestureFeatureSetting<DiscreteGestureTrigger>.self,
                forKey: .playPause
            ) ?? defaults.playPause
        screenshot =
            try container.decodeIfPresent(
                GestureFeatureSetting<DiscreteGestureTrigger>.self,
                forKey: .screenshot
            ) ?? defaults.screenshot
        customScreenshot =
            try container.decodeIfPresent(
                GestureFeatureSetting<DiscreteGestureTrigger>.self,
                forKey: .customScreenshot
            ) ?? defaults.customScreenshot
        screenshotStorage =
            try container.decodeIfPresent(ScreenshotStorageSettings.self, forKey: .screenshotStorage)
            ?? defaults.screenshotStorage
        interactiveWindowSwitcherEnabled =
            try container.decodeIfPresent(Bool.self, forKey: .interactiveWindowSwitcherEnabled)
            ?? defaults.interactiveWindowSwitcherEnabled
        if let storedProfile = try? container.decodeIfPresent(PersistedJSONValue.self, forKey: .calibrationProfile),
            storedProfile != .null
        {
            calibrationProfile = try? container.decode(GestureCalibrationProfile.self, forKey: .calibrationProfile)
            if calibrationProfile == nil {
                preservedContent.calibrationProfile = storedProfile
            }
        } else {
            calibrationProfile = nil
        }
        customGestures = []
        if let entries = try? container.decodeIfPresent([FailableCustomGesture].self, forKey: .customGestures) {
            for entry in entries {
                guard let definition = entry.definition else {
                    if let stored = entry.storedJSON { preservedContent.undecodableCustomGestures.append(stored) }
                    continue
                }
                customGestures.append(definition)
                // Unsupported content decodes lossily, so keep the stored form
                // until the user explicitly edits the definition.
                if definition.qualification.state == .unsupported, let stored = entry.storedJSON {
                    preservedContent.unsupportedCustomGestures[definition.id] = .init(
                        stored: stored,
                        decoded: definition
                    )
                }
            }
        } else if let stored = try? container.decode(PersistedJSONValue.self, forKey: .customGestures),
            stored != .null
        {
            preservedContent.undecodableCustomGestures.append(stored)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(volumeAdjustment, forKey: .volumeAdjustment)
        try container.encode(volumePreferences, forKey: .volumePreferences)
        try container.encode(mute, forKey: .mute)
        try container.encode(playPause, forKey: .playPause)
        try container.encode(screenshot, forKey: .screenshot)
        try container.encode(customScreenshot, forKey: .customScreenshot)
        try container.encode(screenshotStorage, forKey: .screenshotStorage)
        try container.encode(interactiveWindowSwitcherEnabled, forKey: .interactiveWindowSwitcherEnabled)
        if let calibrationProfile {
            try container.encode(calibrationProfile, forKey: .calibrationProfile)
        } else if let storedProfile = preservedContent.calibrationProfile {
            try container.encode(storedProfile, forKey: .calibrationProfile)
        }
        var definitions = container.nestedUnkeyedContainer(forKey: .customGestures)
        for definition in customGestures {
            if let preserved = preservedContent.unsupportedCustomGestures[definition.id],
                preserved.decoded == definition
            {
                try definitions.encode(preserved.stored)
            } else {
                try definitions.encode(definition)
            }
        }
        for stored in preservedContent.undecodableCustomGestures {
            try definitions.encode(stored)
        }
    }

    /// Stored items that cannot be used by this version: undecodable or
    /// unsupported custom gestures and an undecodable calibration profile.
    public var unavailableItemCount: Int {
        let unsupported = customGestures.count(where: { preservedContent.unsupportedCustomGestures[$0.id] != nil })
        let profile = calibrationProfile == nil && preservedContent.calibrationProfile != nil ? 1 : 0
        return preservedContent.undecodableCustomGestures.count + unsupported + profile
    }
}

/// Stored gesture content retained verbatim for a future or repaired KeyFlow.
struct PreservedGestureContent: Equatable, Sendable {
    struct UnsupportedDefinition: Equatable, Sendable {
        let stored: PersistedJSONValue
        let decoded: CustomGestureDefinition
    }

    var calibrationProfile: PersistedJSONValue?
    var undecodableCustomGestures: [PersistedJSONValue] = []
    var unsupportedCustomGestures: [UUID: UnsupportedDefinition] = [:]
}

private struct FailableCustomGesture: Decodable {
    let definition: CustomGestureDefinition?
    let storedJSON: PersistedJSONValue?

    init(from decoder: any Decoder) throws {
        definition = try? CustomGestureDefinition(from: decoder)
        // Only content that cannot round-trip needs its stored form.
        let needsStoredForm = definition.map { $0.qualification.state == .unsupported } ?? true
        storedJSON = needsStoredForm ? try? PersistedJSONValue(from: decoder) : nil
    }
}
