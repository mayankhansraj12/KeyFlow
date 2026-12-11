import Foundation
import Testing

@testable import KeyFlowCore

@Suite("KeyFlow domain")
struct KeyFlowCoreTests {
    @Test("Configuration round-trips through Codable")
    func configurationRoundTrip() throws {
        let timestamp = Date(timeIntervalSince1970: 1_700_000_000)
        let mapping = Mapping(
            name: "Open docs",
            isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: 2, modifiers: [.command, .shift]),
            action: .init(kind: .launchApplication, value: "com.apple.Safari"),
            createdAt: timestamp,
            updatedAt: timestamp
        )
        var gestureSettings = GestureSettings.default
        gestureSettings.screenshotStorage = .init(
            saveAdditionalCopy: true,
            mode: .customFolder,
            customFolderPath: "/tmp/Captures"
        )
        let configuration = KeyFlowConfiguration(
            revision: 7,
            mappings: [mapping],
            gestureSettings: gestureSettings,
            applicationPreferences: .init(hideFromDock: true, menuBarIconStyle: .cursorClick)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(KeyFlowConfiguration.self, from: encoder.encode(configuration))

        #expect(decoded == configuration)
        #expect(decoded.applicationPreferences.hideFromDock)
        #expect(decoded.applicationPreferences.menuBarIconStyle == .cursorClick)
    }

    @Test("Every window switcher size preset persists through configuration encoding")
    func windowSwitcherSizePersistence() throws {
        for size in WindowSwitcherCardSize.allCases {
            let preferences = WindowSwitcherPreferences(
                cardSize: size,
                navigationSpeed: 1.75,
                windowScope: .standardApplications,
                previewStyle: .edgeToEdge,
                accent: .purple,
                showWindowTitles: false,
                showApplicationIcons: true,
                usePreviewBackdrop: false
            )
            let configuration = KeyFlowConfiguration(windowSwitcherPreferences: preferences)
            let data = try JSONEncoder().encode(configuration)
            let decoded = try JSONDecoder().decode(KeyFlowConfiguration.self, from: data)

            #expect(decoded.windowSwitcherPreferences == preferences)
        }
    }

    @Test("Volume adjustment preferences clamp and persist production choices")
    func volumeAdjustmentPreferencePersistence() throws {
        var settings = GestureSettings.default
        settings.volumePreferences = VolumeAdjustmentPreferences(
            speedMultiplier: 2.25,
            responseMilliseconds: 400,
            stepPercentage: 5,
            percentageAlignment: .center
        )
        let configuration = KeyFlowConfiguration(gestureSettings: settings)
        let decoded = try JSONDecoder().decode(
            KeyFlowConfiguration.self,
            from: JSONEncoder().encode(configuration)
        )

        #expect(decoded.gestureSettings.volumePreferences == settings.volumePreferences)
        #expect(decoded.gestureSettings.volumePreferences.percentageAlignment == .center)
        #expect(VolumeAdjustmentPreferences(responseMilliseconds: 37).responseMilliseconds == 50)
        #expect(VolumeAdjustmentPreferences(stepPercentage: 10).stepPercentage == 2)
        #expect(VolumeAdjustmentPreferences(speedMultiplier: 9).speedMultiplier == 2.5)
    }

    @Test("Each overlay appearance persists independently")
    func featureAppearancePersistence() throws {
        let appearance = OverlayAppearancePreferences(
            theme: .dark,
            surfaceStyle: .solid,
            backgroundColor: .midnight,
            accent: .purple,
            backgroundOpacity: 0.7,
            cornerRadius: 26,
            showsBorder: false
        )
        var switcher = WindowSwitcherPreferences.default
        switcher.appearance = appearance
        var gestures = GestureSettings.default
        gestures.volumePreferences.hudAppearance = OverlayAppearancePreferences(
            theme: .light,
            backgroundColor: .light,
            accent: .green,
            customAccentColor: PersistedRGBAColor(red: 0.12, green: 0.56, blue: 0.91),
            backgroundOpacity: 0.8
        )
        let configuration = KeyFlowConfiguration(
            windowSwitcherPreferences: switcher,
            gestureSettings: gestures
        )
        let decoded = try JSONDecoder().decode(
            KeyFlowConfiguration.self,
            from: JSONEncoder().encode(configuration)
        )

        #expect(decoded.windowSwitcherPreferences.appearance == appearance)
        #expect(decoded.gestureSettings.volumePreferences.hudAppearance == gestures.volumePreferences.hudAppearance)
        #expect(decoded.windowSwitcherPreferences.appearance != decoded.gestureSettings.volumePreferences.hudAppearance)
        #expect(OverlayAppearancePreferences(backgroundOpacity: 0).backgroundOpacity == 0.45)
        #expect(OverlayAppearancePreferences(cornerRadius: 100).cornerRadius == 30)
        #expect(
            PersistedRGBAColor(red: -1, green: 0.4, blue: 2, alpha: 4)
                == .init(
                    red: 0,
                    green: 0.4,
                    blue: 1,
                    alpha: 1
                ))
    }

    @Test("Schema fourteen keeps preset colors and gains an empty custom hue")
    func schemaFourteenCustomHueMigration() throws {
        let data = Data(
            """
            {
              "schemaVersion": 14,
              "revision": 8,
              "mappings": [],
              "gestureSettings": {
                "volumePreferences": {
                  "hudAppearance": {
                    "accent": "orange"
                  }
                }
              }
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.gestureSettings.volumePreferences.hudAppearance.accent == .orange)
        #expect(migrated.gestureSettings.volumePreferences.hudAppearance.customAccentColor == nil)
    }

    @Test("Schema fifteen keeps KeyFlow visible in the Dock")
    func schemaFifteenDockVisibilityMigration() throws {
        let data = Data(
            """
            {
              "schemaVersion": 15,
              "revision": 9,
              "mappings": []
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(!migrated.applicationPreferences.hideFromDock)
    }

    @Test("Schema sixteen legacy keyboard actions migrate fail-closed")
    func schemaSixteenApplicationShortcutMigration() throws {
        let mappingID = UUID()
        let data = Data(
            """
            {
              "schemaVersion": 16,
              "revision": 10,
              "mappings": [{
                "id": "\(mappingID.uuidString)",
                "name": "Legacy URL",
                "isEnabled": true,
                "trigger": {"kind": "keyboard", "keyCode": 2, "modifiers": 1},
                "action": {"kind": "openURL", "value": "https://example.com"},
                "consumesKeyboardInput": true,
                "createdAt": "2026-07-15T00:00:00Z",
                "updatedAt": "2026-07-15T00:00:00Z"
              }]
            }
            """.utf8
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let migrated = try ConfigurationMigrator.decode(data, using: decoder)

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.mappings[0].action.kind == .openURL)
        #expect(MappingValidator.validate(migrated.mappings[0]).contains(.keyboardShortcutRequiresApplication))
        #expect(RuntimeSnapshot(configuration: migrated).keyboardMappings.isEmpty)
    }

    @Test("Schema seventeen keeps the established left-aligned Sound Bar percentage")
    func schemaSeventeenSoundBarAlignmentMigration() throws {
        let data = Data(
            """
            {
              "schemaVersion": 17,
              "revision": 11,
              "mappings": [],
              "gestureSettings": {
                "volumePreferences": {}
              }
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.gestureSettings.volumePreferences.percentageAlignment == .left)
    }

    @Test("Schema eighteen adopts the KeyFlow touch menu-bar icon")
    func schemaEighteenMenuBarIconMigration() throws {
        let data = Data(
            """
            {
              "schemaVersion": 18,
              "revision": 12,
              "mappings": [],
              "applicationPreferences": {
                "hideFromDock": true
              }
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.applicationPreferences.hideFromDock)
        #expect(migrated.applicationPreferences.menuBarIconStyle == .touch)
    }

    @Test("Schema nineteen replaces unrelated menu-bar icons")
    func schemaNineteenMenuBarIconMigration() throws {
        let data = Data(
            """
            {
              "schemaVersion": 19,
              "revision": 13,
              "mappings": [],
              "applicationPreferences": {
                "hideFromDock": false,
                "menuBarIconStyle": "controls"
              }
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.applicationPreferences.menuBarIconStyle == .touch)
    }

    @Test("Schema twelve gains the established overlay appearance defaults")
    func schemaTwelveAppearanceMigration() throws {
        let data = Data(
            """
            {
              "schemaVersion": 12,
              "revision": 6,
              "mappings": [],
              "windowSwitcherPreferences": {
                "accent": "purple"
              }
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.windowSwitcherPreferences.appearance.accent == .purple)
        #expect(migrated.gestureSettings.volumePreferences.hudAppearance.accent == .purple)
        #expect(migrated.overlayAppearance == .default)
    }

    @Test("Schema thirteen shared appearance splits into independent feature settings")
    func schemaThirteenAppearanceSplit() throws {
        let data = Data(
            """
            {
              "schemaVersion": 13,
              "revision": 7,
              "mappings": [],
              "overlayAppearance": {
                "theme": "dark",
                "surfaceStyle": "solid",
                "backgroundColor": "midnight",
                "accent": "green",
                "backgroundOpacity": 0.7,
                "cornerRadius": 24,
                "showsBorder": false
              }
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())
        let switcherAppearance = migrated.windowSwitcherPreferences.appearance
        let volumeAppearance = migrated.gestureSettings.volumePreferences.hudAppearance

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(switcherAppearance == volumeAppearance)
        #expect(switcherAppearance.theme == .dark)
        #expect(switcherAppearance.accent == .green)
        #expect(switcherAppearance.backgroundOpacity == 0.7)
        #expect(!switcherAppearance.showsBorder)
    }

    @Test("Schema eleven gains immediate two-percent volume defaults")
    func schemaElevenVolumePreferenceMigration() throws {
        let data = Data(
            """
            {
              "schemaVersion": 11,
              "revision": 5,
              "mappings": [],
              "gestureSettings": {
                "volumeAdjustment": {"isEnabled": true, "trigger": "fourFinger"}
              }
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.gestureSettings.volumePreferences.speedMultiplier == 1.25)
        #expect(migrated.gestureSettings.volumePreferences.responseMilliseconds == 0)
        #expect(migrated.gestureSettings.volumePreferences.stepPercentage == 2)
    }

    @Test("Schema eight switcher preferences gain navigation and window-source defaults")
    func schemaEightSwitcherPreferenceMigration() throws {
        let data = Data(
            """
            {
              "schemaVersion": 8,
              "revision": 2,
              "mappings": [],
              "windowSwitcherPreferences": {
                "cardSize": "large",
                "previewStyle": "fullWindow",
                "accent": "blue",
                "showWindowTitles": true,
                "showApplicationIcons": true,
                "usePreviewBackdrop": true
              }
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.windowSwitcherPreferences.cardSize == .large)
        #expect(migrated.windowSwitcherPreferences.navigationSpeed == 1)
        #expect(migrated.windowSwitcherPreferences.windowScope == .allActiveWindows)
    }

    @Test("Schema nine discrete switcher speed migrates to the continuous scale")
    func schemaNineSwitcherSpeedMigration() throws {
        let data = Data(
            """
            {
              "schemaVersion": 9,
              "revision": 3,
              "mappings": [],
              "windowSwitcherPreferences": {
                "cardSize": "balanced",
                "navigationSpeed": "fast",
                "windowScope": "allActiveWindows",
                "previewStyle": "fullWindow",
                "accent": "system",
                "showWindowTitles": true,
                "showApplicationIcons": true,
                "usePreviewBackdrop": true
              }
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.windowSwitcherPreferences.navigationSpeed == 2.5)
    }

    @Test("Schema ten normalized switcher speed migrates to a multiplier")
    func schemaTenSwitcherSpeedMigration() throws {
        let data = Data(
            """
            {
              "schemaVersion": 10,
              "revision": 4,
              "mappings": [],
              "windowSwitcherPreferences": {
                "cardSize": "balanced",
                "navigationSpeed": 0.5,
                "windowScope": "allActiveWindows",
                "previewStyle": "fullWindow",
                "accent": "system",
                "showWindowTitles": true,
                "showApplicationIcons": true,
                "usePreviewBackdrop": true
              }
            }
            """.utf8
        )

        let migrated = try ConfigurationMigrator.decode(data, using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.windowSwitcherPreferences.navigationSpeed == 1)
    }

    @Test("Runtime matches exact keyboard modifiers")
    func keyboardMatching() {
        let mapping = Mapping(
            name: "Match me",
            isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: 40, modifiers: [.command, .option]),
            action: .init(kind: .launchApplication, value: "com.apple.Safari")
        )
        let snapshot = RuntimeSnapshot(configuration: .init(mappings: [mapping]))

        #expect(snapshot.matchKeyboard(keyCode: 40, modifiers: [.command, .option])?.id == mapping.id)
        #expect(snapshot.matchKeyboard(keyCode: 40, modifiers: [.command]) == nil)
        #expect(snapshot.matchKeyboard(keyCode: 41, modifiers: [.command, .option]) == nil)
    }

    @Test("Disabled and invalid mappings are not compiled")
    func runtimeFiltersMappings() {
        let disabled = Mapping(name: "Disabled", isEnabled: false)
        let invalid = Mapping(
            name: "Invalid",
            isEnabled: true,
            action: .init(kind: .openURL, value: "not a URL")
        )
        let snapshot = RuntimeSnapshot(configuration: .init(mappings: [disabled, invalid]))

        #expect(snapshot.keyboardMappings.isEmpty)
        #expect(snapshot.gestureMappings.isEmpty)
    }

    @Test("Validator identifies bad URL and missing fields")
    func validation() {
        let mapping = Mapping(
            name: "  ",
            trigger: .init(kind: .keyboard),
            action: .init(kind: .openURL, value: "ftp://example.com")
        )
        let errors = MappingValidator.validate(mapping)

        #expect(errors.contains(.missingName))
        #expect(errors.contains(.missingKeyCode))
        #expect(errors.contains(.invalidURL))
        #expect(errors.contains(.keyboardShortcutRequiresApplication))
    }

    @Test("Four-finger volume mapping compiles without an action value")
    func fourFingerVolumeMapping() {
        let settings = GestureSettings(
            volumeAdjustment: .init(isEnabled: true, trigger: .fourFinger)
        )
        let snapshot = RuntimeSnapshot(configuration: .init(gestureSettings: settings))

        #expect(snapshot.matchGesture(.fourFingerSwipeUp)?.action.kind == .volumeUp)
        #expect(snapshot.matchGesture(.fourFingerSwipeDown)?.action.kind == .volumeDown)
    }

    @Test("Fixed gesture features compile to their selected triggers")
    func fixedGestureFeatureCompilation() {
        let settings = GestureSettings(
            mute: .init(isEnabled: true, trigger: .threeFingerClick),
            playPause: .init(isEnabled: true, trigger: .threeFingerTap),
            screenshot: .init(isEnabled: true, trigger: .fourFingerClick),
            customScreenshot: .init(isEnabled: true, trigger: .fiveFingerTap),
            interactiveWindowSwitcherEnabled: true
        )
        let snapshot = RuntimeSnapshot(configuration: .init(gestureSettings: settings))

        #expect(snapshot.matchGesture(.threeFingerClick)?.action.kind == .toggleMute)
        #expect(snapshot.matchGesture(.threeFingerTap)?.action.kind == .playPause)
        #expect(snapshot.matchGesture(.fourFingerClick)?.action.kind == .captureScreenshot)
        #expect(snapshot.matchGesture(.fiveFingerTap)?.action.kind == .captureSelectionScreenshot)
        #expect(snapshot.matchGesture(.fourFingerHorizontalSwipe)?.action.kind == .windowSwitcher)
        #expect(snapshot.hasGestureMapping(fingerCount: 3))
        #expect(snapshot.hasGestureMapping(fingerCount: 4))
        #expect(snapshot.hasGestureMapping(fingerCount: 5))
        #expect(!snapshot.suppressesSystemGestures(fingerCount: 3))
        #expect(snapshot.suppressesSystemGestures(fingerCount: 4))
        #expect(!snapshot.suppressesSystemGestures(fingerCount: 5))
    }

    @Test("Volume adjustment offers only four- and five-finger swipes")
    func supportedVolumeTriggers() {
        #expect(VerticalGestureTrigger.volumeAdjustmentCases == [.fourFinger, .fiveFinger])

        let legacySettings = GestureSettings(
            volumeAdjustment: .init(isEnabled: true, trigger: .threeFinger)
        )
        let snapshot = RuntimeSnapshot(configuration: .init(gestureSettings: legacySettings))
        #expect(snapshot.matchGesture(.threeFingerSwipeUp) == nil)
        #expect(snapshot.matchGesture(.threeFingerSwipeDown) == nil)
    }

    @Test("Only enabled features reserve a discrete trigger")
    func gestureTriggerOwnership() {
        var settings = GestureSettings.default
        settings.playPause.isEnabled = true
        settings.playPause.trigger = .fourFingerTap
        settings.screenshot.trigger = .fourFingerTap

        #expect(settings.owner(of: .fourFingerTap, excluding: .screenshot) == .playPause)
        settings.playPause.isEnabled = false
        #expect(settings.owner(of: .fourFingerTap, excluding: .screenshot) == nil)
    }

    @Test("Conflicting decoded gesture settings fail closed")
    func conflictingGestureSettingsFailClosed() {
        var settings = GestureSettings.default
        settings.playPause = .init(isEnabled: true, trigger: .fourFingerTap)
        settings.screenshot = .init(isEnabled: true, trigger: .fourFingerTap)
        let snapshot = RuntimeSnapshot(configuration: .init(gestureSettings: settings))

        #expect(settings.conflictingFeatures == [.playPause, .screenshot])
        #expect(snapshot.matchGesture(.fourFingerTap) == nil)
    }

    @Test("Legacy gestures and unsafe continuous actions are rejected")
    func gestureContractValidation() {
        let legacy = Mapping(
            name: "Legacy swipe",
            trigger: .init(kind: .swipeUp),
            action: .init(kind: .volumeUp, value: "")
        )
        let unsafeContinuousAction = Mapping(
            name: "Repeated URL",
            trigger: .init(kind: .fourFingerSwipeUp),
            action: .init(kind: .openURL, value: "https://example.com")
        )

        #expect(MappingValidator.validate(legacy).contains(.unsupportedTrackpadGesture))
        #expect(
            MappingValidator.validate(unsafeContinuousAction).contains(.continuousSwipeRequiresVolumeAction)
        )
    }

    @Test("Duplicate enabled triggers fail closed instead of choosing one")
    func duplicateTriggersFailClosed() {
        let first = Mapping(
            name: "First",
            isEnabled: true,
            trigger: .init(kind: .fourFingerTap),
            action: .init(kind: .toggleMute, value: "")
        )
        let second = Mapping(
            name: "Second",
            isEnabled: true,
            trigger: .init(kind: .fourFingerTap),
            action: .init(kind: .volumeUp, value: "")
        )
        let conflicts = MappingCollectionValidator.conflictingMappingIDs(in: [first, second])
        let snapshot = RuntimeSnapshot(configuration: .init(mappings: [first, second]))

        #expect(conflicts == [first.id, second.id])
        #expect(snapshot.matchGesture(.fourFingerTap) == nil)
    }

    @Test("Repository persists atomically and ignores stale revisions")
    func repositoryPersistence() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileURL = directory.appendingPathComponent("configuration.json")
        let repository = ConfigurationRepository(fileURL: fileURL)
        defer { try? FileManager.default.removeItem(at: directory) }

        let newer = KeyFlowConfiguration(revision: 2, mappings: [Mapping(name: "Newer")])
        let stale = KeyFlowConfiguration(revision: 1, mappings: [Mapping(name: "Stale")])
        try await repository.save(newer)
        try await repository.save(stale)

        let loaded = try await repository.load()
        #expect(loaded.revision == 2)
        #expect(loaded.mappings.first?.name == "Newer")

        let fileMode = try #require(
            FileManager.default.attributesOfItem(atPath: fileURL.path)[.posixPermissions] as? NSNumber
        )
        let directoryMode = try #require(
            FileManager.default.attributesOfItem(atPath: directory.path)[.posixPermissions] as? NSNumber
        )
        #expect(fileMode.intValue & 0o777 == 0o600)
        #expect(directoryMode.intValue & 0o777 == 0o700)
    }

    @Test("Repository persists migrations and retains the pre-migration backup")
    func repositoryPersistsMigration() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileURL = directory.appendingPathComponent("configuration.json")
        let repository = ConfigurationRepository(fileURL: fileURL)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(
            """
            {
              "schemaVersion": 17,
              "revision": 41,
              "mappings": []
            }
            """.utf8
        ).write(to: fileURL)

        let loaded = try await repository.load()
        let persisted = try JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [String: Any]
        let backupURL =
            directory
            .appendingPathComponent("Backups")
            .appendingPathComponent("configuration-s0000000001-r0000000041-schema17.json")
        let backup = try JSONSerialization.jsonObject(with: Data(contentsOf: backupURL)) as? [String: Any]

        #expect(loaded.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(persisted?["schemaVersion"] as? Int == KeyFlowConfiguration.currentSchemaVersion)
        #expect(backup?["schemaVersion"] as? Int == 17)
        let backupMode = try #require(
            FileManager.default.attributesOfItem(atPath: backupURL.path)[.posixPermissions] as? NSNumber
        )
        #expect(backupMode.intValue & 0o777 == 0o600)
    }

    @Test("Repository rejects configurations from a newer schema")
    func repositoryRejectsFutureSchema() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileURL = directory.appendingPathComponent("configuration.json")
        let repository = ConfigurationRepository(fileURL: fileURL)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let futureVersion = KeyFlowConfiguration.currentSchemaVersion + 1
        let data = Data("{\"schemaVersion\":\(futureVersion),\"revision\":0,\"mappings\":[]}".utf8)
        try data.write(to: fileURL)

        await #expect(throws: ConfigurationMigrationError.self) {
            _ = try await repository.load()
        }
    }

    @Test("Actions requiring configuration reject whitespace values")
    func requiredActionValues() {
        for kind in [ActionKind.openURL, .launchApplication, .typeText] {
            let mapping = Mapping(
                name: "Required value",
                trigger: .init(kind: .fourFingerTap),
                action: .init(kind: kind, value: "   ")
            )
            let expectedError: MappingValidationError =
                kind == .launchApplication ? .missingApplication : .missingActionValue
            #expect(MappingValidator.validate(mapping).contains(expectedError))
        }
    }

    @Test("Window switcher mappings require the interactive horizontal trigger")
    func windowSwitcherValidation() {
        let valid = Mapping(
            name: "Windows",
            trigger: .init(kind: .fourFingerHorizontalSwipe),
            action: .init(kind: .windowSwitcher, value: "")
        )
        #expect(MappingValidator.validate(valid).isEmpty)

        var wrongTrigger = valid
        wrongTrigger.trigger.kind = .fourFingerTap
        #expect(MappingValidator.validate(wrongTrigger).contains(.windowSwitcherRequiresHorizontalSwipe))

        var wrongAction = valid
        wrongAction.action.kind = .toggleMute
        #expect(MappingValidator.validate(wrongAction).contains(.horizontalSwipeRequiresWindowSwitcher))
    }

    @Test("Window selection follows finger direction and stops at the layout edges")
    func windowSelection() {
        #expect(WindowSelectionResolver.index(translationX: 0, windowCount: 4, initialIndex: 2) == 2)
        #expect(WindowSelectionResolver.index(translationX: -0.06, windowCount: 4, initialIndex: 2) == 1)
        #expect(WindowSelectionResolver.index(translationX: -0.14, windowCount: 4, initialIndex: 2) == 0)
        #expect(WindowSelectionResolver.index(translationX: 0.06, windowCount: 4, initialIndex: 2) == 3)
        #expect(WindowSelectionResolver.index(translationX: 0.31, windowCount: 4, initialIndex: 2) == 3)
    }

    @Test("Schema one configurations migrate to the current schema")
    func configurationMigration() throws {
        let mappingID = UUID()
        let json = """
            {
              "schemaVersion": 1,
              "revision": 3,
              "mappings": [{
                "id": "\(mappingID.uuidString)",
                "name": "Migrated",
                "isEnabled": false,
                "trigger": {"kind":"fourFingerTap","modifiers":0},
                "action": {"kind":"toggleMute","value":""},
                "consumesKeyboardInput": true,
                "createdAt": "2026-07-14T12:00:00Z",
                "updatedAt": "2026-07-14T12:00:00Z"
              }]
            }
            """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let migrated = try ConfigurationMigrator.decode(Data(json.utf8), using: decoder)

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.revision == 3)
        #expect(migrated.mappings.first?.id == mappingID)
        #expect(migrated.windowSwitcherPreferences == .default)
    }

    @Test("Schema three gesture mappings migrate to fixed feature settings")
    func gestureSettingsMigration() throws {
        let firstID = UUID()
        let secondID = UUID()
        let json = """
            {
              "schemaVersion": 3,
              "revision": 9,
              "mappings": [
                {
                  "id": "\(firstID.uuidString)",
                  "name": "Volume",
                  "isEnabled": true,
                  "trigger": {"kind":"fourFingerSwipeUp","modifiers":0},
                  "action": {"kind":"volumeUp","value":""},
                  "consumesKeyboardInput": true,
                  "createdAt": "2026-07-14T12:00:00Z",
                  "updatedAt": "2026-07-14T12:00:00Z"
                },
                {
                  "id": "\(secondID.uuidString)",
                  "name": "Windows",
                  "isEnabled": true,
                  "trigger": {"kind":"fourFingerHorizontalSwipe","modifiers":0},
                  "action": {"kind":"windowSwitcher","value":""},
                  "consumesKeyboardInput": true,
                  "createdAt": "2026-07-14T12:00:00Z",
                  "updatedAt": "2026-07-14T12:00:00Z"
                }
              ]
            }
            """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let migrated = try ConfigurationMigrator.decode(Data(json.utf8), using: decoder)

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.gestureSettings.volumeAdjustment.isEnabled)
        #expect(migrated.gestureSettings.volumeAdjustment.trigger == .fourFinger)
        #expect(migrated.gestureSettings.interactiveWindowSwitcherEnabled)
        #expect(migrated.mappings.count == 2)
    }

    @Test("Schema four migrates three-finger volume and supplies mute defaults")
    func schemaFourGestureSettingsMigration() throws {
        let json = """
            {
              "schemaVersion": 4,
              "revision": 10,
              "mappings": [],
              "gestureSettings": {
                "volumeAdjustment": {"isEnabled":true,"trigger":"threeFinger"},
                "playPause": {"isEnabled":false,"trigger":"fourFingerTap"},
                "screenshot": {"isEnabled":false,"trigger":"threeFingerClick"},
                "customScreenshot": {"isEnabled":false,"trigger":"fiveFingerClick"},
                "interactiveWindowSwitcherEnabled": false
              }
            }
            """

        let migrated = try ConfigurationMigrator.decode(Data(json.utf8), using: JSONDecoder())

        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.gestureSettings.volumeAdjustment.isEnabled)
        #expect(migrated.gestureSettings.volumeAdjustment.trigger == .fourFinger)
        #expect(!migrated.gestureSettings.mute.isEnabled)
        #expect(migrated.gestureSettings.mute.trigger == .fiveFingerTap)
        #expect(!migrated.gestureSettings.screenshotStorage.saveAdditionalCopy)
        #expect(migrated.gestureSettings.screenshotStorage.mode == .systemDefault)
    }

    @Test("Repository recovers the newest valid backup when the primary file is corrupt")
    func repositoryRecovery() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileURL = directory.appendingPathComponent("configuration.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let writer = ConfigurationRepository(fileURL: fileURL)
        try await writer.save(.init(revision: 1, mappings: [Mapping(name: "Recover me")]))
        try await writer.save(.init(revision: 2, mappings: [Mapping(name: "Current")]))
        try Data("corrupt".utf8).write(to: fileURL, options: .atomic)

        let reader = ConfigurationRepository(fileURL: fileURL)
        let recovered = try await reader.load()

        #expect(recovered.revision == 1)
        #expect(recovered.mappings.first?.name == "Recover me")

        let repaired = try await ConfigurationRepository(fileURL: fileURL).load()
        #expect(repaired == recovered)

        try await reader.save(.init(revision: 3, mappings: [Mapping(name: "After recovery")]))
        let savedAfterRecovery = try await ConfigurationRepository(fileURL: fileURL).load()
        #expect(savedAfterRecovery.revision == 3)
        #expect(savedAfterRecovery.mappings.first?.name == "After recovery")
    }
}
