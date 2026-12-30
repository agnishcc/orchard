import SwiftUI
import UIKit

struct BotQSettingsView: View {
    @Environment(BotQSettings.self) private var settings
    @Environment(BotQStore.self) private var store
    @Environment(BotQBotStore.self) private var bots
    @Environment(\.appAccentColor) private var accentColor
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var showingConnectionSheet = false
    @State private var isTestingConnection = false

    var body: some View {
        @Bindable var settings = settings

        Form {
            connectionSection

            Section {
                NavigationLink {
                    BotQBotsSettingsView()
                        .botqAccent()
                } label: {
                    settingsSummaryRow(
                        title: "Bots",
                        systemImage: "person.2",
                        value: botsSummary
                    )
                }
            } footer: {
                if !store.botsNotAdded.isEmpty {
                    Text("Bots on your server that aren't added yet are listed there.")
                }
            }

            Section {
                LabeledContent {
                    TextField(BotQSettings.fallbackSender, text: $settings.defaultSender)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } label: {
                    Label("Sender", systemImage: "person.text.rectangle")
                }
            } header: {
                Text("Messaging")
            } footer: {
                if BotQValidation.isValidName(settings.defaultSender) {
                    Text("The name bots see on messages from this app.")
                } else {
                    Text("Use lowercase letters, digits, _ or -. Until then, messages are sent as “\(BotQSettings.fallbackSender)”.")
                        .foregroundStyle(.orange)
                }
            }

            Section {
                Toggle(isOn: $settings.autoSyncChannels) {
                    Label("Sync Channels Automatically", systemImage: "arrow.triangle.2.circlepath")
                }
            } header: {
                Text("Sync")
            } footer: {
                Text("When on, waiting channel messages are sent every 5 minutes while Orchard is open. Otherwise they wait for you to tap Sync or run the Sync Channel shortcut.")
            }

            Section("Appearance") {
                NavigationLink {
                    BotQThemeSettingsView()
                        .botqAccent()
                } label: {
                    themeSummaryRow
                }
            }

            if case .connected(let status) = store.connectionHealth {
                Section("Server") {
                    settingsSummaryRow(
                        title: "Version",
                        systemImage: "info.circle",
                        value: "\(status.service) \(status.version)"
                    )
                }
            }
        }
        .navigationTitle(MiniApp.botq.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingConnectionSheet) {
            BotQConnectionSheet()
        }
    }

    private var botsSummary: String {
        let missing = store.botsNotAdded.count
        return missing == 0
            ? "\(bots.bots.count)"
            : String(localized: "\(missing) not added")
    }

    private var connectionSection: some View {
        Section {
            connectionStatusRow

            if let connection = settings.connection {
                settingsSummaryRow(
                    title: "Server",
                    systemImage: "server.rack",
                    value: connection.displayHost
                )
            }

            Button {
                showingConnectionSheet = true
            } label: {
                Label(
                    settings.connection == nil ? "Connect to BotQ" : "Edit Connection",
                    systemImage: settings.connection == nil ? "link.badge.plus" : "link"
                )
            }

            if settings.connection != nil {
                Button {
                    runConnectionTest()
                } label: {
                    HStack {
                        Label("Test Connection", systemImage: "bolt.horizontal.circle")
                        Spacer()
                        if isTestingConnection {
                            ProgressView()
                        }
                    }
                }
                .disabled(isTestingConnection)
            }
        } header: {
            Text("BotQ Connection")
        } footer: {
            Text(connectionFooterText)
        }
    }

    @ViewBuilder
    private var connectionStatusRow: some View {
        let indicator = HStack(spacing: 6) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 9, height: 9)
                .accessibilityHidden(true)
            Text(store.connectionHealth.shortLabel)
                .foregroundStyle(statusTextColor)
        }

        if dynamicTypeSize >= .accessibility1 {
            VStack(alignment: .leading, spacing: 4) {
                Label("Status", systemImage: "antenna.radiowaves.left.and.right")
                indicator
                    .font(.subheadline)
            }
        } else {
            LabeledContent {
                indicator
            } label: {
                Label("Status", systemImage: "antenna.radiowaves.left.and.right")
            }
        }
    }

    private var statusDotColor: Color {
        switch store.connectionHealth {
        case .connected: .green
        case .checking: accentColor
        case .failed: .orange
        case .notConfigured: .secondary
        }
    }

    private var statusTextColor: Color {
        switch store.connectionHealth {
        case .connected: .green
        case .checking: accentColor
        case .failed: .orange
        case .notConfigured: .secondary
        }
    }

    private var connectionFooterText: String {
        switch store.connectionHealth {
        case .connected(let status):
            return String(
                localized: "\(status.profileCount) bots · \(status.totals.pending) pending · \(status.totals.total) total messages."
            )
        case .checking:
            return String(localized: "Checking BotQ API reachability…")
        case .failed(let message):
            return message
        case .notConfigured:
            return String(localized: "Connect to your BotQ server to see your bots.")
        }
    }

    @ViewBuilder
    private var themeSummaryRow: some View {
        let swatch = Circle()
            .fill(settings.theme.color)
            .frame(width: 14, height: 14)
            .overlay(
                Circle()
                    .strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.75)
            )
            .accessibilityHidden(true)

        if dynamicTypeSize >= .accessibility1 {
            VStack(alignment: .leading, spacing: 4) {
                Label("Theme", systemImage: "paintpalette")
                HStack(spacing: 6) {
                    swatch
                    Text(settings.theme.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            LabeledContent {
                HStack(spacing: 6) {
                    swatch
                    Text(settings.theme.title)
                }
            } label: {
                Label("Theme", systemImage: "paintpalette")
            }
        }
    }

    @ViewBuilder
    private func settingsSummaryRow(
        title: LocalizedStringKey,
        systemImage: String,
        value: String
    ) -> some View {
        if dynamicTypeSize >= .accessibility1 {
            VStack(alignment: .leading, spacing: 4) {
                Label(title, systemImage: systemImage)
                Text(value)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else {
            LabeledContent {
                Text(value)
            } label: {
                Label(title, systemImage: systemImage)
            }
        }
    }

    private func runConnectionTest() {
        isTestingConnection = true
        Task {
            defer { isTestingConnection = false }
            await store.testConnection()
            if store.connectionHealth.isConnected {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }
}
