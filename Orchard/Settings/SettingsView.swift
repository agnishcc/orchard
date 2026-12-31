import SwiftUI

/// The one Settings tab, shared by every mini app.
struct SettingsView: View {
    @Environment(AppSettings.self) private var appSettings
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var appVersionText: String {
        let info = Bundle.main.infoDictionary
        let shortVersion = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let buildNumber = info?["CFBundleVersion"] as? String ?? "1"
        return "\(shortVersion) (\(buildNumber))"
    }

    var body: some View {
        @Bindable var appSettings = appSettings

        NavigationStack {
            Form {
                Section("General") {
                    Picker(selection: $appSettings.appearance) {
                        ForEach(AppAppearance.allCases) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    } label: {
                        Label("Appearance", systemImage: "circle.lefthalf.filled")
                    }
                    .adaptiveSettingsPickerStyle(dynamicTypeSize: dynamicTypeSize)
                }

                Section("Apps") {
                    NavigationLink {
                        WatterySettingsView()
                            .watteryAccent()
                    } label: {
                        Label(MiniApp.wattery.title, systemImage: MiniApp.wattery.systemImage)
                    }

                    NavigationLink {
                        BotQSettingsView()
                            .botqAccent()
                    } label: {
                        Label(MiniApp.botq.title, systemImage: MiniApp.botq.systemImage)
                    }

                    NavigationLink {
                        EmilySettingsView()
                            .emilyAccent()
                    } label: {
                        Label(MiniApp.emily.title, systemImage: MiniApp.emily.systemImage)
                    }

                    NavigationLink {
                        CiggySettingsView()
                            .ciggyAccent()
                    } label: {
                        Label(MiniApp.ciggy.title, systemImage: MiniApp.ciggy.systemImage)
                    }

                    NavigationLink {
                        AIUsageSettingsView()
                            .aiUsageAccent()
                    } label: {
                        Label(MiniApp.aiUsage.title, systemImage: MiniApp.aiUsage.systemImage)
                    }

                    NavigationLink {
                        WalletLeakSettingsView()
                            .walletLeakAccent()
                    } label: {
                        Label(MiniApp.walletLeak.title, systemImage: MiniApp.walletLeak.systemImage)
                    }
                }

                Section("About") {
                    LabeledContent {
                        Text(appVersionText)
                    } label: {
                        Label("Version", systemImage: "info.circle")
                    }
                }
            }
            .navigationTitle("Settings")
            .appSwitcherToolbar()
        }
    }
}

extension View {
    @ViewBuilder
    func adaptiveSettingsPickerStyle(dynamicTypeSize: DynamicTypeSize) -> some View {
        if dynamicTypeSize >= .accessibility1 {
            pickerStyle(.navigationLink)
        } else {
            pickerStyle(.menu)
        }
    }
}
