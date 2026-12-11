import Foundation
import Testing

@testable import KeyFlowCore

@Suite("Sequences, Insert Text, and links")
struct AutomationCoreTests {
    private func step(_ kind: ActionKind, _ value: String = "", delay: Int = 0) -> ActionStep {
        ActionStep(action: ActionDefinition(kind: kind, value: value), delayBeforeMilliseconds: delay)
    }

    @Test("Sequences need a name, one to 16 runnable steps, and bounded waits")
    func validation() {
        let good = ActionSequence(name: "Morning", steps: [step(.playPause), step(.insertText, "Hi", delay: 500)])
        #expect(ActionSequenceValidator.validate(good).isEmpty)
        #expect(ActionSequenceValidator.validate(ActionSequence(name: " ", steps: [])) == [.missingName, .noSteps])
        let long = ActionSequence(
            name: String(repeating: "a", count: 65), steps: Array(repeating: step(.playPause), count: 17))
        #expect(ActionSequenceValidator.validate(long).contains(.nameTooLong))
        #expect(ActionSequenceValidator.validate(long).contains(.tooManySteps))
        let waits = ActionSequence(name: "Waits", steps: Array(repeating: step(.playPause, delay: 9_000), count: 4))
        #expect(ActionSequenceValidator.validate(waits) == [.totalDelayTooLong])
        let tooLong = ActionSequence(name: "Wait", steps: [step(.playPause, delay: 10_001)])
        #expect(ActionSequenceValidator.validate(tooLong) == [.delayOutOfRange(step: 0)])
        let nested = ActionSequence(
            name: "Nested", steps: [step(.runSequence, UUID().uuidString), step(.windowSwitcher)])
        #expect(ActionSequenceValidator.validate(nested) == [.unsupportedStep(step: 0), .unsupportedStep(step: 1)])
        let empty = ActionSequence(name: "Empty text", steps: [step(.insertText)])
        #expect(ActionSequenceValidator.validate(empty) == [.invalidStep(step: 0, .invalidText)])
        for issue in [
            ActionSequenceIssue.missingName, .nameTooLong, .noSteps, .tooManySteps, .totalDelayTooLong,
            .delayOutOfRange(step: 1), .unsupportedStep(step: 1), .invalidStep(step: 0, .invalidText),
        ] {
            #expect(!issue.message.isEmpty)
        }
    }

    @Test("Run Sequence and Insert Text join the catalog without allowing nesting")
    func catalog() {
        #expect(ActionCatalog.allows(.runSequence, in: .keyboard))
        #expect(!ActionCatalog.allows(.runSequence, in: .sequenceStep))
        #expect(ActionCatalog.allows(.insertText, in: .sequenceStep))
        #expect(!ActionCatalog.allows(.windowSwitcher, in: .sequenceStep))
        #expect(ActionArgumentValidator.issue(for: .init(kind: .runSequence, value: "nope")) == .missingActionValue)
        #expect(ActionArgumentValidator.issue(for: .init(kind: .runSequence, value: UUID().uuidString)) == nil)
        let tooMuch = String(repeating: "x", count: InsertTextChunker.maximumLength + 1)
        #expect(ActionArgumentValidator.issue(for: .init(kind: .insertText, value: tooMuch)) == .invalidText)
    }

    @Test("Only three link forms are accepted, with no extra data")
    func links() throws {
        let id = UUID()
        #expect(ExternalTriggerCommand(url: try #require(URL(string: "keyflow://run/\(id.uuidString)"))) == .run(id))
        #expect(ExternalTriggerCommand(url: try #require(URL(string: "KEYFLOW://pause"))) == .pause)
        #expect(ExternalTriggerCommand(url: try #require(URL(string: "keyflow://resume"))) == .resume)
        for rejected in [
            "keyflow://run/not-a-uuid", "keyflow://run/\(id.uuidString)?text=hi", "keyflow://run/\(id.uuidString)/x",
            "keyflow://pause#now", "keyflow://user@pause", "keyflow://pause:80", "keyflow://type/hello",
            "https://run/\(id.uuidString)", "keyflow:pause",
        ] {
            #expect(ExternalTriggerCommand(url: try #require(URL(string: rejected))) == nil, "\(rejected)")
        }
        #expect(ExternalTriggerCommand.runURL(for: id) == "keyflow://run/\(id.uuidString)")
    }

    @Test("The rate limiter accepts five links per rolling second")
    func rateLimit() {
        var limiter = ExternalTriggerRateLimiter()
        var accepted: [Bool] = []
        for index in 0..<7 { accepted.append(limiter.accept(at: Double(index) * 0.1)) }
        #expect(accepted == [true, true, true, true, true, false, false])
        let later = limiter.accept(at: 1.05)
        #expect(later)
    }

    @Test("Text is chunked without splitting characters")
    func chunking() {
        #expect(InsertTextChunker.chunks(of: "") == [])
        #expect(InsertTextChunker.chunks(of: "Hello") == ["Hello"])
        let family = "👨‍👩‍👧‍👦"
        let chunks = InsertTextChunker.chunks(of: String(repeating: family, count: 3), maximumUnits: 20)
        #expect(chunks.allSatisfy { $0.count == 1 || $0.utf16.count <= 20 })
        #expect(chunks.joined() == String(repeating: family, count: 3))
        let accents = String(repeating: "e\u{0301}", count: 30)
        let accentChunks = InsertTextChunker.chunks(of: accents)
        #expect(accentChunks.joined() == accents)
        #expect(accentChunks.allSatisfy { $0.utf16.count <= InsertTextChunker.maximumUnits })
    }

    @Test("Automation settings decode older files with links off and cap sequences")
    func settings() throws {
        let decoded = try JSONDecoder().decode(AutomationSettings.self, from: Data("{}".utf8))
        #expect(decoded == .default)
        #expect(!decoded.externalTriggersEnabled)
        let migrated = try ConfigurationMigrator.decode(
            Data(#"{"schemaVersion":26,"revision":1,"mappings":[]}"#.utf8), using: JSONDecoder())
        #expect(migrated.schemaVersion == KeyFlowConfiguration.currentSchemaVersion)
        #expect(migrated.applicationPreferences.automation == .default)
        let sequence = ActionSequence(name: "A", steps: [step(.playPause)])
        #expect(AutomationSettings(sequences: [sequence]).sequence(id: sequence.id) == sequence)
        #expect(SequenceConcurrency.allCases.allSatisfy { !$0.displayName.isEmpty })
    }
}
