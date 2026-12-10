import SwiftUI

/// The first-run welcome guide, shown as a sheet on the main window.
struct OnboardingView: View {
    @EnvironmentObject private var model: AppModel
    @State private var step: Int
    let finish: () -> Void
    let addShortcut: () -> Void

    static let steps = ["Welcome", "Permissions", "Features"]

    init(initialStep: Int = 0, finish: @escaping () -> Void, addShortcut: @escaping () -> Void) {
        _step = State(initialValue: initialStep)
        self.finish = finish
        self.addShortcut = addShortcut
    }

    var body: some View {
        VStack(spacing: 0) {
            StepIndicator(steps: Self.steps, current: step)
                .padding(.top, KFSpacing.xl)
            ScrollView {
                Group {
                    switch step {
                    case 0: OnboardingWelcomeStep()
                    case 1: OnboardingPermissionsStep()
                    default: OnboardingFeaturesStep()
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(KFSpacing.xxl)
            }
            Divider()
            HStack {
                if step > 0 {
                    Button("Back") { step -= 1 }
                }
                Spacer()
                if step == Self.steps.count - 1 {
                    Button("Add a Shortcut") {
                        finish()
                        addShortcut()
                    }
                    Button("Done", action: finish)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(continueTitle) { step += 1 }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(KFSpacing.l)
        }
        .frame(width: 560, height: 520)
    }

    private var continueTitle: String {
        if step == 1, PermissionPresentation.missingRequiredCount(for: model.permissionStatus) > 0 {
            return "Skip for Now"
        }
        return "Continue"
    }
}
