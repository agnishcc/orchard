import XCTest
@testable import Orchard

final class EmilyModelsTests: XCTestCase {
    private func decodeEMI(_ json: String) throws -> EmilyEMI {
        try EmilyFixtures.decode(json)
    }

    func testDecodesAnEMI() throws {
        let emi = try decodeEMI(EmilyFixtures.emi(firstMonthPayment: EmilyFixtures.payment()))
        XCTAssertEqual(emi.amountPaise, 100_050)
        XCTAssertEqual(emi.startMonth.rawValue, "2030-01")
        XCTAssertEqual(emi.beneficiary, .me)
        XCTAssertNil(emi.accountId)
        XCTAssertNil(emi.cost.interestRateBps)
        XCTAssertFalse(emi.isArchived)
        XCTAssertEqual(emi.months.map(\.paid), [true, false])
        XCTAssertEqual(emi.regularPayment(in: emi.startMonth)?.id, "pay-1")
        XCTAssertNil(emi.regularPayment(in: emi.endMonth))
    }

    func testPrepaymentsLowerWhatIsDue() throws {
        let emi = try decodeEMI(EmilyFixtures.emi(prepaidPaise: 40_000))
        XCTAssertTrue(emi.months[0].isPartlyPaid)
        XCTAssertEqual(emi.duePaise(in: emi.months[0]), 60_050)
        XCTAssertEqual(emi.duePaise(in: emi.months[1]), 100_050)
    }

    func testDecodesAccounts() throws {
        let list: EmilyList<EmilyAccount> = try EmilyFixtures.decode("""
        {"items":[
          {"id":"a","name":"Card","issuer":"Bank","kind":"credit_card","last4":"0000","statement_day":3,
           "credit_limit_paise":500000,"active_emi_count":1,"monthly_active_paise":100,"remaining_paise":200,
           "utilization":0.4,"created_at":"2030-01-01T00:00:00Z"},
          {"id":"b","name":"Loan","issuer":"Bank","kind":"loan","active_emi_count":0,"monthly_active_paise":0,
           "remaining_paise":0,"created_at":"2030-01-01T00:00:00Z","archived_at":"2030-01-02T00:00:00Z"}]}
        """)
        XCTAssertEqual(list.items[0].label, "Card •• 0000")
        XCTAssertEqual(list.items[0].creditLimitPaise, 500_000)
        XCTAssertNil(list.items[1].utilization)
        XCTAssertTrue(list.items[1].isArchived)
    }

    func testDecodesStatsWithAnUnassignedAccount() throws {
        let stats: EmilyStats = try EmilyFixtures.decode(EmilyFixtures.stats)
        XCTAssertEqual(stats.summary.asOf, "2030-01-01")
        XCTAssertEqual(stats.summary.horizon.debtFreeDate, "2030-02-05")
        XCTAssertNil(stats.byAccount[0].accountId)
        XCTAssertEqual(stats.monthlySchedule[0].duePaise, 100_050)
    }

    func testUnknownScopesAndActivityTypesDoNotFail() throws {
        let auth: EmilyAuthStatus = try EmilyFixtures.decode(EmilyFixtures.auth(["emis:read", "future:thing"]))
        XCTAssertTrue(auth.allows(.emisRead))
        XCTAssertTrue(auth.missingScopes.contains(.auditRead))
        XCTAssertFalse(auth.missingScopes.contains(.emisRead))

        let entry: EmilyActivity = try EmilyFixtures.decode("""
        {"id":"1","actor":"x","action":"y","entity_type":"future","summary":"Did it","metadata":null,
         "created_at":"2030-01-01T00:00:00Z"}
        """)
        XCTAssertNil(entry.type)
    }

    func testOnlyExtrasAreOptionalScopes() {
        XCTAssertEqual(EmilyScope.allCases.filter(\.isOptional), [.auditRead, .exportRead, .remindersRun])
        XCTAssertNil(EmilyScope(rawValue: "tokens:admin"))
    }

    // MARK: - Drafts

    func testDraftRoundTripsAnEMI() throws {
        let emi = try decodeEMI(EmilyFixtures.emi(version: 7))
        let fields = try EmilyEMIDraft(emi).fields(expectedVersion: emi.version)
        var expected = EmilyFixtures.fields
        expected.tagIds = ["tag-1"]
        expected.expectedVersion = 7
        XCTAssertEqual(fields, expected)
    }

    func testDraftRejectsWhatTheServerWould() throws {
        var valid = EmilyEMIDraft(startMonth: EmilyFixtures.fields.startMonth)
        valid.name = "Desk"
        valid.merchant = "Shop"
        valid.amount = "1000"
        valid.duration = "2"
        XCTAssertNoThrow(try valid.fields())

        let changes: [(String, (inout EmilyEMIDraft) -> Void)] = [
            ("blank name", { $0.name = "  " }),
            ("long merchant", { $0.merchant = String(repeating: "a", count: 61) }),
            ("zero amount", { $0.amount = "0" }),
            ("too many months", { $0.duration = "601" }),
            ("nobody named", { $0.beneficiary = .other }),
            ("rate", { $0.rate = "101" }),
            ("fee", { $0.fee = "abc" }),
        ]
        for (label, change) in changes {
            var draft = valid
            change(&draft)
            XCTAssertThrowsError(try draft.fields(), label)
        }
    }

    func testNoCostSendsAZeroRate() throws {
        var draft = EmilyEMIDraft(try decodeEMI(EmilyFixtures.emi()))
        draft.rate = "12"
        draft.isNoCost = true
        XCTAssertEqual(try draft.fields().interestRateBps, 0)
    }

    func testReportsFieldsTheServerKept() throws {
        let saved = try decodeEMI(EmilyFixtures.emi(extra: #""account_id":"a","account_name":"Card","#))
        XCTAssertEqual(EmilyFixtures.fields.keptByServer(in: saved).count, 1)
        var linked = EmilyFixtures.fields
        linked.accountId = "a"
        XCTAssertEqual(linked.keptByServer(in: saved), [])
    }

    // MARK: - Filtering

    func testFilters() throws {
        let emis = try [
            decodeEMI(EmilyFixtures.emi(id: "1", name: "Desk")),
            decodeEMI(EmilyFixtures.emi(id: "2", name: "Chair", overdue: true)),
            decodeEMI(EmilyFixtures.emi(id: "3", name: "Lamp", status: "done")),
            decodeEMI(EmilyFixtures.emi(id: "4", name: "Sofa", archived: true)),
        ]
        func ids(_ filter: EmilyFilter) -> [String] { filter.apply(to: emis).map(\.id) }

        XCTAssertEqual(ids(EmilyFilter()), ["2", "1"], "sorted by name when due on the same day")
        XCTAssertEqual(ids(EmilyFilter(status: .overdue)), ["2"])
        XCTAssertEqual(ids(EmilyFilter(status: .done)), ["3"])
        XCTAssertEqual(ids(EmilyFilter(status: .upcoming)), [])
        XCTAssertEqual(ids(EmilyFilter(status: .all)), ["2", "1", "3"])
        XCTAssertEqual(ids(EmilyFilter(status: .archived)), ["4"])
        XCTAssertEqual(ids(EmilyFilter(status: .all, query: " des ")), ["1"])
        XCTAssertEqual(ids(EmilyFilter(status: .all, query: "home")).count, 3, "searches tags")
        XCTAssertEqual(ids(EmilyFilter(status: .all, beneficiary: .other)), [])
        XCTAssertEqual(ids(EmilyFilter(status: .all, tagID: "tag-2")), [])
        XCTAssertEqual(ids(EmilyFilter(status: .all, accountID: "a")), [])
    }
}
