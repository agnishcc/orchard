import AppIntents

struct OrchardShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogWaterIntent(),
            phrases: [
                "Log water in \(.applicationName)",
                "Log \(\.$preset) in \(.applicationName)",
                "Log a \(\.$preset) in \(.applicationName)",
            ],
            shortTitle: "Log Water",
            systemImageName: "drop.fill"
        )

        AppShortcut(
            intent: GetTodaysProgressIntent(),
            phrases: [
                "How much water have I had in \(.applicationName)",
                "Check hydration progress in \(.applicationName)",
            ],
            shortTitle: "Today's Progress",
            systemImageName: "chart.bar.fill"
        )

        AppShortcut(
            intent: UndoLastDrinkIntent(),
            phrases: [
                "Undo last drink in \(.applicationName)",
            ],
            shortTitle: "Undo Last Drink",
            systemImageName: "arrow.uturn.backward"
        )

        AppShortcut(
            intent: SetDailyTargetIntent(),
            phrases: [
                "Set daily water target in \(.applicationName)",
            ],
            shortTitle: "Set Daily Target",
            systemImageName: "target"
        )

        AppShortcut(
            intent: AddToChannelIntent(),
            phrases: [
                "Add to a channel in \(.applicationName)",
                "Add a message in \(.applicationName)",
            ],
            shortTitle: "Add to Channel",
            systemImageName: "tray.and.arrow.down.fill"
        )

        AppShortcut(
            intent: SyncChannelIntent(),
            phrases: [
                "Sync channels in \(.applicationName)",
                "Sync my \(.applicationName) channels",
            ],
            shortTitle: "Sync Channel",
            systemImageName: "paperplane.fill"
        )

        AppShortcut(
            intent: LogCigaretteIntent(),
            phrases: [
                "Log a cigarette in \(.applicationName)",
                "Log cigarette in \(.applicationName)",
            ],
            shortTitle: "Log Cigarette",
            systemImageName: "flame.fill"
        )
    }
}
