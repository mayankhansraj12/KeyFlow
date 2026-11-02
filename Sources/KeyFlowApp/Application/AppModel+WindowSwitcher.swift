import Foundation
import KeyFlowCore

extension AppModel {
    /// Drives the shared switcher from the built-in four-finger gesture. The session token
    /// keeps this driver from updating, finishing, or cancelling a session that the
    /// custom-gesture driver owns, and an activity succeeds only when a window was activated.
    func handleInteractiveWindowSwitcher(mapping: Mapping, event: GestureRecognitionEvent) {
        let startedAt = interactiveWindowSwitcher?.startedAt ?? .now
        do {
            switch event {
            case let .horizontalBegan(translationX, translationY):
                interactiveWindowSwitcher = nil
                let session = try windowSwitcher.begin(translationX: translationX, translationY: translationY)
                interactiveWindowSwitcher = (session, startedAt)
            case let .horizontalChanged(translationX, translationY):
                guard let session = interactiveWindowSwitcher?.session else { return }
                windowSwitcher.update(session, translationX: translationX, translationY: translationY)
            case let .horizontalEnded(translationX, translationY):
                guard let session = interactiveWindowSwitcher?.session else { return }
                interactiveWindowSwitcher = nil
                // A window list that is still loading is awaited briefly; the result then
                // arrives after this returns.
                windowSwitcher.finish(session, translationX: translationX, translationY: translationY) {
                    [weak self] result in
                    self?.recordWindowSwitcherFinish(result, mapping: mapping, startedAt: startedAt)
                }
            case .horizontalCancelled:
                if let session = interactiveWindowSwitcher?.session { windowSwitcher.cancel(session) }
                interactiveWindowSwitcher = nil
            case .discrete, .verticalChanged, .verticalEnded, .verticalCancelled:
                break
            }
        } catch {
            if let session = interactiveWindowSwitcher?.session { windowSwitcher.cancel(session) }
            interactiveWindowSwitcher = nil
            recordWindowSwitcherFailure(error, mapping: mapping, startedAt: startedAt)
        }
    }

    private func recordWindowSwitcherFinish(
        _ result: Result<Bool, any Error>,
        mapping: Mapping,
        startedAt: Date
    ) {
        switch result {
        case .success(true):
            appendActivity(for: mapping, startedAt: startedAt, outcome: .succeeded)
        case .success(false):
            break
        case let .failure(error):
            recordWindowSwitcherFailure(error, mapping: mapping, startedAt: startedAt)
        }
    }

    private func recordWindowSwitcherFailure(_ error: any Error, mapping: Mapping, startedAt: Date) {
        appendActivity(for: mapping, startedAt: startedAt, outcome: .failed(error.localizedDescription))
        KeyFlowLog.actions.error("Window switcher failed: \(error.localizedDescription, privacy: .private)")
    }
}
