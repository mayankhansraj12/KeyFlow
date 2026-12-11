import Foundation
import KeyFlowCore

/// Handles `keyflow://` links. Off unless the user turns external triggers on;
/// then runs only sequences marked for it, five links per second at most.
/// A link carries no data, so the sender can choose which allowed sequence
/// runs but can never supply text, a link, or keys.
@MainActor
final class ExternalTriggerRouter {
    enum Outcome: Equatable {
        case ran(UUID)
        case paused
        case resumed
        case ignored(Reason)
    }

    enum Reason: Equatable {
        case notAKeyFlowLink
        case disabled
        case rateLimited
        case unknownSequence
        case notAllowed
        case keyFlowPaused
        case notPausedByLink
    }

    private(set) var acceptedCount = 0
    private(set) var droppedCount = 0
    private var limiter = ExternalTriggerRateLimiter()
    /// Set only by a `keyflow://pause` link; `resume` lifts nothing else.
    private var pausedByLink = false
    private let clock: () -> Double

    init(clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
    }

    @discardableResult
    func handle(_ url: URL, model: AppModel) async -> Outcome {
        let outcome = route(url, model: model)
        if case .ignored = outcome { droppedCount += 1 } else { acceptedCount += 1 }
        if case let .ran(id) = outcome {
            await model.runSequence(id: id, triggeredExternally: true)
        }
        return outcome
    }

    private func route(_ url: URL, model: AppModel) -> Outcome {
        guard let command = ExternalTriggerCommand(url: url) else { return .ignored(.notAKeyFlowLink) }
        guard model.automation.externalTriggersEnabled else { return .ignored(.disabled) }
        guard limiter.accept(at: clock()) else { return .ignored(.rateLimited) }
        switch command {
        case .pause:
            guard !model.isPaused else { return .ignored(.keyFlowPaused) }
            pausedByLink = true
            model.setPaused(true)
            return .paused
        case .resume:
            guard pausedByLink, model.isPaused else { return .ignored(.notPausedByLink) }
            pausedByLink = false
            model.setPaused(false)
            return .resumed
        case let .run(id):
            guard let sequence = model.automation.sequence(id: id) else { return .ignored(.unknownSequence) }
            guard sequence.allowsExternalTrigger else { return .ignored(.notAllowed) }
            guard !model.isPaused else { return .ignored(.keyFlowPaused) }
            return .ran(id)
        }
    }
}
