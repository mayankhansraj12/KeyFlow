import Foundation

/// What importing one item would do.
public enum ImportDisposition: String, Equatable, Sendable {
    /// Added (turned off) when merging.
    case new
    /// Already present with the same trigger and action; skipped when merging.
    case identical
    /// Uses keys an existing shortcut already uses; added turned off when merging.
    case conflictingTrigger
    /// Can't be used by this version of KeyFlow; never imported.
    case unsupported
}

public struct ImportItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let disposition: ImportDisposition
}

/// Something in an import worth checking before applying it.
public enum ImportWarning: Equatable, Sendable {
    /// An Open Application action names an app by path, which may not exist here.
    case applicationPath(String)
    /// An Open File action targets a path, which may not exist here.
    case filePath(String)
    /// Some custom gestures were left out because KeyFlow holds at most this many.
    case gestureLimit(Int)
}

/// How an import is applied.
public enum ImportMode: String, CaseIterable, Sendable {
    /// Adds new shortcuts and gestures, turned off; keeps everything else.
    case merge
    /// Replaces the exported sections with the file's contents.
    case replace
}

/// A checked import, ready to preview. Nothing in it has run or been opened.
public struct ImportPlan: Sendable {
    public let sections: [ExportSection]
    public let exportedAt: Date
    public let appVersion: String
    public let imported: KeyFlowConfiguration
    public let mappingItems: [ImportItem]
    public let gestureItems: [ImportItem]
    public let warnings: [ImportWarning]

    public func count(_ disposition: ImportDisposition) -> Int {
        (mappingItems + gestureItems).count { $0.disposition == disposition }
    }
}

/// Plans and applies imports. Pure: reads only the bytes it is given and the
/// current configuration.
public enum ConfigurationImportPlanner {
    public static func plan(_ data: Data, current: KeyFlowConfiguration) throws -> ImportPlan {
        try ImportInputGuard.check(data)
        let decoder = KeyFlowTransferCoding.decoder()
        guard let envelope = try? decoder.decode(KeyFlowExportEnvelope.self, from: data) else {
            throw ConfigurationImportError.notAKeyFlowExport
        }
        guard envelope.format == KeyFlowExportEnvelope.formatIdentifier else {
            throw ConfigurationImportError.unsupportedFormat(envelope.format)
        }
        guard !envelope.sections.isEmpty else { throw ConfigurationImportError.noSections }
        let configurationData = try KeyFlowTransferCoding.encoder().encode(envelope.configuration)
        let imported: KeyFlowConfiguration
        do {
            imported = try ConfigurationMigrator.decode(configurationData, using: decoder)
        } catch let error as ConfigurationMigrationError {
            switch error {
            case let .unsupportedSchema(schema), let .invalidSchema(schema):
                throw ConfigurationImportError.unsupportedSchema(schema)
            }
        } catch {
            throw ConfigurationImportError.notAKeyFlowExport
        }
        guard imported.mappings.count <= ImportInputGuard.maximumMappings,
            imported.gestureSettings.customGestures.count <= ImportInputGuard.maximumCustomGestures
        else { throw ConfigurationImportError.tooManyItems }

        let sections = ExportSection.allCases.filter(envelope.sections.contains)
        let mappingItems = sections.contains(.mappings) ? classifyMappings(imported.mappings, current: current) : []
        let gestureItems =
            sections.contains(.gestures)
            ? classifyGestures(imported.gestureSettings.customGestures, current: current) : []
        return ImportPlan(
            sections: sections,
            exportedAt: envelope.exportedAt,
            appVersion: envelope.appVersion,
            imported: imported,
            mappingItems: mappingItems,
            gestureItems: gestureItems,
            warnings: warnings(for: imported, sections: sections, current: current)
        )
    }

    /// The configuration after applying `plan`. The caller bumps the revision
    /// and saves it; `makeID` supplies fresh identifiers for merged items.
    public static func apply(
        _ plan: ImportPlan,
        to current: KeyFlowConfiguration,
        mode: ImportMode,
        makeID: () -> UUID = UUID.init
    ) -> KeyFlowConfiguration {
        var result = current
        switch mode {
        case .merge:
            let importable = Set(
                plan.mappingItems.filter { $0.disposition == .new || $0.disposition == .conflictingTrigger }.map(\.id))
            for mapping in plan.imported.mappings where importable.contains(mapping.id) {
                var copy = mapping
                copy.id = makeID()
                copy.isEnabled = false
                result.mappings.append(copy)
            }
            let newGestures = Set(plan.gestureItems.filter { $0.disposition == .new }.map(\.id))
            var order = (result.gestureSettings.customGestures.map(\.userOrder).max() ?? -1) + 1
            for definition in plan.imported.gestureSettings.customGestures where newGestures.contains(definition.id) {
                guard result.gestureSettings.customGestures.count < CompiledGestureSnapshot.maximumGestureCount
                else { break }
                result.gestureSettings.customGestures.append(retestable(definition, id: makeID(), order: order))
                order += 1
            }
        case .replace:
            if plan.sections.contains(.mappings) {
                result.mappings = plan.imported.mappings
            }
            if plan.sections.contains(.gestures) {
                var settings = plan.imported.gestureSettings
                settings.calibrationProfile = current.gestureSettings.calibrationProfile
                settings.screenshotStorage.customFolderPath = current.gestureSettings.screenshotStorage.customFolderPath
                settings.customGestures = Array(
                    settings.customGestures.prefix(CompiledGestureSnapshot.maximumGestureCount))
                result.gestureSettings = settings
            }
            if plan.sections.contains(.windowSwitcher) {
                result.windowSwitcherPreferences = plan.imported.windowSwitcherPreferences
            }
            if plan.sections.contains(.applicationPreferences) {
                var preferences = plan.imported.applicationPreferences
                // Imports never grant link access: the switch stays as it is
                // here, and no imported sequence may be run by links.
                preferences.automation.externalTriggersEnabled =
                    current.applicationPreferences.automation.externalTriggersEnabled
                for index in preferences.automation.sequences.indices {
                    preferences.automation.sequences[index].allowsExternalTrigger = false
                }
                result.applicationPreferences = preferences
            }
        }
        return result
    }

    // MARK: - Classification

    static func classifyMappings(_ mappings: [Mapping], current: KeyFlowConfiguration) -> [ImportItem] {
        mappings.map { mapping in
            let disposition: ImportDisposition
            if current.mappings.contains(where: { sameRule($0, mapping) }) {
                disposition = .identical
            } else if !isUsable(mapping) {
                disposition = .unsupported
            } else if current.mappings.contains(where: { sameTrigger($0, mapping) }) {
                disposition = .conflictingTrigger
            } else {
                disposition = .new
            }
            return ImportItem(id: mapping.id, name: mapping.name, disposition: disposition)
        }
    }

    static func classifyGestures(_ definitions: [CustomGestureDefinition], current: KeyFlowConfiguration)
        -> [ImportItem]
    {
        definitions.map { definition in
            let disposition: ImportDisposition
            if definition.qualification.state == .unsupported || !CustomGestureValidator.validate(definition).isEmpty {
                disposition = .unsupported
            } else if current.gestureSettings.customGestures.contains(where: {
                $0.stages == definition.stages && $0.fingerRange == definition.fingerRange
                    && $0.activation == definition.activation && $0.action == definition.action
            }) {
                disposition = .identical
            } else {
                disposition = .new
            }
            return ImportItem(id: definition.id, name: definition.displayName, disposition: disposition)
        }
    }

    private static func isUsable(_ mapping: Mapping) -> Bool {
        let errors = MappingValidator.validate(mapping)
        // A shortcut whose app or keys are still missing imports as a draft.
        return errors.allSatisfy { [.missingApplication, .missingKeyCode, .missingKeystroke].contains($0) }
    }

    /// Whether both use the same keys. A tap and a double tap of one modifier do.
    private static func sameTrigger(_ lhs: Mapping, _ rhs: Mapping) -> Bool {
        lhs.trigger.kind == rhs.trigger.kind && lhs.trigger.keyCode == rhs.trigger.keyCode
            && lhs.trigger.modifiers.intersection(.supportedMask) == rhs.trigger.modifiers.intersection(.supportedMask)
    }

    private static func sameRule(_ lhs: Mapping, _ rhs: Mapping) -> Bool {
        sameTrigger(lhs, rhs) && lhs.trigger.tapCount == rhs.trigger.tapCount && lhs.action == rhs.action
            && lhs.consumesKeyboardInput == rhs.consumesKeyboardInput
            && (lhs.repeatsWhileHeld ?? false) == (rhs.repeatsWhileHeld ?? false)
    }

    /// A merged gesture is turned off and must pass Test Lab on this Mac.
    private static func retestable(_ definition: CustomGestureDefinition, id: UUID, order: Int)
        -> CustomGestureDefinition
    {
        var copy = definition
        copy.id = id
        copy.isEnabled = false
        copy.userOrder = order
        if copy.qualification.state == .qualified {
            copy.qualification.state = .needsRetest
        }
        return copy
    }

    private static func warnings(
        for imported: KeyFlowConfiguration,
        sections: [ExportSection],
        current: KeyFlowConfiguration
    ) -> [ImportWarning] {
        var warnings: [ImportWarning] = []
        var actions: [ActionDefinition] = []
        if sections.contains(.mappings) { actions += imported.mappings.map(\.action) }
        if sections.contains(.gestures) {
            actions += imported.gestureSettings.customGestures.compactMap {
                guard case let .supported(action)? = $0.action else { return nil }
                return action
            }
        }
        for action in actions {
            let value = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if action.kind == .launchApplication, value.hasPrefix("/") {
                warnings.append(.applicationPath(value))
            } else if action.kind == .openFile, !value.isEmpty {
                warnings.append(.filePath(value))
            }
        }
        let room = CompiledGestureSnapshot.maximumGestureCount - current.gestureSettings.customGestures.count
        if sections.contains(.gestures), imported.gestureSettings.customGestures.count > max(room, 0) {
            warnings.append(.gestureLimit(CompiledGestureSnapshot.maximumGestureCount))
        }
        return warnings
    }
}
