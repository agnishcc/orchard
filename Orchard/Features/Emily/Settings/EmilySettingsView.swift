import SwiftUI
import UIKit

struct EmilySettingsView: View {
    @Environment(EmilySettings.self) private var settings
    @Environment(EmilyStore.self) private var store
    @Environment(\.appAccentColor) private var accentColor

    @State private var showingConnectionSheet = false
    @State private var isTesting = false

    var body: some View {
        Form {
            connectionSection

            if settings.connection != nil {
                Section("Data") {
                    link("Tags", systemImage: "tag", needs: .tagsRead) { EmilyTagsSettingsView() }
                    link("Activity", systemImage: "clock.arrow.circlepath", needs: .auditRead) { EmilyActivityView() }
                    link("Export", systemImage: "square.and.arrow.up", needs: .exportRead) { EmilyExportView() }
                    link("Reminder Preview", systemImage: "bell", needs: .remindersRun) { EmilyRemindersView() }
                }
            }

            Section("Appearance") {
                NavigationLink {
                    EmilyThemeSettingsView()
                        .emilyAccent()
                } label: {
                    LabeledContent {
                        Text(settings.theme.title)
                    } label: {
                        Label("Theme", systemImage: "paintpalette")
                    }
                }
            }
        }
        .navigationTitle(MiniApp.emily.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingConnectionSheet) {
            EmilyConnectionSheet()
        }
    }

    private func link<Destination: View>(
        _ title: LocalizedStringKey,
        systemImage: String,
        needs scope: EmilyScope,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink {
            destination()
                .emilyAccent()
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Label(title, systemImage: systemImage)
                if !store.allows(scope) {
                    Text("Needs the \(scope.rawValue) scope")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var connectionSection: some View {
        Section {
            LabeledContent {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 9, height: 9)
                        .accessibilityHidden(true)
                    Text(store.health.shortLabel)
                        .foregroundStyle(statusColor)
                }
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
                    settings.connection == nil ? "Connect to Emily" : "Edit Connection",
                    systemImage: settings.connection == nil ? "link.badge.plus" : "link"
                )
            }

            if settings.connection != nil {
                Button(action: test) {
                    HStack {
                        Label("Test Connection", systemImage: "bolt.horizontal.circle")
                        Spacer()
                        if isTesting { ProgressView() }
                    }
                }
                .disabled(isTesting)
            }
        } header: {
            Text("Emily Connection")
        } footer: {
            Text(footer)
        }
    }

    private var statusColor: Color {
        switch store.health {
        case .connected: .green
        case .checking: accentColor
        case .failed: .orange
        case .notConfigured: .secondary
        }
    }

    private var footer: String {
        switch store.health {
        case .notConfigured:
            return String(localized: "Connect to your Emily server to see your EMIs.")
        case .checking:
            return String(localized: "Checking the server…")
        case .failed(let message):
            return message
        case .connected(let missing):
            let needed = missing.filter { !$0.isOptional }
            guard !needed.isEmpty else { return String(localized: "The token has every scope Emily needs.") }
            return String(localized: "The token is missing \(EmilyConnectionSheet.names(needed)). What needs them is hidden or turned off.")
        }
    }

    private func test() {
        isTesting = true
        Task {
            defer { isTesting = false }
            await store.refresh()
            UINotificationFeedbackGenerator()
                .notificationOccurred(store.health.isConnected ? .success : .error)
        }
    }
}
