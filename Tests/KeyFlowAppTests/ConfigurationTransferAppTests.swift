import AppKit
import Foundation
import KeyFlowCore
import SwiftUI
import Testing

@testable import KeyFlowApp

@MainActor
@Suite("Backups and Transfer", .serialized)
struct ConfigurationTransferAppTests {
    private func exportedShortcut() throws -> Data {
        let mapping = Mapping(
            name: "Open Mail",
            isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: 46, modifiers: [.command, .option]),
            action: .init(kind: .launchApplication, value: "com.apple.mail")
        )
        return try ConfigurationExporter.export(
            KeyFlowConfiguration(mappings: [mapping]), sections: [.mappings], appVersion: "0.4.0")
    }

    @Test("An import is planned, merged turned off as one change, and announced")
    func mergeThroughModel() async throws {
        let model = await makeRenderModel()
        let before = model.revision
        let plan = try await model.planImport(try exportedShortcut())
        #expect(plan.count(.new) == 1)
        try await model.applyImport(plan, mode: .merge)
        #expect(model.mappings.contains { $0.name == "Open Mail" && !$0.isEnabled })
        #expect(model.revision == before + 1)
        #expect(model.configurationNotice?.contains("turned off") == true)
        let exported = try model.exportConfiguration(sections: [.mappings])
        #expect(String(decoding: exported, as: UTF8.self).contains("Open Mail"))
        #expect(await model.configurationArchives().isEmpty)
        #expect(await model.configurationArchiveURL(id: "Backups/x.json") == nil)
        await model.trashConfigurationArchive(id: "missing")
        #expect(model.errorMessage != nil)
    }

    @Test("Archive and import wording covers every kind and disposition")
    func presentation() {
        let kinds: [ConfigurationArchiveDescriptor.Kind] = [.routine, .preMigration, .corrupt, .replaced, .reset]
        #expect(Set(kinds.map(ConfigurationArchivePresentation.badge(for:))).count == kinds.count)
        let archive = ConfigurationArchiveDescriptor(
            id: "Backups/a.json", kind: .routine, date: .now, schemaVersion: 25, revision: 3, mappingCount: 1,
            customGestureCount: 2, isDecodable: true)
        #expect(ConfigurationArchivePresentation.detail(for: archive) == "1 shortcut, 2 custom gestures")
        let damaged = ConfigurationArchiveDescriptor(
            id: "configuration.corrupt-x.json", kind: .corrupt, date: .now, schemaVersion: nil, revision: nil,
            mappingCount: nil, customGestureCount: nil, isDecodable: false)
        #expect(ConfigurationArchivePresentation.detail(for: damaged).contains("can't be read"))
        #expect(!ConfigurationArchivePresentation.title(for: archive).isEmpty)
        let dispositions: [ImportDisposition] = [.new, .identical, .conflictingTrigger, .unsupported]
        #expect(Set(dispositions.map(ImportPresentation.badge)).count == dispositions.count)
        #expect(ImportPresentation.tone(.new) == .positive)
        #expect(ImportPresentation.text(.gestureLimit(32)).contains("32"))
        #expect(ImportPresentation.text(.filePath("/x")).contains("/x"))
        #expect(ImportPresentation.text(.applicationPath("/A.app")).contains("/A.app"))
    }
}

/// Render checks run in the serial render pass (see Scripts/test.sh).
@MainActor
@Suite("Backups and Transfer rendering", .serialized)
struct ConfigurationTransferRenderTests {
    @Test("The page, the archive list, and the import preview render in every variant")
    func renders() async throws {
        let model = await makeRenderModel()
        let page = ConfigurationTransferView().environmentObject(model)
        let archives = [
            ConfigurationArchiveDescriptor(
                id: "Backups/a.json", kind: .routine, date: .now, schemaVersion: 25, revision: 3, mappingCount: 4,
                customGestureCount: 0, isDecodable: true),
            ConfigurationArchiveDescriptor(
                id: "configuration.replaced-x.json", kind: .replaced, date: .now, schemaVersion: 25, revision: 2,
                mappingCount: 1, customGestureCount: 1, isDecodable: true),
        ]
        let list = ConfigurationArchiveList(
            archives: archives, onRestore: { _ in }, onReveal: { _ in }, onTrash: { _ in })
        let empty = ConfigurationArchiveList(archives: [], onRestore: { _ in }, onReveal: { _ in }, onTrash: { _ in })
        let mapping = Mapping(
            name: "Open Safari", isEnabled: true,
            trigger: .init(kind: .keyboard, keyCode: 40, modifiers: [.command, .option]),
            action: .init(kind: .launchApplication, value: "/Applications/Safari.app"))
        let data = try ConfigurationExporter.export(
            .init(mappings: [mapping]), sections: [.mappings], appVersion: "0.4.0")
        let plan = try ConfigurationImportPlanner.plan(data, current: .init())
        let sheet = ImportPreviewSheet(plan: plan, canMerge: true) { _ in }
        for variant in renderVariants {
            for view in [AnyView(page), AnyView(list), AnyView(empty), AnyView(sheet)] {
                #expect(renderedFittingSize(of: view, size: variant.size, appearance: variant.appearance).height > 0)
            }
        }
    }
}
