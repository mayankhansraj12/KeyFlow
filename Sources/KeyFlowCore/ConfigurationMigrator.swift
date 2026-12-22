import Foundation

public enum ConfigurationMigrationError: LocalizedError, Equatable, Sendable {
    case invalidSchema(Int)
    case unsupportedSchema(Int)

    public var errorDescription: String? {
        switch self {
        case let .invalidSchema(version):
            "Configuration schema \(version) is invalid."
        case let .unsupportedSchema(version):
            "Configuration schema \(version) is newer than this version of KeyFlow supports."
        }
    }
}

public enum ConfigurationMigrator {
    private struct SchemaEnvelope: Decodable {
        let schemaVersion: Int
    }

    public static func decode(_ data: Data, using decoder: JSONDecoder) throws -> KeyFlowConfiguration {
        let envelope = try decoder.decode(SchemaEnvelope.self, from: data)
        guard envelope.schemaVersion > 0 else {
            throw ConfigurationMigrationError.invalidSchema(envelope.schemaVersion)
        }
        guard envelope.schemaVersion <= KeyFlowConfiguration.currentSchemaVersion else {
            throw ConfigurationMigrationError.unsupportedSchema(envelope.schemaVersion)
        }

        var configuration = try migrate(
            decoder.decode(KeyFlowConfiguration.self, from: data),
            storedSchemaVersion: envelope.schemaVersion,
            step: migrateOneVersion
        )
        configuration.windowSwitcherPreferences.navigationSpeed = min(
            max(configuration.windowSwitcherPreferences.navigationSpeed, 0.25),
            2.5
        )
        return configuration
    }

    /// Applies `step` until the current schema is reached. Each step must
    /// advance the schema by exactly one, so a missing case fails instead of
    /// looping forever on the repository actor.
    static func migrate(
        _ configuration: KeyFlowConfiguration,
        storedSchemaVersion: Int,
        step: (KeyFlowConfiguration, Int) throws -> KeyFlowConfiguration
    ) throws -> KeyFlowConfiguration {
        var configuration = configuration
        while configuration.schemaVersion < KeyFlowConfiguration.currentSchemaVersion {
            let next = try step(configuration, storedSchemaVersion)
            guard next.schemaVersion == configuration.schemaVersion + 1 else {
                throw ConfigurationMigrationError.unsupportedSchema(configuration.schemaVersion)
            }
            configuration = next
        }
        return configuration
    }

    static func migrateOneVersion(
        _ configuration: KeyFlowConfiguration,
        storedSchemaVersion: Int
    ) throws -> KeyFlowConfiguration {
        var migrated = configuration
        switch configuration.schemaVersion {
        case 1:
            // Schema 2 establishes the migration and recovery pipeline. Its
            // stored mapping representation remains backward compatible.
            migrated.schemaVersion = 2
        case 2:
            // Schema 3 persists window-switcher appearance preferences. The
            // decoder supplies production defaults when the field is absent.
            migrated.schemaVersion = 3
        case 3:
            // Schema 4 replaces free-form gesture mappings with fixed feature
            // settings. Preserve legacy mappings for recovery, and carry every
            // enabled mapping that has a direct fixed-feature equivalent.
            migrated.gestureSettings = legacyGestureSettings(from: migrated.mappings)
            migrated.schemaVersion = 4
        case 4:
            // Schema 5 removes three-finger vertical volume control and adds
            // the fixed Mute / Unmute gesture feature. The decoder supplies
            // the new feature's disabled default for existing configurations.
            if migrated.gestureSettings.volumeAdjustment.trigger == .threeFinger {
                migrated.gestureSettings.volumeAdjustment.trigger = .fourFinger
            }
            migrated.schemaVersion = 5
        case 5:
            // Schema 6 adds shared screenshot storage preferences. The
            // backward-compatible decoder supplies macOS Default.
            migrated.schemaVersion = 6
        case 6:
            // Schema 7 makes file saving additive: screenshots always preserve
            // the macOS target and also save to the default or custom folder.
            migrated.schemaVersion = 7
        case 7:
            // Schema 8 makes the additional PNG copy optional. Preserve the
            // always-on behavior of configurations stored at Schema 7, and the
            // chosen folder of Schema 6 custom-folder configurations. Older
            // configurations never saved a copy and keep it off.
            if storedSchemaVersion >= 7 || migrated.gestureSettings.screenshotStorage.mode == .customFolder {
                migrated.gestureSettings.screenshotStorage.saveAdditionalCopy = true
            }
            migrated.schemaVersion = 8
        case 8:
            // Schema 9 adds switcher navigation-speed and window-source
            // preferences. The backward-compatible decoder supplies Standard
            // speed and All Active Windows when either field is absent.
            migrated.windowSwitcherPreferences.navigationSpeed = 0.5
            migrated.schemaVersion = 9
        case 9:
            // Schema 10 replaces the three discrete switcher speeds with a
            // continuous zero-to-one scale. The decoder maps the legacy
            // Controlled, Standard, and Fast values to 0, 0.5, and 1.
            migrated.schemaVersion = 10
        case 10:
            // Schema 11 expresses switcher response as a 0.25x-to-2.5x
            // multiplier. Preserve the old scale's controlled, midpoint, and
            // fast anchors as 0.25x, 1x, and 2.5x.
            let legacySpeed = min(max(migrated.windowSwitcherPreferences.navigationSpeed, 0), 1)
            if legacySpeed <= 0.5 {
                migrated.windowSwitcherPreferences.navigationSpeed = 0.25 + legacySpeed * 1.5
            } else {
                migrated.windowSwitcherPreferences.navigationSpeed = 1 + (legacySpeed - 0.5) * 3
            }
            migrated.schemaVersion = 11
        case 11:
            // Schema 12 persists volume gesture speed, response threshold, and
            // percentage-per-step preferences. Backward-compatible decoding supplies
            // the tuned production defaults for existing configurations.
            migrated.schemaVersion = 12
        case 12:
            // Schema 13 adds one shared appearance profile for KeyFlow-owned
            // runtime overlays. Preserve the existing switcher accent while
            // decoding supplies defaults for the newly introduced controls.
            migrated.overlayAppearance.accent = migrated.windowSwitcherPreferences.accent
            migrated.schemaVersion = 13
        case 13:
            // Schema 14 gives each runtime interface its own appearance. Carry
            // the short-lived shared profile into both destinations once.
            migrated.windowSwitcherPreferences.appearance = migrated.overlayAppearance
            migrated.gestureSettings.volumePreferences.hudAppearance = migrated.overlayAppearance
            migrated.overlayAppearance = .default
            migrated.schemaVersion = 14
        case 14:
            // Schema 15 adds an optional custom progress hue. Existing preset
            // accents remain unchanged when no custom color is stored.
            migrated.schemaVersion = 15
        case 15:
            // Schema 16 persists whether KeyFlow runs as a Dock application or
            // as a menu-bar utility. Existing installations remain visible.
            migrated.schemaVersion = 16
        case 16:
            // Schema 17 narrows keyboard shortcuts to application launching.
            // Legacy actions remain recoverable but fail closed until the user
            // chooses an application in the new shortcut editor.
            migrated.schemaVersion = 17
        case 17:
            // Schema 18 persists Sound Bar percentage alignment. Existing
            // installations retain the established left-aligned presentation.
            migrated.gestureSettings.volumePreferences.percentageAlignment = .left
            migrated.schemaVersion = 18
        case 18:
            // Schema 19 persists the menu-bar template icon. Existing
            // installations adopt the KeyFlow touch mark by default.
            migrated.applicationPreferences.menuBarIconStyle = .touch
            migrated.schemaVersion = 19
        case 19:
            // Schema 20 narrows the visible menu-bar choices to the product's
            // touch and pointer language. Replace obsolete utility symbols
            // while preserving already relevant choices.
            switch migrated.applicationPreferences.menuBarIconStyle {
            case .command, .keyboard, .controls:
                migrated.applicationPreferences.menuBarIconStyle = .touch
            case .touch, .pointer, .pointUp, .cursorClick, .cursorRays:
                break
            }
            migrated.schemaVersion = 20
        case 20:
            // Schema 21 adds an optional, versioned gesture calibration
            // profile. Existing installations keep exact production
            // thresholds until the user explicitly applies calibration.
            migrated.gestureSettings.calibrationProfile = nil
            migrated.schemaVersion = 21
        case 21:
            // Schema 22 adds bounded custom-gesture definitions. Existing
            // installations compile no custom candidates until a definition
            // is explicitly created, qualified, enabled, and assigned.
            migrated.gestureSettings.customGestures = []
            migrated.schemaVersion = 22
        case 22:
            // Schema 23 records whether a custom gesture was qualified from
            // positive examples alone or also exercised with optional safety
            // checks. Schema 22 qualifications came from the former mandatory
            // negative-control flow, so their decoder fallback preserves them
            // as safety tested.
            migrated.schemaVersion = 23
        case 23:
            // Schema 24 expands the existing shape-template tolerance domain
            // so each free-form gesture can persist an explicit 1–100% match
            // requirement. Existing learned tolerances remain unchanged.
            migrated.schemaVersion = 24
        case 24:
            // Schema 25 adds the action library: Press Keys with an optional
            // stored `keyStroke`, Open Link, Open File or Folder, Media and
            // System Control, and Run Shortcut, plus the emergency pause
            // preference. Every new field decodes optionally, so nothing is
            // rewritten; older builds refuse the file instead of misreading it.
            migrated.schemaVersion = 25
        case 25:
            // Schema 26 adds the Move Window action, window layout settings,
            // per-app conditions on shortcuts, and apps where KeyFlow pauses.
            // Absent fields mean no gap, cycling sizes, everywhere, and none.
            migrated.schemaVersion = 26
        case 26:
            // Schema 27 adds named action sequences, the Run Sequence and
            // Insert Text actions, and the opt-in keyflow:// link switch,
            // which is off when absent.
            migrated.schemaVersion = 27
        case 27:
            // Schema 28 adds Hyper Key, which gives modifier bit 5 a meaning.
            // No earlier build set that bit, but clear it so no stored
            // shortcut silently becomes a ✦ shortcut.
            let hyper = ModifierKeys.hyper
            for index in migrated.mappings.indices {
                migrated.mappings[index].trigger.modifiers.remove(hyper)
                migrated.mappings[index].action.keyStroke?.modifiers.remove(hyper)
            }
            migrated.schemaVersion = 28
        case 28:
            // Schema 29 adds modifier-tap triggers with an optional tap count
            // and the optional repeat-while-held choice on Press Keys
            // shortcuts. Absent fields mean neither, so nothing is rewritten.
            migrated.schemaVersion = 29
        default:
            throw ConfigurationMigrationError.unsupportedSchema(configuration.schemaVersion)
        }
        return migrated
    }

    /// Fixed feature settings equivalent to enabled Schema 3 gesture mappings.
    /// Mappings without a direct equivalent (URLs, applications, text, legacy
    /// swipes, pinches and rotations) stay in `mappings` but are not compiled.
    /// When two mappings claim one trigger, only the first is carried over.
    private static func legacyGestureSettings(from mappings: [Mapping]) -> GestureSettings {
        var settings = GestureSettings.default
        let enabled = mappings.filter(\.isEnabled)
        let volumeTrigger = [VerticalGestureTrigger.fourFinger, .fiveFinger, .threeFinger].first { trigger in
            enabled.contains {
                ($0.trigger.kind == trigger.upTrigger && $0.action.kind == .volumeUp)
                    || ($0.trigger.kind == trigger.downTrigger && $0.action.kind == .volumeDown)
            }
        }
        if let volumeTrigger {
            settings.volumeAdjustment = GestureFeatureSetting(isEnabled: true, trigger: volumeTrigger)
        }
        if enabled.contains(where: {
            $0.trigger.kind == .fourFingerHorizontalSwipe && $0.action.kind == .windowSwitcher
        }) {
            settings.interactiveWindowSwitcherEnabled = true
        }
        var assignedFeatures: Set<GestureFeature> = []
        for mapping in enabled {
            guard let trigger = DiscreteGestureTrigger(rawValue: mapping.trigger.kind.rawValue),
                let feature = legacyFeature(for: mapping.action.kind),
                !assignedFeatures.contains(feature),
                settings.owner(of: trigger) == nil
            else { continue }
            assignedFeatures.insert(feature)
            let setting = GestureFeatureSetting(isEnabled: true, trigger: trigger)
            switch feature {
            case .mute: settings.mute = setting
            case .playPause: settings.playPause = setting
            case .screenshot: settings.screenshot = setting
            case .customScreenshot: settings.customScreenshot = setting
            }
        }
        return settings
    }

    private static func legacyFeature(for action: ActionKind) -> GestureFeature? {
        switch action {
        case .toggleMute: .mute
        case .playPause: .playPause
        case .captureScreenshot: .screenshot
        case .captureSelectionScreenshot: .customScreenshot
        case .openURL, .launchApplication, .typeText, .volumeUp, .volumeDown, .windowSwitcher, .sendKeystroke,
            .openLink, .openFile, .mediaControl, .systemControl, .runShortcut, .windowLayout, .runSequence,
            .insertText:
            nil
        }
    }
}
