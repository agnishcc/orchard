import HealthKit
import SwiftData
import XCTest
@testable import Orchard

private enum MockHealthError: Error {
    case writeFailed
    case deleteFailed
    case authFailed
}

@MainActor
private final class MockHealthStoreClient: HealthStoreClient {
    var isHealthDataAvailable = true
    var authorizationResult = true
    var authorizationError: Error?
    var requestedShareTypes: [Set<HKSampleType>] = []
    var requestedReadTypes: [Set<HKObjectType>] = []

    var savedSamples: [UUID: (amountML: Int, date: Date)] = [:]
    var deletedSampleIDs: [UUID] = []
    var shouldFailSave = false
    var shouldFailDelete = false
    var latestBodyMassKg: Double?

    func requestAuthorization(
        toShare typesToShare: Set<HKSampleType>,
        read typesToRead: Set<HKObjectType>
    ) async throws -> Bool {
        requestedShareTypes.append(typesToShare)
        requestedReadTypes.append(typesToRead)
        if let authorizationError {
            throw authorizationError
        }
        return authorizationResult
    }

    func saveDietaryWater(amountML: Int, at date: Date) async throws -> UUID {
        if shouldFailSave {
            throw MockHealthError.writeFailed
        }
        let id = UUID()
        savedSamples[id] = (amountML: amountML, date: date)
        return id
    }

    func deleteDietaryWater(sampleID: UUID) async throws {
        if shouldFailDelete {
            throw MockHealthError.deleteFailed
        }
        deletedSampleIDs.append(sampleID)
        savedSamples.removeValue(forKey: sampleID)
    }

    func fetchLatestBodyMassKg() async throws -> Double? {
        latestBodyMassKg
    }
}

@MainActor
final class HealthSyncTests: XCTestCase {
    private func makeStack() throws -> (
        container: ModelContainer,
        settings: WatterySettings,
        suiteName: String,
        client: MockHealthStoreClient,
        healthSync: HealthSync,
        service: HydrationService
    ) {
        let container = try Persistence.inMemory()
        let suiteName = "com.wattery.tests.health.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settings = WatterySettings(defaults: defaults)
        let client = MockHealthStoreClient()
        let healthSync = HealthSync(
            context: container.mainContext,
            settings: settings,
            client: client
        )
        let service = HydrationService(
            context: container.mainContext,
            settings: settings,
            healthSync: healthSync
        )
        return (container, settings, suiteName, client, healthSync, service)
    }

    func testRequestAuthorizationRequestsWriteDietaryWaterAndReadBodyMassOnly() async throws {
        let (container, _, suiteName, client, healthSync, _) = try makeStack()
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        let granted = await healthSync.requestAuthorization()
        XCTAssertTrue(granted)
        XCTAssertEqual(client.requestedShareTypes.count, 1)
        XCTAssertEqual(client.requestedReadTypes.count, 1)
        XCTAssertEqual(client.requestedShareTypes.first, [HKQuantityType(.dietaryWater)])
        XCTAssertEqual(client.requestedReadTypes.first, [HKQuantityType(.bodyMass)])

        client.authorizationError = MockHealthError.authFailed
        let failed = await healthSync.requestAuthorization()
        XCTAssertFalse(failed)
        XCTAssertNotNil(healthSync.authorizationProblem)

        client.authorizationError = NSError(
            domain: HKErrorDomain,
            code: 4,
            userInfo: [NSLocalizedDescriptionKey: "Missing com.apple.developer.healthkit entitlement."]
        )
        let unsigned = await healthSync.requestAuthorization()
        XCTAssertFalse(unsigned)
        XCTAssertEqual(healthSync.authorizationProblem?.contains("signed without HealthKit"), true)

        client.authorizationError = nil
        client.authorizationResult = false
        let declined = await healthSync.requestAuthorization()
        XCTAssertFalse(declined)
        XCTAssertNil(healthSync.authorizationProblem)

        client.isHealthDataAvailable = false
        let unavailable = await healthSync.requestAuthorization()
        XCTAssertFalse(unavailable)
        XCTAssertEqual(client.requestedShareTypes.count, 4)
    }

    func testAddSavesSampleAndStoresUUID() async throws {
        let (container, settings, suiteName, client, healthSync, service) = try makeStack()
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        settings.healthEnabled = true
        let timestamp = Date(timeIntervalSince1970: 1_781_082_000)
        let entry = try service.add(amountML: 350, at: timestamp)

        await healthSync.waitForPendingOperations()

        let sampleID = try XCTUnwrap(entry.healthSampleID)
        XCTAssertFalse(entry.healthSyncPending)
        XCTAssertEqual(client.savedSamples[sampleID]?.amountML, 350)
        XCTAssertEqual(client.savedSamples[sampleID]?.date, timestamp)
    }

    func testUpdateDeletesOldSampleAndSavesNewSample() async throws {
        let (container, settings, suiteName, client, healthSync, service) = try makeStack()
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        settings.healthEnabled = true
        let initialDate = Date(timeIntervalSince1970: 1_781_082_000)
        let updatedDate = initialDate.addingTimeInterval(1_800)

        let entry = try service.add(amountML: 250, at: initialDate)
        await healthSync.waitForPendingOperations()
        let firstSampleID = try XCTUnwrap(entry.healthSampleID)

        try service.update(entry: entry, amountML: 500, timestamp: updatedDate)
        await healthSync.waitForPendingOperations()

        let secondSampleID = try XCTUnwrap(entry.healthSampleID)
        XCTAssertNotEqual(firstSampleID, secondSampleID)
        XCTAssertFalse(entry.healthSyncPending)
        XCTAssertEqual(client.deletedSampleIDs, [firstSampleID])
        XCTAssertNil(client.savedSamples[firstSampleID])
        XCTAssertEqual(client.savedSamples[secondSampleID]?.amountML, 500)
        XCTAssertEqual(client.savedSamples[secondSampleID]?.date, updatedDate)
    }

    func testDeleteAndUndoLastRemoveSamplesFromHealthStore() async throws {
        let (container, settings, suiteName, client, healthSync, service) = try makeStack()
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        settings.healthEnabled = true
        let first = try service.add(amountML: 250)
        await healthSync.waitForPendingOperations()
        let firstSampleID = try XCTUnwrap(first.healthSampleID)

        let second = try service.add(amountML: 500)
        await healthSync.waitForPendingOperations()
        let secondSampleID = try XCTUnwrap(second.healthSampleID)

        let undone = try service.undoLast()
        XCTAssertEqual(undone?.id, second.id)
        await healthSync.waitForPendingOperations()
        XCTAssertTrue(client.deletedSampleIDs.contains(secondSampleID))
        XCTAssertNil(client.savedSamples[secondSampleID])

        try service.delete(entry: first)
        await healthSync.waitForPendingOperations()
        XCTAssertTrue(client.deletedSampleIDs.contains(firstSampleID))
        XCTAssertNil(client.savedSamples[firstSampleID])
    }

    func testFailureMarksPendingAndRetryPendingSyncsRecovers() async throws {
        let (container, settings, suiteName, client, healthSync, service) = try makeStack()
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        settings.healthEnabled = true
        client.shouldFailSave = true

        let addedWhileOffline = try service.add(amountML: 300)
        await healthSync.waitForPendingOperations()

        XCTAssertNil(addedWhileOffline.healthSampleID)
        XCTAssertTrue(addedWhileOffline.healthSyncPending)
        XCTAssertTrue(client.savedSamples.isEmpty)

        // Also simulate an entry whose update failed after a prior sample existed.
        client.shouldFailSave = false
        let existingEntry = try service.add(amountML: 250)
        await healthSync.waitForPendingOperations()
        let staleSampleID = try XCTUnwrap(existingEntry.healthSampleID)

        client.shouldFailSave = true
        try service.update(entry: existingEntry, amountML: 450, timestamp: existingEntry.timestamp)
        await healthSync.waitForPendingOperations()
        XCTAssertTrue(existingEntry.healthSyncPending)
        XCTAssertNil(existingEntry.healthSampleID)
        XCTAssertEqual(client.deletedSampleIDs, [staleSampleID])

        // Recovery via retryPendingSyncs
        client.shouldFailSave = false
        await healthSync.retryPendingSyncs()

        XCTAssertFalse(addedWhileOffline.healthSyncPending)
        XCTAssertNotNil(addedWhileOffline.healthSampleID)
        XCTAssertFalse(existingEntry.healthSyncPending)
        let recoveredSampleID = try XCTUnwrap(existingEntry.healthSampleID)
        XCTAssertEqual(client.savedSamples[recoveredSampleID]?.amountML, 450)
        XCTAssertEqual(client.savedSamples.count, 2)
    }

    func testDisablingHealthSkipsFutureSyncsAndPreservesExistingSamples() async throws {
        let (container, settings, suiteName, client, healthSync, service) = try makeStack()
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        settings.healthEnabled = true
        let syncedEntry = try service.add(amountML: 250)
        await healthSync.waitForPendingOperations()
        let existingSampleID = try XCTUnwrap(syncedEntry.healthSampleID)

        settings.healthEnabled = false

        let unsyncedEntry = try service.add(amountML: 400)
        try service.update(entry: syncedEntry, amountML: 300, timestamp: syncedEntry.timestamp)
        try service.delete(entry: syncedEntry)
        await healthSync.waitForPendingOperations()

        XCTAssertNil(unsyncedEntry.healthSampleID)
        XCTAssertFalse(unsyncedEntry.healthSyncPending)
        XCTAssertTrue(client.deletedSampleIDs.isEmpty)
        XCTAssertEqual(client.savedSamples.count, 1)
        XCTAssertEqual(client.savedSamples[existingSampleID]?.amountML, 250)
    }

    func testFetchLatestBodyMassProducesExpectedTargetSuggestion() async throws {
        let (container, settings, suiteName, client, healthSync, _) = try makeStack()
        defer {
            _ = container
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        client.latestBodyMassKg = 70.0

        // Disabled -> nil
        let disabledWeight = await healthSync.fetchLatestBodyMassKg()
        XCTAssertNil(disabledWeight)

        // Enabled -> returns kg and computes ~33 ml/kg rounded to nearest 50 ml
        settings.healthEnabled = true
        let fetchedKg = await healthSync.fetchLatestBodyMassKg()
        let kg = try XCTUnwrap(fetchedKg)
        XCTAssertEqual(kg, 70.0, accuracy: 0.001)
        // 70 * 33 = 2310 -> nearest 50 ml is 2300 ml
        XCTAssertEqual(HydrationValidation.suggestedTargetML(bodyMassKg: kg), 2_300)

        let formattedKg = HydrationValidation.editableWeightString(forKilograms: kg, unit: .kg, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(formattedKg, "70")
        XCTAssertEqual(
            HydrationValidation.suggestedTargetML(weightInput: formattedKg, weightUnit: .kg, locale: Locale(identifier: "en_US")),
            2_300
        )

        let formattedLb = HydrationValidation.editableWeightString(forKilograms: kg, unit: .lb, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(formattedLb, "154.3")
        XCTAssertEqual(
            HydrationValidation.suggestedTargetML(weightInput: formattedLb, weightUnit: .lb, locale: Locale(identifier: "en_US")),
            2_300
        )
    }
}
