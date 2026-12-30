import SwiftUI

/// Top-left menu for choosing which mini app is showing.
struct AppSwitcher: View {
    @Environment(AppRouter.self) private var router

    private var selection: Binding<MiniApp> {
        Binding(
            get: { router.selectedApp },
            set: { router.open($0) }
        )
    }

    var body: some View {
        Menu {
            Picker("Switch App", selection: selection) {
                ForEach(MiniApp.allCases) { app in
                    Label(app.title, systemImage: app.systemImage)
                        .tag(app)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: router.selectedApp.systemImage)
        }
        .accessibilityLabel("Switch App")
        .accessibilityValue(router.selectedApp.title)
    }
}

extension View {
    /// Adds the app switcher to a tab's root screen. Apply inside its `NavigationStack`.
    func appSwitcherToolbar() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarLeading) {
                AppSwitcher()
            }
        }
    }
}
