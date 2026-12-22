import Foundation

public enum CustomGestureExecutionPhase: String, Equatable, Sendable {
    case discrete
    case began
    case changed
    case ended
    case cancelled
}

public struct CustomGestureExecutionRequest: Equatable, Sendable {
    public let gestureID: UUID
    public let definitionRevision: Int
    public let displayName: String
    public let fingerCount: Int
    public let action: ActionDefinition
    public let activation: CustomGestureActivation
    public let phase: CustomGestureExecutionPhase
    public let motion: CustomGestureRuntimeMotion?
    public let translationDirection: GestureTranslationDirection?

    public init(
        gestureID: UUID,
        definitionRevision: Int,
        displayName: String,
        fingerCount: Int,
        action: ActionDefinition,
        activation: CustomGestureActivation = .discrete,
        phase: CustomGestureExecutionPhase = .discrete,
        motion: CustomGestureRuntimeMotion? = nil,
        translationDirection: GestureTranslationDirection? = nil
    ) {
        self.gestureID = gestureID
        self.definitionRevision = max(definitionRevision, 0)
        self.displayName = displayName
        self.fingerCount = boundedFingerCount(fingerCount)
        self.action = action
        self.activation = activation
        self.phase = phase
        self.motion = motion
        self.translationDirection = translationDirection
    }
}

public struct RuntimeSnapshot: Sendable {
    public let revision: Int
    public let keyboardMappings: [Mapping]
    public let keyboardIndex: KeyboardTriggerIndex
    /// Whether a usable modifier-tap rule exists. Modifier key changes are
    /// observed only while this is true.
    public let needsModifierEvents: Bool
    /// Apps named by rule conditions or the suspended list, as integers.
    public let applications: ApplicationContextTable
    /// Whether five Escapes within two seconds pause KeyFlow.
    public let emergencyPauseEnabled: Bool
    public let hyperKey: HyperKeySettings
    public let gestureMappings: [TriggerKind: [Mapping]]
    public let volumePreferences: VolumeAdjustmentPreferences
    public let gestureRecognitionThresholds: GestureRecognitionThresholds
    public let compiledCustomGestures: CustomGestureCompilationResult

    public init(configuration: KeyFlowConfiguration) {
        revision = configuration.revision
        volumePreferences = configuration.gestureSettings.volumePreferences
        gestureRecognitionThresholds =
            configuration.gestureSettings.calibrationProfile?.thresholds ?? .productionDefault
        compiledCustomGestures = CustomGestureCompiler.compile(
            configuration.gestureSettings.customGestures,
            generation: UInt64(max(configuration.revision, 0))
        )
        let conflictIDs = MappingCollectionValidator.conflictingMappingIDs(in: configuration.mappings)
        keyboardMappings = configuration.mappings.filter {
            $0.isEnabled && MappingValidator.validate($0).isEmpty
                && !conflictIDs.contains($0.id)
                && $0.trigger.kind.isKeyboardFamily
        }
        applications = ApplicationContextTable(
            conditions: keyboardMappings.map(\.applicationCondition),
            suspendedApplications: configuration.applicationPreferences.suspendedApplications
        )
        keyboardIndex = KeyboardTriggerIndex(mappings: keyboardMappings, applications: applications)
        needsModifierEvents = keyboardMappings.contains { $0.trigger.kind == .modifierTap }
        emergencyPauseEnabled = configuration.applicationPreferences.emergencyPauseEnabled
        hyperKey = configuration.applicationPreferences.hyperKey

        let gestureMappings = RuntimeSnapshot.builtInGestureMappings(from: configuration.gestureSettings)
        self.gestureMappings = Dictionary(grouping: gestureMappings) {
            $0.trigger.kind
        }
    }

    public func matchKeyboard(keyCode: UInt16, modifiers: ModifierKeys) -> Mapping? {
        keyboardIndex.ruleIndex(keyCode: keyCode, modifiers: modifiers).map { keyboardMappings[Int($0)] }
    }

    public func matchGesture(_ kind: TriggerKind) -> Mapping? {
        gestureMappings[kind]?.first
    }

    public func hasGestureMapping(fingerCount: Int) -> Bool {
        gestureMappings.keys.contains { $0.fingerCount == fingerCount }
    }

    public func suppressesSystemGestures(fingerCount: Int) -> Bool {
        gestureMappings.keys.contains {
            $0.fingerCount == fingerCount
                && [
                    .threeFingerSwipeUp, .threeFingerSwipeDown,
                    .fourFingerSwipeUp, .fourFingerSwipeDown,
                    .fiveFingerSwipeUp, .fiveFingerSwipeDown,
                    .fourFingerHorizontalSwipe,
                ].contains($0)
        }
    }

    private static func builtInGestureMappings(from settings: GestureSettings) -> [Mapping] {
        var mappings: [Mapping] = []
        let conflicts = settings.conflictingFeatures
        if settings.volumeAdjustment.isEnabled,
            settings.volumeAdjustment.trigger.isAvailableForVolumeAdjustment
        {
            mappings.append(
                builtInMapping(
                    id: BuiltInMappingID.volumeUp,
                    name: "Volume Up",
                    trigger: settings.volumeAdjustment.trigger.upTrigger,
                    action: .volumeUp
                )
            )
            mappings.append(
                builtInMapping(
                    id: BuiltInMappingID.volumeDown,
                    name: "Volume Down",
                    trigger: settings.volumeAdjustment.trigger.downTrigger,
                    action: .volumeDown
                )
            )
        }
        if settings.mute.isEnabled, !conflicts.contains(.mute) {
            mappings.append(
                builtInMapping(
                    id: BuiltInMappingID.mute,
                    name: "Mute / Unmute",
                    trigger: settings.mute.trigger.triggerKind,
                    action: .toggleMute
                )
            )
        }
        if settings.playPause.isEnabled, !conflicts.contains(.playPause) {
            mappings.append(
                builtInMapping(
                    id: BuiltInMappingID.playPause,
                    name: "Play / Pause",
                    trigger: settings.playPause.trigger.triggerKind,
                    action: .playPause
                )
            )
        }
        if settings.screenshot.isEnabled, !conflicts.contains(.screenshot) {
            mappings.append(
                builtInMapping(
                    id: BuiltInMappingID.screenshot,
                    name: "Screenshot",
                    trigger: settings.screenshot.trigger.triggerKind,
                    action: .captureScreenshot
                )
            )
        }
        if settings.customScreenshot.isEnabled, !conflicts.contains(.customScreenshot) {
            mappings.append(
                builtInMapping(
                    id: BuiltInMappingID.customScreenshot,
                    name: "Custom Screenshot",
                    trigger: settings.customScreenshot.trigger.triggerKind,
                    action: .captureSelectionScreenshot
                )
            )
        }
        if settings.interactiveWindowSwitcherEnabled {
            mappings.append(
                builtInMapping(
                    id: BuiltInMappingID.windowSwitcher,
                    name: "Interactive Window Switcher",
                    trigger: .fourFingerHorizontalSwipe,
                    action: .windowSwitcher
                )
            )
        }
        return mappings
    }

    private static func builtInMapping(
        id: UUID,
        name: String,
        trigger: TriggerKind,
        action: ActionKind
    ) -> Mapping {
        Mapping(
            id: id,
            name: name,
            isEnabled: true,
            trigger: .init(kind: trigger),
            action: .init(kind: action, value: "")
        )
    }
}

private enum BuiltInMappingID {
    static let volumeUp = UUID(uuidString: "A36CC60A-A4A0-48BC-B91D-000000000001") ?? UUID()
    static let volumeDown = UUID(uuidString: "A36CC60A-A4A0-48BC-B91D-000000000002") ?? UUID()
    static let playPause = UUID(uuidString: "A36CC60A-A4A0-48BC-B91D-000000000003") ?? UUID()
    static let screenshot = UUID(uuidString: "A36CC60A-A4A0-48BC-B91D-000000000004") ?? UUID()
    static let customScreenshot = UUID(uuidString: "A36CC60A-A4A0-48BC-B91D-000000000005") ?? UUID()
    static let windowSwitcher = UUID(uuidString: "A36CC60A-A4A0-48BC-B91D-000000000006") ?? UUID()
    static let mute = UUID(uuidString: "A36CC60A-A4A0-48BC-B91D-000000000007") ?? UUID()
}

public enum WindowSelectionResolver {
    public static func index(
        translationX: Double,
        windowCount: Int,
        initialIndex: Int = 0,
        activationDistance: Double = 0.055,
        stepDistance: Double = 0.075
    ) -> Int {
        guard windowCount > 0 else { return 0 }
        guard abs(translationX) >= activationDistance else {
            return min(max(initialIndex, 0), windowCount - 1)
        }
        let additionalDistance = max(0, abs(translationX) - activationDistance)
        let steps = 1 + Int(additionalDistance / stepDistance)
        let signedSteps = translationX < 0 ? -steps : steps
        return min(max(initialIndex + signedSteps, 0), windowCount - 1)
    }
}
