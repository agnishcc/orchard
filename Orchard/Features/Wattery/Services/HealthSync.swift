import Foundation
import HealthKit
import Observation
import SwiftData

@MainActor
protocol HealthStoreClient: AnyObject {
    var isHealthDataAvailable: Bool { get }
    func requestAuthorization(
        toShare typesToShare: Set<HKSampleType>,
        read typesToRead: Set<HKObjectType>
    ) async throws -> Bool
    func saveDietaryWater(amountML: Int, at date: Date) async throws -> UUID
    func deleteDietaryWater(sampleID: UUID) async throws
    func fetchLatestBodyMassKg() async throws -> Double?
}

@MainActor
final class LiveHealthStoreClient: HealthStoreClient {
    private let store = HKHealthStore()

    private static var dietaryWaterType: HKQuantityType {
        HKQuantityType(.dietaryWater)
    }

    private static var bodyMassType: HKQuantityType {
        HKQuantityType(.bodyMass)
    }

    init() {}

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func requestAuthorization(
        toShare typesToShare: Set<HKSampleType>,
        read typesToRead: Set<HKObjectType>
    ) async throws -> Bool {
        try await store.requestAuthorization(toShare: typesToShare, read: typesToRead)
        if typesToShare.isEmpty {
            return true
        }
        return typesToShare.contains { store.authorizationStatus(for: $0) == .sharingAuthorized }
    }

    func saveDietaryWater(amountML: Int, at date: Date) async throws -> UUID {
        let quantity = HKQuantity(unit: .literUnit(with: .milli), doubleValue: Double(amountML))
        let sample = HKQuantitySample(
            type: Self.dietaryWaterType,
            quantity: quantity,
            start: date,
            end: date
        )
        try await store.save(sample)
        return sample.uuid
    }

    func deleteDietaryWater(sampleID: UUID) async throws {
        let predicate = HKQuery.predicateForObject(with: sampleID)
        do {
            _ = try await store.deleteObjects(of: Self.dietaryWaterType, predicate: predicate)
        } catch let error as HKError where error.code == .errorNoData {
            // Sample was already removed in Apple Health.
            return
        }
    }

    func fetchLatestBodyMassKg() async throws -> Double? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.bodyMassType)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        let samples = try await descriptor.result(for: store)
        return samples.first?.quantity.doubleValue(for: .gramUnit(with: .kilo))
    }
}

/// Write-only `dietaryWater` sync and read-only `bodyMass` lookup for Apple Health.
@MainActor
@Observable
final class HealthSync: HealthSyncing {
    static let shared = HealthSync()

    static var shareTypes: Set<HKSampleType> {
        [HKQuantityType(.dietaryWater)]
    }

    static var readTypes: Set<HKObjectType> {
        [HKQuantityType(.bodyMass)]
    }

    @ObservationIgnored
    private let context: ModelContext

    @ObservationIgnored
    private let settings: WatterySettings

    @ObservationIgnored
    private let client: any HealthStoreClient

    @ObservationIgnored
    private var lastOperationTask: Task<Void, Never>?

    @ObservationIgnored
    private var lastOperationToken: UUID?

    init(
        context: ModelContext = Persistence.shared.container.mainContext,
        settings: WatterySettings = .shared,
        client: any HealthStoreClient = LiveHealthStoreClient()
    ) {
        self.context = context
        self.settings = settings
        self.client = client
    }

    var isAvailable: Bool {
        client.isHealthDataAvailable
    }

    /// Why the last request failed, or nil if it went through, even if access was then declined.
    private(set) var authorizationProblem: String?

    func requestAuthorization() async -> Bool {
        authorizationProblem = nil
        guard isAvailable else { return false }
        do {
            return try await client.requestAuthorization(
                toShare: Self.shareTypes,
                read: Self.readTypes
            )
        } catch {
            authorizationProblem = Self.problem(for: error)
            return false
        }
    }

    private static func problem(for error: any Error) -> String {
        let reason = error.localizedDescription
        // HealthKit has no error code of its own for this, only the message
        // "Missing com.apple.developer.healthkit entitlement."
        if reason.contains("com.apple.developer.healthkit") {
            return String(localized: "This copy of Orchard was signed without HealthKit. Sign it with a profile that includes HealthKit, then install it again.")
        }
        return String(localized: "Apple Health returned an error: \(reason)")
    }

    func fetchLatestBodyMassKg() async -> Double? {
        guard isAvailable, settings.healthEnabled else { return nil }
        return try? await client.fetchLatestBodyMassKg()
    }

    func entryAdded(_ entry: DrinkEntry) {
        guard settings.healthEnabled, isAvailable else { return }
        enqueue { [weak self] in
            await self?.performAdd(entry)
        }
    }

    func entryUpdated(_ entry: DrinkEntry) {
        guard settings.healthEnabled, isAvailable else { return }
        enqueue { [weak self] in
            await self?.performUpdate(entry)
        }
    }

    func entryDeleted(healthSampleID: UUID?) {
        guard settings.healthEnabled, isAvailable, let healthSampleID else { return }
        enqueue { [weak self] in
            await self?.performDelete(healthSampleID: healthSampleID)
        }
    }

    func retryPendingSyncs() async {
        guard settings.healthEnabled, isAvailable else { return }
        await enqueueAndWait { [weak self] in
            await self?.performRetryPendingSyncs()
        }
    }

    func waitForPendingOperations() async {
        await lastOperationTask?.value
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = lastOperationTask
        let token = UUID()
        lastOperationToken = token
        let task = Task { @MainActor [weak self] in
            await previous?.value
            await operation()
            if self?.lastOperationToken == token {
                self?.lastOperationTask = nil
            }
        }
        lastOperationTask = task
    }

    private func enqueueAndWait(_ operation: @escaping @MainActor () async -> Void) async {
        let previous = lastOperationTask
        let token = UUID()
        lastOperationToken = token
        let task = Task { @MainActor [weak self] in
            await previous?.value
            await operation()
            if self?.lastOperationToken == token {
                self?.lastOperationTask = nil
            }
        }
        lastOperationTask = task
        await task.value
    }

    private func performAdd(_ entry: DrinkEntry) async {
        guard settings.healthEnabled, isAvailable, isLiveEntry(entry) else { return }

        let entryID = entry.id
        let amountML = entry.amountML
        let timestamp = entry.timestamp

        do {
            let sampleID = try await client.saveDietaryWater(amountML: amountML, at: timestamp)
            if let liveEntry = fetchEntry(id: entryID) {
                liveEntry.healthSampleID = sampleID
                liveEntry.healthSyncPending = false
                try? context.save()
            } else {
                try? await client.deleteDietaryWater(sampleID: sampleID)
            }
        } catch {
            if let liveEntry = fetchEntry(id: entryID) {
                liveEntry.healthSyncPending = true
                try? context.save()
            }
        }
    }

    private func performUpdate(_ entry: DrinkEntry) async {
        guard settings.healthEnabled, isAvailable, isLiveEntry(entry) else { return }

        let entryID = entry.id
        let oldSampleID = entry.healthSampleID
        let amountML = entry.amountML
        let timestamp = entry.timestamp

        do {
            if let oldSampleID {
                try await client.deleteDietaryWater(sampleID: oldSampleID)
                if let liveEntry = fetchEntry(id: entryID) {
                    liveEntry.healthSampleID = nil
                }
            }
            let newSampleID = try await client.saveDietaryWater(amountML: amountML, at: timestamp)
            if let liveEntry = fetchEntry(id: entryID) {
                liveEntry.healthSampleID = newSampleID
                liveEntry.healthSyncPending = false
                try? context.save()
            } else {
                try? await client.deleteDietaryWater(sampleID: newSampleID)
            }
        } catch {
            if let liveEntry = fetchEntry(id: entryID) {
                liveEntry.healthSyncPending = true
                try? context.save()
            }
        }
    }

    private func performDelete(healthSampleID: UUID) async {
        guard settings.healthEnabled, isAvailable else { return }
        try? await client.deleteDietaryWater(sampleID: healthSampleID)
    }

    private func performRetryPendingSyncs() async {
        guard settings.healthEnabled, isAvailable else { return }

        let descriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.healthSyncPending == true },
            sortBy: [SortDescriptor(\.timestamp)]
        )
        guard let pendingEntries = try? context.fetch(descriptor), !pendingEntries.isEmpty else {
            return
        }

        for entry in pendingEntries {
            guard settings.healthEnabled, isAvailable else { break }
            guard isLiveEntry(entry) else { continue }

            let entryID = entry.id
            let staleSampleID = entry.healthSampleID
            let amountML = entry.amountML
            let timestamp = entry.timestamp

            do {
                if let staleSampleID {
                    try await client.deleteDietaryWater(sampleID: staleSampleID)
                    if let liveEntry = fetchEntry(id: entryID) {
                        liveEntry.healthSampleID = nil
                    }
                }
                let newSampleID = try await client.saveDietaryWater(amountML: amountML, at: timestamp)
                if let liveEntry = fetchEntry(id: entryID) {
                    liveEntry.healthSampleID = newSampleID
                    liveEntry.healthSyncPending = false
                } else {
                    try? await client.deleteDietaryWater(sampleID: newSampleID)
                }
            } catch {
                if let liveEntry = fetchEntry(id: entryID) {
                    liveEntry.healthSyncPending = true
                }
            }
        }

        try? context.save()
    }

    private func isLiveEntry(_ entry: DrinkEntry) -> Bool {
        entry.modelContext != nil && !entry.isDeleted
    }

    private func fetchEntry(id: UUID) -> DrinkEntry? {
        var descriptor = FetchDescriptor<DrinkEntry>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}
