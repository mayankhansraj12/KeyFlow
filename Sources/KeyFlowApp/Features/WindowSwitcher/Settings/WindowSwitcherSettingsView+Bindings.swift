import KeyFlowCore
import SwiftUI

/// Bindings from Window Switcher settings controls to the model.
extension WindowSwitcherSettingsView {
    var cardSizeBinding: Binding<WindowSwitcherCardSize> {
        Binding(
            get: { model.windowSwitcherPreferences.cardSize },
            set: { value in model.updateWindowSwitcherPreferences { $0.cardSize = value } }
        )
    }

    var navigationSpeedBinding: Binding<Double> {
        Binding(
            get: { model.windowSwitcherPreferences.navigationSpeed },
            set: { value in model.updateWindowSwitcherPreferences { $0.navigationSpeed = value } }
        )
    }

    var windowScopeBinding: Binding<WindowSwitcherWindowScope> {
        Binding(
            get: { model.windowSwitcherPreferences.windowScope },
            set: { value in model.updateWindowSwitcherPreferences { $0.windowScope = value } }
        )
    }

    var windowSwitcherEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.gestureSettings.interactiveWindowSwitcherEnabled },
            set: { value in model.setInteractiveWindowSwitcherEnabled(value) }
        )
    }

    var previewStyleBinding: Binding<WindowSwitcherPreviewStyle> {
        Binding(
            get: { model.windowSwitcherPreferences.previewStyle },
            set: { value in model.updateWindowSwitcherPreferences { $0.previewStyle = value } }
        )
    }

    var showTitlesBinding: Binding<Bool> {
        Binding(
            get: { model.windowSwitcherPreferences.showWindowTitles },
            set: { value in model.updateWindowSwitcherPreferences { $0.showWindowTitles = value } }
        )
    }

    var showIconsBinding: Binding<Bool> {
        Binding(
            get: { model.windowSwitcherPreferences.showApplicationIcons },
            set: { value in model.updateWindowSwitcherPreferences { $0.showApplicationIcons = value } }
        )
    }

    var backdropBinding: Binding<Bool> {
        Binding(
            get: { model.windowSwitcherPreferences.usePreviewBackdrop },
            set: { value in model.updateWindowSwitcherPreferences { $0.usePreviewBackdrop = value } }
        )
    }
}
