import SwiftUI

struct GestureStudioWindow: View {
    private enum Section: String, CaseIterable, Identifiable {
        case liveTouch
        case library
        case creator
        case sequenceCreator
        case testLab
        case calibration

        var id: Self { self }

        var title: String {
            switch self {
            case .liveTouch: "Live Touch"
            case .library: "My Gestures"
            case .creator: "Create Gesture"
            case .sequenceCreator: "Create Sequence"
            case .testLab: "Test Lab"
            case .calibration: "Calibration"
            }
        }

        var icon: String {
            switch self {
            case .liveTouch: "rectangle.and.hand.point.up.left"
            case .library: "hand.draw"
            case .creator: "waveform.path.badge.plus"
            case .sequenceCreator: "point.3.connected.trianglepath.dotted"
            case .testLab: "testtube.2"
            case .calibration: "scope"
            }
        }
    }

    @State private var selection: Section = .liveTouch
    @State private var testGestureID: UUID?
    @StateObject private var studio: GestureStudioModel
    @StateObject private var library: GestureLibraryModel
    @StateObject private var creator: GestureCreatorModel
    @StateObject private var sequenceBuilder: CompoundGestureBuilderModel

    init(appModel: AppModel) {
        _studio = StateObject(wrappedValue: GestureStudioModel(appModel: appModel))
        _library = StateObject(wrappedValue: GestureLibraryModel(appModel: appModel))
        _creator = StateObject(wrappedValue: GestureCreatorModel(appModel: appModel))
        _sequenceBuilder = StateObject(wrappedValue: CompoundGestureBuilderModel(appModel: appModel))
    }

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $selection) { section in
                Label(section.title, systemImage: section.icon)
                    .tag(section)
            }
            .navigationTitle("Gesture Studio")
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 230)
        } detail: {
            switch selection {
            case .liveTouch:
                GestureLiveTouchView(studio: studio)
            case .library:
                GestureLibraryView(
                    library: library,
                    onCreate: {
                        creator.prepareForCreation()
                        selection = .creator
                    },
                    onTest: { definitionID in
                        testGestureID = definitionID
                        selection = .testLab
                    },
                    onReteach: { definition in
                        if creator.prepareForEditing(definition) {
                            selection = .creator
                        }
                    }
                )
            case .creator:
                GestureCreatorView(creator: creator)
            case .sequenceCreator:
                CompoundGestureBuilderView(
                    builder: sequenceBuilder,
                    onCreatePrimitive: {
                        creator.prepareForCreation()
                        selection = .creator
                    }
                )
            case .testLab:
                if let definitionID = testGestureID ?? library.selectedDefinitionID {
                    SavedGestureTestView(
                        appModel: library.appModel,
                        definitionID: definitionID
                    )
                    .id(definitionID)
                } else {
                    ContentUnavailableView {
                        Label("Choose a Gesture", systemImage: "testtube.2")
                    } description: {
                        Text("Create and qualify a gesture before opening Test Lab.")
                    }
                }
            case .calibration:
                GestureCalibrationOverview()
            }
        }
        .frame(minWidth: 820, minHeight: 560)
        .textSelection(.disabled)
        .onDisappear {
            // Closing the window releases input and destroys every in-memory
            // recording; switching tabs keeps unsaved drafts.
            studio.stop()
            creator.stop()
            sequenceBuilder.stop()
        }
    }
}

private struct GestureCalibrationOverview: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var calibrationLaunch: GestureCalibrationLaunchContext

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "scope")
                .font(.system(size: 42, weight: .medium))
                .foregroundStyle(Color.accentColor)
            Text("Calibrate Trackpad Response")
                .font(.title2.weight(.semibold))
            Text(
                "Measure this trackpad's touch response without running actions. Existing settings remain active until you review and apply the result."
            )
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .frame(maxWidth: 500)
            Picker("Calibration depth", selection: $calibrationLaunch.selection) {
                ForEach(GestureCalibrationMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 260)
            Text(calibrationLaunch.selection.explanation)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 500)
            if let count = trialCount {
                Text("\(count) guided control\(count == 1 ? "" : "s")")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if calibrationLaunch.selection == .quick, !hasEnabledGestureFamily {
                Text("No gesture mapping is enabled, so Quick mode measures baseline contact stability only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Button("Start Trackpad Calibration…") {
                calibrationLaunch.prepareLaunch()
                openWindow(id: KeyFlowWindowID.calibration)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.multitouchStatus != .running || model.isPaused)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var trialCount: Int? {
        try? GestureCalibrationTrialPlan.plan(
            for: calibrationLaunch.selection,
            settings: model.gestureSettings
        ).count
    }

    private var hasEnabledGestureFamily: Bool {
        let settings = model.gestureSettings
        return settings.volumeAdjustment.isEnabled || settings.mute.isEnabled
            || settings.playPause.isEnabled || settings.screenshot.isEnabled
            || settings.customScreenshot.isEnabled || settings.interactiveWindowSwitcherEnabled
    }
}
