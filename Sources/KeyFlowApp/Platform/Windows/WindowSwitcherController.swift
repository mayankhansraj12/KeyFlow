import AppKit
import Foundation
import KeyFlowCore
import SwiftUI

@MainActor
final class WindowSwitcherController: WindowSwitching {
    /// How long a finished gesture waits for a window list that is still loading.
    static let defaultFinishTimeout: Duration = .milliseconds(300)

    private let model: WindowSwitcherModel
    private let catalog: any WindowCataloging
    private let thumbnails: any WindowThumbnailProviding
    private let presenter: any WindowSwitcherPresenting
    private let edgeRepeatInterval: Duration
    private let finishTimeout: Duration
    private var activeSession: WindowSwitcherSession?
    private var phase: WindowSwitcherSessionPhase?
    private var isPanelShown = false
    private var thumbnailTask: Task<Void, Never>?
    private var edgeRepeatTask: Task<Void, Never>?
    private var finishTimeoutTask: Task<Void, Never>?
    private var interruptionMonitor: WindowSwitcherInterruptionMonitor?
    private var isEnabled = false
    private var preferences: WindowSwitcherPreferences = .default

    /// The window under the selection outline, if a session is open.
    var selectedWindowID: CGWindowID? { activeSession == nil ? nil : model.selectedWindow?.windowID }

    /// True while an open session waits for its window list.
    var isListingWindows: Bool {
        if case .listing = phase { return true }
        return false
    }

    init(
        catalog: any WindowCataloging = SystemWindowCatalog(),
        thumbnails: any WindowThumbnailProviding = WindowThumbnailProvider(),
        presenter: (any WindowSwitcherPresenting)? = nil,
        interruptionCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        edgeRepeatInterval: Duration = .milliseconds(320),
        finishTimeout: Duration = WindowSwitcherController.defaultFinishTimeout
    ) {
        let model = WindowSwitcherModel()
        self.model = model
        self.catalog = catalog
        self.thumbnails = thumbnails
        self.presenter = presenter ?? SystemWindowSwitcherPresenter(model: model)
        self.edgeRepeatInterval = edgeRepeatInterval
        self.finishTimeout = finishTimeout
        interruptionMonitor = WindowSwitcherInterruptionMonitor(center: interruptionCenter) { [weak self] reason in
            self?.interrupt(reason)
        }
    }

    func update(preferences: WindowSwitcherPreferences) {
        self.preferences = preferences
        model.updatePreferences(preferences)
        if isPanelShown {
            presenter.show(windowCount: model.windows.count, cardSize: preferences.cardSize)
        }
    }

    func update(appearance: OverlayAppearancePreferences) {
        model.updateAppearance(appearance)
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if !enabled, activeSession != nil {
            closePanel()
        }
    }

    func begin(translationX: Double, translationY: Double) throws -> WindowSwitcherSession {
        let performance = KeyFlowPerformance.begin("BeginSwitcher", using: KeyFlowPerformance.windows)
        defer { performance.end() }
        guard isEnabled else { throw WindowSwitcherError.disabled }
        if activeSession != nil {
            KeyFlowLog.input.info("Window switcher session superseded by a new session")
            closePanel()
        }
        let session = WindowSwitcherSession()
        switch catalog.enumerateWindows(scope: preferences.windowScope) {
        case let .ready(windows):
            guard !windows.isEmpty else { throw WindowCatalogError.noWindows }
            activeSession = session
            present(windows, session: session, originX: translationX, originY: translationY)
        case let .pending(request):
            // The panel appears once the list arrives; movement until then is kept.
            activeSession = session
            phase = .listing(
                WindowSwitcherPendingListing(request: request, originX: translationX, originY: translationY)
            )
            KeyFlowLog.input.info("Window gesture began; listing windows")
            request.onCompletion { [weak self] windows in
                self?.listingArrived(windows, for: session)
            }
        }
        return session
    }

    func update(_ session: WindowSwitcherSession, translationX: Double, translationY: Double) {
        guard activeSession == session, let phase else { return }
        switch phase {
        case .presented:
            let previousIndex = model.selectedIndex
            model.updateSelection(translationX: translationX, translationY: translationY)
            if model.selectedIndex != previousIndex {
                KeyFlowLog.input.debug("Window gesture moved selected=\(self.model.selectedIndex, privacy: .public)")
            }
            refreshEdgeRepeat()
        case var .listing(pending):
            // Navigation is relative to the gesture origin, so only the latest movement matters.
            guard pending.finish == nil else { return }
            pending.latestX = translationX
            pending.latestY = translationY
            self.phase = .listing(pending)
        case .empty:
            break
        }
    }

    func finish(_ session: WindowSwitcherSession, translationX: Double, translationY: Double) throws -> Bool {
        let performance = KeyFlowPerformance.begin("FinishSwitcher", using: KeyFlowPerformance.windows)
        defer { performance.end() }
        if let result = finishWithoutWaiting(session) { return try result.get() }
        KeyFlowLog.input.info("Window gesture ended before the window list was ready; nothing activated")
        closePanel()
        return false
    }

    func finish(
        _ session: WindowSwitcherSession,
        translationX: Double,
        translationY: Double,
        completion: @escaping @MainActor (Result<Bool, any Error>) -> Void
    ) {
        let performance = KeyFlowPerformance.begin("FinishSwitcher", using: KeyFlowPerformance.windows)
        defer { performance.end() }
        if let result = finishWithoutWaiting(session) {
            completion(result)
            return
        }
        guard case var .listing(pending) = phase else { return }
        pending.latestX = translationX
        pending.latestY = translationY
        pending.finish = completion
        phase = .listing(pending)
        KeyFlowLog.input.info("Window gesture ended before the window list was ready; waiting for it")
        let timeout = finishTimeout
        finishTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            self?.abandonUnlistedFinish(session)
        }
    }

    func cancel(_ session: WindowSwitcherSession) {
        guard activeSession == session else { return }
        closePanel()
    }

    /// Resolves a finish that needs no wait; nil while the session's window list is loading.
    private func finishWithoutWaiting(_ session: WindowSwitcherSession) -> Result<Bool, any Error>? {
        guard activeSession == session, let phase else {
            KeyFlowLog.input.info("Window gesture ended for a session that is no longer active")
            return .success(false)
        }
        switch phase {
        case .presented:
            // Activate the card represented by the visible blue outline. The recognizer has
            // already delivered every meaningful movement through `update`; recomputing from a
            // tiny final lift sample could silently cross a threshold after the UI last rendered.
            return Result { try activateSelection() }
        case .empty:
            closePanel()
            return .failure(WindowCatalogError.noWindows)
        case .listing:
            return nil
        }
    }

    private func listingArrived(_ windows: [SwitchableWindow], for session: WindowSwitcherSession) {
        guard activeSession == session, case let .listing(pending) = phase else { return }
        finishTimeoutTask?.cancel()
        finishTimeoutTask = nil
        guard !windows.isEmpty else {
            KeyFlowLog.input.info("Window switcher found no switchable windows")
            phase = .empty
            guard let finish = pending.finish else { return }
            closePanel()
            finish(.failure(WindowCatalogError.noWindows))
            return
        }
        guard let finish = pending.finish else {
            present(windows, session: session, originX: pending.originX, originY: pending.originY)
            if pending.latestX != pending.originX || pending.latestY != pending.originY {
                update(session, translationX: pending.latestX, translationY: pending.latestY)
            }
            return
        }
        // The fingers already lifted: activate the card the final translation selects without
        // ever showing the panel.
        let arrangement = centeredArrangement(windows: windows, initialTranslationX: pending.originX)
        phase = .presented
        model.configure(
            windows: arrangement.windows,
            initialIndex: arrangement.initialIndex,
            translationX: pending.originX,
            translationY: pending.originY
        )
        model.updateSelection(translationX: pending.latestX, translationY: pending.latestY)
        finish(Result { try activateSelection() })
    }

    private func abandonUnlistedFinish(_ session: WindowSwitcherSession) {
        guard activeSession == session, case .listing = phase else { return }
        KeyFlowLog.input.notice("Window list was not ready in time; the switcher closed without activating")
        closePanel()
    }

    private func present(
        _ availableWindows: [SwitchableWindow],
        session: WindowSwitcherSession,
        originX: Double,
        originY: Double
    ) {
        let arrangement = centeredArrangement(windows: availableWindows, initialTranslationX: originX)
        var windows = arrangement.windows
        // Application-only cards stand for an unidentified window, so they show no preview.
        let cachedImages = thumbnails.cachedThumbnails(for: windows.filter { !$0.activatesApplicationOnly })
        for index in windows.indices {
            guard let image = cachedImages[windows[index].windowID] else { continue }
            windows[index].thumbnail = image
        }
        phase = .presented
        model.configure(
            windows: windows,
            initialIndex: arrangement.initialIndex,
            translationX: originX,
            translationY: originY
        )
        KeyFlowLog.input.info(
            "Window gesture began windows=\(windows.count, privacy: .public) selected=\(self.model.selectedIndex, privacy: .public)"
        )
        presenter.show(windowCount: windows.count, cardSize: preferences.cardSize)
        isPanelShown = true

        // Cached thumbnails make presentation immediate; every launch still
        // reconciles them with current ScreenCaptureKit content in the background.
        let captureTargets = prioritizedCaptureOrder(
            windows: windows,
            selectedIndex: arrangement.initialIndex
        ).filter { !$0.activatesApplicationOnly }
        thumbnailTask = Task { [weak self] in
            guard let self else { return }
            let images = await thumbnails.thumbnails(for: captureTargets) { [weak self] update in
                guard let self, !Task.isCancelled, activeSession == session else { return }
                model.updateThumbnails(update)
            }
            guard !Task.isCancelled, activeSession == session else { return }
            model.updateThumbnails(images)
        }
    }

    /// Activates the card under the selection outline and closes the session.
    private func activateSelection() throws -> Bool {
        let selectedWindow = model.selectedWindow
        KeyFlowLog.input.info(
            "Window gesture ended selected=\(self.model.selectedIndex, privacy: .public) pid=\(selectedWindow?.processID ?? 0, privacy: .public)"
        )
        closePanel()
        guard let selectedWindow else { throw WindowCatalogError.noWindows }
        try catalog.activate(selectedWindow)
        return true
    }

    private func interrupt(_ reason: Notification.Name) {
        guard activeSession != nil else { return }
        KeyFlowLog.input.info("Window switcher closed by \(reason.rawValue, privacy: .public)")
        closePanel()
    }

    private func refreshEdgeRepeat() {
        guard activeSession != nil, model.isHoldingEdge else {
            edgeRepeatTask?.cancel()
            edgeRepeatTask = nil
            return
        }
        guard edgeRepeatTask == nil else { return }
        let interval = edgeRepeatInterval
        edgeRepeatTask = Task { [weak self] in
            while true {
                do {
                    try await Task.sleep(for: interval)
                } catch {
                    return
                }
                guard let self, activeSession != nil, model.isHoldingEdge else { return }
                model.repeatHeldEdge()
            }
        }
    }

    private func closePanel() {
        var abandonedFinish: (@MainActor (Result<Bool, any Error>) -> Void)?
        if case let .listing(pending) = phase {
            pending.request.cancel()
            abandonedFinish = pending.finish
        }
        activeSession = nil
        phase = nil
        finishTimeoutTask?.cancel()
        finishTimeoutTask = nil
        thumbnailTask?.cancel()
        thumbnailTask = nil
        edgeRepeatTask?.cancel()
        edgeRepeatTask = nil
        if isPanelShown { presenter.hide() }
        isPanelShown = false
        model.clearContent()
        // A driver still waiting for the window list learns that nothing was activated.
        abandonedFinish?(.success(false))
    }
}

private extension WindowSwitcherController {
    func centeredArrangement(
        windows: [SwitchableWindow],
        initialTranslationX: Double
    ) -> (windows: [SwitchableWindow], initialIndex: Int) {
        guard windows.count > 1 else { return (windows, 0) }

        // The frontmost window arrives first. Put it in the middle so the outline can
        // move in the same physical direction as the fingers without wrapping across edges.
        // With only two cards, place the current card opposite the initial swipe direction.
        let initialIndex: Int
        if windows.count == 2 {
            initialIndex = initialTranslationX < 0 ? 1 : 0
        } else {
            initialIndex = WindowSwitcherGridLayout(itemCount: windows.count).preferredInitialIndex
        }
        let rotation = windows.count - initialIndex
        let arranged = Array(windows[rotation...]) + Array(windows[..<rotation])
        return (arranged, initialIndex)
    }

    func prioritizedCaptureOrder(
        windows: [SwitchableWindow],
        selectedIndex: Int
    ) -> [SwitchableWindow] {
        guard windows.indices.contains(selectedIndex) else { return windows }
        var ordered = [windows[selectedIndex]]
        ordered.reserveCapacity(windows.count)
        for distance in 1..<windows.count {
            let right = selectedIndex + distance
            if windows.indices.contains(right) { ordered.append(windows[right]) }
            let left = selectedIndex - distance
            if windows.indices.contains(left) { ordered.append(windows[left]) }
        }
        return ordered
    }
}
