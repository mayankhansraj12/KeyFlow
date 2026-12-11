import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Configuration export and import")
struct ConfigurationTransferTests {
    private func shortcut(_ name: String, keyCode: UInt16 = 40, app: String = "com.apple.Safari", enabled: Bool = true)
        -> Mapping
    {
        Mapping(
            name: name,
            isEnabled: enabled,
            trigger: .init(kind: .keyboard, keyCode: keyCode, modifiers: [.command, .option]),
            action: .init(kind: .launchApplication, value: app)
        )
    }

    private func gesture(_ name: String, direction: GestureTranslationDirection = .right) -> CustomGestureDefinition {
        CustomGestureDefinition(
            isEnabled: true,
            displayName: name,
            fingerRange: CustomGestureFingerRange(minimum: 4, maximum: 4),
            stages: [
                CustomGestureStage(
                    primitive: .translation(
                        direction: direction, activationDistance: 0.06, minimumDirectionalAlignment: 0.88)
                )
            ],
            action: .supported(ActionDefinition(kind: .toggleMute, value: "")),
            qualification: CustomGestureQualification(state: .qualified, testedSampleCount: 6)
        )
    }

    private func source() -> KeyFlowConfiguration {
        var configuration = KeyFlowConfiguration(revision: 9, mappings: [shortcut("Open Safari")])
        configuration.gestureSettings.customGestures = [gesture("Swipe Right")]
        configuration.gestureSettings.screenshotStorage.customFolderPath = "/Users/someone/Shots"
        configuration.gestureSettings.calibrationProfile = nil
        configuration.applicationPreferences.emergencyPauseEnabled = false
        return configuration
    }

    @Test("Exports omit machine-specific data and unselected sections")
    func exportContents() throws {
        let data = try ConfigurationExporter.export(
            source(), sections: [.gestures, .mappings], appVersion: "0.4.0", now: Date(timeIntervalSince1970: 0))
        let envelope = try KeyFlowTransferCoding.decoder().decode(KeyFlowExportEnvelope.self, from: data)
        #expect(envelope.format == KeyFlowExportEnvelope.formatIdentifier)
        #expect(envelope.sections == [.mappings, .gestures])
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("/Users/someone/Shots"))
        #expect(!text.contains("calibrationProfile\" : {"))
        let portable = ConfigurationExporter.portableConfiguration(source(), sections: [.mappings])
        #expect(portable.revision == 0)
        #expect(portable.gestureSettings.customGestures.isEmpty)
        #expect(portable.applicationPreferences == .default)
        #expect(
            ConfigurationExporter.suggestedFileName(
                on: Date(timeIntervalSince1970: 0), calendar: Calendar(identifier: .gregorian)
            )
            .hasPrefix("KeyFlow Export 19"))
    }

    @Test("The guard refuses oversized and deeply nested files before decoding")
    func inputGuard() {
        let tooBig = Data(count: ImportInputGuard.maximumBytes + 1)
        #expect(throws: ConfigurationImportError.fileTooLarge) { try ImportInputGuard.check(tooBig) }
        let deep = Data((String(repeating: "[", count: 33) + String(repeating: "]", count: 33)).utf8)
        #expect(throws: ConfigurationImportError.nestedTooDeeply) { try ImportInputGuard.check(deep) }
        let shallow = Data(#"{"a":"[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[","b":[1,{"c":2}]}"#.utf8)
        #expect(ImportInputGuard.nestingDepth(of: shallow) == 3)
        #expect(throws: ConfigurationImportError.notAKeyFlowExport) {
            _ = try ConfigurationImportPlanner.plan(Data("{}".utf8), current: .init())
        }
        for error in [
            ConfigurationImportError.fileTooLarge, .nestedTooDeeply, .notAKeyFlowExport, .tooManyItems, .noSections,
            .unsupportedFormat("x"), .unsupportedSchema(99),
        ] {
            #expect(error.errorDescription?.isEmpty == false)
        }
    }

    @Test("Each item is classified as new, identical, conflicting, or unsupported")
    func classification() throws {
        var exported = source()
        exported.mappings += [
            shortcut("Same keys, other app", app: "com.apple.Mail"),
            shortcut("Fresh", keyCode: 41),
            Mapping(
                name: "Retired", isEnabled: true,
                trigger: .init(kind: .keyboard, keyCode: 42, modifiers: [.command, .option]),
                action: .init(kind: .openURL, value: "https://example.com")),
        ]
        exported.gestureSettings.customGestures.append(gesture("Swipe Left", direction: .left))
        let data = try ConfigurationExporter.export(exported, sections: ExportSection.allCases, appVersion: "0.4.0")
        let plan = try ConfigurationImportPlanner.plan(data, current: source())
        #expect(plan.mappingItems.map(\.disposition) == [.identical, .conflictingTrigger, .new, .unsupported])
        #expect(plan.gestureItems.map(\.disposition) == [.identical, .new])
        #expect(plan.count(.new) == 2)
        #expect(plan.appVersion == "0.4.0")
    }

    @Test("Merging adds new items turned off with fresh identifiers; gestures need a retest")
    func merge() throws {
        var exported = KeyFlowConfiguration(mappings: [shortcut("Fresh", keyCode: 41)])
        exported.gestureSettings.customGestures = [gesture("Swipe Left", direction: .left)]
        let data = try ConfigurationExporter.export(exported, sections: [.mappings, .gestures], appVersion: "0.4.0")
        let current = source()
        let plan = try ConfigurationImportPlanner.plan(data, current: current)
        let merged = ConfigurationImportPlanner.apply(plan, to: current, mode: .merge)
        #expect(merged.mappings.count == 2)
        let added = try #require(merged.mappings.last)
        #expect(!added.isEnabled)
        #expect(added.id != exported.mappings[0].id)
        let addedGesture = try #require(merged.gestureSettings.customGestures.last)
        #expect(!addedGesture.isEnabled)
        #expect(addedGesture.qualification.state == .needsRetest)
        #expect(addedGesture.id != exported.gestureSettings.customGestures[0].id)
        #expect(merged.applicationPreferences == current.applicationPreferences)
        #expect(merged.revision == current.revision)
    }

    @Test("Replacing swaps only the exported sections and keeps calibration and the folder")
    func replace() throws {
        var exported = KeyFlowConfiguration(mappings: [shortcut("Imported", keyCode: 41)])
        exported.applicationPreferences.menuBarIconStyle = .keyboard
        let data = try ConfigurationExporter.export(
            exported, sections: [.mappings, .applicationPreferences, .gestures], appVersion: "0.4.0")
        let current = source()
        let plan = try ConfigurationImportPlanner.plan(data, current: current)
        let replaced = ConfigurationImportPlanner.apply(plan, to: current, mode: .replace)
        #expect(replaced.mappings.map(\.name) == ["Imported"])
        #expect(replaced.applicationPreferences.menuBarIconStyle == .keyboard)
        #expect(replaced.gestureSettings.customGestures.isEmpty)
        #expect(replaced.gestureSettings.screenshotStorage.customFolderPath == "/Users/someone/Shots")
        #expect(replaced.windowSwitcherPreferences == current.windowSwitcherPreferences)
    }

    @Test("Unknown formats, empty sections, and future or invalid schemas are refused")
    func refusals() throws {
        func envelope(
            format: String = KeyFlowExportEnvelope.formatIdentifier, sections: [ExportSection] = [.mappings],
            schema: Int
        )
            throws -> Data
        {
            try KeyFlowTransferCoding.encoder().encode(
                KeyFlowExportEnvelope(
                    format: format, exportedAt: .now, appVersion: "9.9", sections: sections,
                    configuration: .object([
                        "schemaVersion": .integer(Int64(schema)), "revision": .integer(0), "mappings": .array([]),
                    ])))
        }
        #expect(throws: ConfigurationImportError.unsupportedSchema(KeyFlowConfiguration.currentSchemaVersion + 1)) {
            _ = try ConfigurationImportPlanner.plan(
                try envelope(schema: KeyFlowConfiguration.currentSchemaVersion + 1), current: .init())
        }
        #expect(throws: ConfigurationImportError.unsupportedSchema(0)) {
            _ = try ConfigurationImportPlanner.plan(try envelope(schema: 0), current: .init())
        }
        #expect(throws: ConfigurationImportError.unsupportedFormat("keyflow-export-v9")) {
            _ = try ConfigurationImportPlanner.plan(
                try envelope(format: "keyflow-export-v9", schema: 25), current: .init())
        }
        #expect(throws: ConfigurationImportError.noSections) {
            _ = try ConfigurationImportPlanner.plan(try envelope(sections: [], schema: 25), current: .init())
        }
        let older = try ConfigurationImportPlanner.plan(try envelope(schema: 24), current: .init())
        #expect(older.imported.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
    }

    @Test("Paths that may not exist on this Mac are flagged, and nothing is opened")
    func warnings() throws {
        let exported = KeyFlowConfiguration(mappings: [
            shortcut("By path", keyCode: 41, app: "/Applications/Example.app"),
            Mapping(
                name: "File", isEnabled: true,
                trigger: .init(kind: .keyboard, keyCode: 42, modifiers: [.command, .option]),
                action: .init(kind: .openFile, value: "/Users/someone/Notes.txt")),
        ])
        let data = try ConfigurationExporter.export(exported, sections: [.mappings], appVersion: "0.4.0")
        let plan = try ConfigurationImportPlanner.plan(data, current: .init())
        #expect(
            plan.warnings == [.applicationPath("/Applications/Example.app"), .filePath("/Users/someone/Notes.txt")])
        #expect(ExportSection.allCases.allSatisfy { !$0.displayName.isEmpty })
    }
}

@Suite("Importing sequences")
struct SequenceImportTests {
    @Test("Replacing preferences imports sequences without link access")
    func importsNeverGrantLinks() throws {
        var exported = KeyFlowConfiguration()
        exported.applicationPreferences.automation = AutomationSettings(
            sequences: [
                ActionSequence(
                    name: "Remote", steps: [ActionStep(action: .init(kind: .playPause, value: ""))],
                    allowsExternalTrigger: true)
            ],
            externalTriggersEnabled: true
        )
        let data = try ConfigurationExporter.export(exported, sections: [.applicationPreferences], appVersion: "0.6.0")
        let plan = try ConfigurationImportPlanner.plan(data, current: .init())
        let replaced = ConfigurationImportPlanner.apply(plan, to: .init(), mode: .replace)
        #expect(replaced.applicationPreferences.automation.sequences.map(\.name) == ["Remote"])
        #expect(!replaced.applicationPreferences.automation.externalTriggersEnabled)
        #expect(replaced.applicationPreferences.automation.sequences.allSatisfy { !$0.allowsExternalTrigger })
    }
}

@Suite("Configuration archives")
struct ConfigurationArchiveTests {
    @Test("Backups and set-aside files are listed, restored, and only set-aside files can be trashed")
    func archives() async throws {
        let fixture = try ConfigurationStorageFixture()
        defer { fixture.remove() }
        let repository = ConfigurationRepository(fileURL: fixture.fileURL, minimumBackupInterval: 3_600)
        try await repository.save(.init(revision: 1, mappings: [Mapping(name: "First")]))
        try await repository.save(.init(revision: 2, mappings: [Mapping(name: "Second"), Mapping(name: "Third")]))
        try await repository.save(.init(revision: 3, mappings: []))
        var archives = await repository.listArchives()
        #expect(archives.count == 1)
        try await repository.backUpNow()
        archives = await repository.listArchives()
        #expect(archives.count == 2)
        #expect(archives.allSatisfy { $0.kind == .routine && $0.isDecodable && !$0.isTrashable })
        #expect(Set(archives.compactMap(\.mappingCount)) == [1, 0])

        let first = try #require(archives.first { $0.mappingCount == 1 })
        let report = try await repository.restoreArchive(id: first.id)
        #expect(report.configuration.mappings.map(\.name) == ["First"])
        #expect(report.configuration.revision > 3)
        archives = await repository.listArchives()
        let replaced = try #require(archives.first { $0.kind == .replaced })
        #expect(replaced.isTrashable)
        #expect(await repository.archiveURL(id: replaced.id) != nil)
        #expect(await repository.archiveURL(id: "../outside.json") == nil)
        await #expect(throws: ConfigurationStoreError.noBackupAvailable) {
            try await repository.trashArchive(id: first.id)
        }
        try await repository.trashArchive(id: replaced.id)
        #expect(await repository.listArchives().contains { $0.id == replaced.id } == false)
        await #expect(throws: ConfigurationStoreError.noBackupAvailable) {
            _ = try await repository.restoreArchive(id: "missing.json")
        }
    }
}
