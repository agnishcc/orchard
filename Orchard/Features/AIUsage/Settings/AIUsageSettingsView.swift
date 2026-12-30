import SwiftUI

struct AIUsageSettingsView: View {
    @Environment(AIUsageSettings.self) private var settings
    @Environment(AIUsageStore.self) private var store
    @Environment(AIUsageIconStore.self) private var icons

    @State private var showingConnectionSheet = false

    private var status: String {
        if settings.connection == nil { return String(localized: "Not Connected") }
        if store.errorMessage != nil { return String(localized: "Problem") }
        return store.report == nil ? String(localized: "Checking…") : String(localized: "Connected")
    }

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                LabeledContent {
                    Text(status)
                } label: {
                    Label("Status", systemImage: "antenna.radiowaves.left.and.right")
                }
                if let connection = settings.connection {
                    LabeledContent {
                        Text(connection.displayHost)
                    } label: {
                        Label("Server", systemImage: "server.rack")
                    }
                }
                Button {
                    showingConnectionSheet = true
                } label: {
                    Label(
                        settings.connection == nil ? "Connect to AI Usage" : "Edit Connection",
                        systemImage: settings.connection == nil ? "link.badge.plus" : "link"
                    )
                }
            } header: {
                Text("Connection")
            } footer: {
                if let message = store.errorMessage {
                    Text(message)
                }
            }

            Section {
                Toggle(isOn: $settings.showsRemaining) {
                    Label("Show What's Left", systemImage: "gauge.with.dots.needle.33percent")
                }
            } footer: {
                Text("Shows how much of each limit is left instead of how much is used.")
            }

            Section("Appearance") {
                Picker(selection: $settings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                } label: {
                    Label("Theme", systemImage: "paintpalette")
                }

                Picker(selection: $settings.iconStyle) {
                    ForEach(AIUsageIconStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                } label: {
                    Label("Provider Icons", systemImage: "square.grid.2x2")
                }

                NavigationLink {
                    AIUsageProviderIconsSettingsView()
                        .aiUsageAccent()
                } label: {
                    LabeledContent {
                        if !icons.customProviderIDs.isEmpty {
                            Text("\(icons.customProviderIDs.count) custom")
                        }
                    } label: {
                        Label("Custom Provider Icons", systemImage: "photo.on.rectangle")
                    }
                }
            }
        }
        .navigationTitle(MiniApp.aiUsage.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.loadIfStale() }
        .sheet(isPresented: $showingConnectionSheet) {
            AIUsageConnectionSheet()
        }
    }
}
