import SwiftUI

struct GestureStudioWindow: View {
    @State private var selection: GestureStudioSection = .library
    @State private var testGestureID: UUID?
    @StateObject private var studio: GestureStudioModel
    @StateObject private var library: GestureLibraryModel
    @StateObject private var creator: GestureCreatorModel
    @StateObject private var sequenceBuilder: CompoundGestureBuilderModel

    @ObservedObject private var launch: GestureStudioLaunchContext

    /// `launch` lets main-window pages open a section or a saved gesture.
    init(appModel: AppModel, launch: GestureStudioLaunchContext = GestureStudioLaunchContext()) {
        self.launch = launch
        _studio = StateObject(wrappedValue: GestureStudioModel(appModel: appModel))
        _library = StateObject(wrappedValue: GestureLibraryModel(appModel: appModel))
        _creator = StateObject(wrappedValue: GestureCreatorModel(appModel: appModel))
        _sequenceBuilder = StateObject(wrappedValue: CompoundGestureBuilderModel(appModel: appModel))
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Library") {
                    Label(GestureStudioSection.library.title, systemImage: GestureStudioSection.library.icon)
                        .badge(library.definitions.count)
                        .tag(GestureStudioSection.library)
                }
                Section("Create") {
                    ForEach([GestureStudioSection.creator, .sequenceCreator]) { section in
                        Label(section.title, systemImage: section.icon).tag(section)
                    }
                }
                Section("Tools") {
                    ForEach([GestureStudioSection.testLab, .liveTouch]) { section in
                        Label(section.title, systemImage: section.icon).tag(section)
                    }
                }
            }
            .listStyle(.sidebar)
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
                        definitionID: definitionID,
                        choices: library.definitions.filter(\.canOpenInTestLab).map {
                            TestLabGestureChoice(id: $0.id, name: $0.displayName)
                        },
                        onChoose: { testGestureID = $0 }
                    )
                    .id(definitionID)
                } else {
                    ContentUnavailableView {
                        Label("Choose a Gesture", systemImage: "testtube.2")
                    } description: {
                        Text("Teach a gesture and let it pass its checks before testing it here.")
                    }
                }
            }
        }
        .frame(minWidth: 820, minHeight: 560)
        .environment(\.availableSequences, library.appModel.applicationPreferences.automation.sequences)
        .textSelection(.disabled)
        .onAppear(perform: applyLaunchRequest)
        .onChange(of: launch.requestID) { _, _ in applyLaunchRequest() }
        .onDisappear {
            // Closing the window releases input and destroys every in-memory
            // recording; switching tabs keeps unsaved drafts.
            studio.stop()
            creator.stop()
            sequenceBuilder.stop()
        }
    }

    private func applyLaunchRequest() {
        guard let section = launch.requestedSection else { return }
        if let gestureID = launch.requestedGestureID {
            library.selectedDefinitionID = gestureID
        }
        if section == .creator {
            creator.prepareForCreation()
        }
        selection = section
    }
}
