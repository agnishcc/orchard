import XCTest
@testable import Orchard

final class EmilyClientTests: XCTestCase {
    private let server = EmilyFakeServer.shared
    private let client = EmilyMockURLProtocol.makeClient()
    private let connection = EmilyFixtures.connection

    override func setUp() {
        super.setUp()
        server.reset()
    }

    func testSendsTheTokenToTheVersionedPath() async throws {
        server.on("GET auth/me", .json(EmilyFixtures.auth(["emis:read"])))
        let auth = try await client.authStatus(connection)
        XCTAssertEqual(auth.scopes, ["emis:read"])
        XCTAssertEqual(server.requests.first?.headers["Authorization"], "Bearer test-token")
    }

    func testLoadsEveryPageOfEMIs() async throws {
        server.on(
            "GET emis",
            .json(EmilyFixtures.page([EmilyFixtures.emi(id: "1"), EmilyFixtures.emi(id: "2")], total: 3)),
            .json(EmilyFixtures.page([EmilyFixtures.emi(id: "3")], total: 3, offset: 2))
        )
        let emis = try await client.allEMIs(connection)
        XCTAssertEqual(emis.map(\.id), ["1", "2", "3"])
        XCTAssertEqual(server.requests.map { $0.query["offset"] }, ["0", "2"])
        XCTAssertEqual(server.requests[0].query["limit"], "200")
        XCTAssertEqual(server.requests[0].query["include_archived"], "true")
    }

    func testStartsOverWhenTheListChangesBetweenPages() async throws {
        server.on(
            "GET emis",
            .json(EmilyFixtures.page([EmilyFixtures.emi(id: "1")], total: 2)),
            .json(EmilyFixtures.page([EmilyFixtures.emi(id: "1")], total: 2, offset: 1)),
            .json(EmilyFixtures.page([EmilyFixtures.emi(id: "2"), EmilyFixtures.emi(id: "1")], total: 2))
        )
        let emis = try await client.allEMIs(connection)
        XCTAssertEqual(emis.map(\.id), ["2", "1"])
    }

    func testCreateSendsKeyAndExplicitNulls() async throws {
        server.on("POST emis", .json(EmilyFixtures.emi(), status: 201))
        _ = try await client.createEMI(connection, fields: EmilyFixtures.fields, idempotencyKey: "key-1")
        let request = try XCTUnwrap(server.requests.first)
        XCTAssertEqual(request.idempotencyKey, "key-1")
        let body = try request.json()
        XCTAssertEqual(body["amount_paise"] as? Int, 100_050)
        XCTAssertEqual(body["start_month"] as? String, "2030-01")
        XCTAssertEqual(body["beneficiary"] as? String, "self")
        XCTAssertTrue(body["account_id"] is NSNull)
        XCTAssertTrue(body["interest_rate_bps"] is NSNull)
        XCTAssertNil(body["expected_version"])
    }

    func testUpdateSendsTheVersionAndReportsAConflict() async throws {
        server.on("PATCH emis/emi-1", .json(#"{"code":"version_conflict","message":"stale"}"#, status: 409))
        var fields = EmilyFixtures.fields
        fields.expectedVersion = 4
        do {
            _ = try await client.updateEMI(connection, id: "emi-1", fields: fields)
            XCTFail("Expected a conflict")
        } catch let error as EmilyError {
            XCTAssertTrue(error.isVersionConflict)
            XCTAssertTrue(error.isDefinitiveRejection)
        }
        XCTAssertEqual(try server.requests[0].json()["expected_version"] as? Int, 4)
    }

    func testBulkPaymentBody() async throws {
        server.on("POST payments/bulk", .json(#"{"created":[\#(EmilyFixtures.payment())]}"#, status: 201))
        let item = EmilyBulkItem(emiId: "emi-1", period: EmilyFixtures.fields.startMonth, amountPaise: 100_050)
        let result = try await client.createPayments(
            connection, EmilyBulkPayment(items: [item]), idempotencyKey: "key-2"
        )
        XCTAssertEqual(result.created.map(\.emiId), ["emi-1"])
        XCTAssertEqual(server.requests[0].idempotencyKey, "key-2")
        let items = try XCTUnwrap(server.requests[0].json()["items"] as? [[String: Any]])
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0]["emi_id"] as? String, "emi-1")
        XCTAssertEqual(items[0]["period"] as? String, "2030-01")
        XCTAssertEqual(items[0]["amount_paise"] as? Int, 100_050)
        XCTAssertEqual(items[0]["kind"] as? String, "regular")
    }

    func testPaymentAndForeclosureLeaveOutADayTheServerPicks() async throws {
        server.on("POST emis/emi-1/payments", .json(EmilyFixtures.payment(), status: 201))
        server.on("POST emis/emi-1/foreclose", .json(EmilyFixtures.emi()))
        _ = try await client.createPayment(
            connection, emiID: "emi-1",
            payment: EmilyNewPayment(period: EmilyFixtures.fields.startMonth, kind: .prepay, amountPaise: 5),
            idempotencyKey: "a"
        )
        _ = try await client.foreclose(
            connection, id: "emi-1", foreclosure: EmilyForeclosure(amountPaise: 9), idempotencyKey: "b"
        )
        let bodies = try server.requests.map { try $0.json() }
        XCTAssertEqual(bodies[0]["kind"] as? String, "prepay")
        XCTAssertEqual(bodies[1]["amount_paise"] as? Int, 9)
        XCTAssertTrue(bodies.allSatisfy { $0["paid_on"] == nil })
        XCTAssertEqual(server.requests.map(\.idempotencyKey), ["a", "b"])
    }

    func testDeleteAcceptsAnEmptyResponse() async throws {
        server.on("DELETE payments/pay-1", .json("", status: 204))
        try await client.deletePayment(connection, id: "pay-1")
        XCTAssertEqual(server.requests.map(\.route), ["DELETE payments/pay-1"])
    }

    func testActivityQuery() async throws {
        server.on("GET audit", .json(EmilyFixtures.activity(["1"], limit: 50)))
        let page = try await client.activity(connection, type: .emi, entityID: "emi-1", offset: 50)
        XCTAssertEqual(page.items.first?.type, .emi)
        XCTAssertEqual(page.limit, 50)
        XCTAssertEqual(
            server.requests[0].query,
            ["entity_type": "emi", "entity_id": "emi-1", "limit": "50", "offset": "50"]
        )
        _ = try await client.activity(connection, type: nil, entityID: nil, offset: 0)
        XCTAssertEqual(server.requests[1].query, ["limit": "50", "offset": "0"])
    }

    func testReminderCheckIsAlwaysADryRun() async throws {
        server.on("POST reminders/run", .json("""
        {"configured":true,"dry_run":true,"evaluated":2,"sent":0,"skipped_already_sent":1,"failed":0,"deliveries":[
          {"emi_id":"1","emi_name":"Desk","period":"2030-01","due_date":"2030-01-05","amount_paise":5,"kind":"due_soon","status":"dry_run"},
          {"emi_id":"2","emi_name":"Lamp","period":"2030-01","due_date":"2030-01-01","amount_paise":5,"kind":"overdue","status":"skipped_already_sent"}]}
        """))
        let preview = try await client.previewReminders(connection)
        XCTAssertEqual(preview.deliveries.map(\.wasAlreadySent), [false, true])
        // The server reads this from the body and sends for real without it.
        let body = try server.requests[0].json()
        XCTAssertEqual(body.count, 1)
        XCTAssertEqual(body["dry_run"] as? Bool, true)
    }

    func testExportsCSVAndRefusesAnythingElse() async throws {
        server.on("GET export/payments.csv", .csv("a,b\n1,2\n"), .json("{}"))
        let data = try await client.exportCSV(connection, .payments, includeArchived: true)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "a,b\n1,2\n")
        XCTAssertEqual(server.requests[0].query, ["include_archived": "true"])
        do {
            _ = try await client.exportCSV(connection, .payments, includeArchived: false)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? EmilyError, .unreadableResponse)
        }
    }

    func testErrors() async throws {
        let cases: [(EmilyFakeServer.Reply, EmilyError, Bool)] = [
            (.json(#"{"code":"unauthorized","message":"no"}"#, status: 401), .unauthorized("no"), true),
            (.json(#"{"code":"forbidden","message":"no"}"#, status: 403), .forbidden("no"), true),
            (.json(#"{"code":"validation_error","message":"bad","fields":{"amount_paise":"too big"}}"#, status: 422),
             .rejected("amount: too big"), true),
            (.json(#"{"code":"timeout","message":"slow"}"#, status: 408), .server(status: 408, message: "slow"), false),
            (.json(#"{"code":"internal_error","message":"oops"}"#, status: 500), .server(status: 500, message: "oops"), false),
            (.json("not json"), .unreadableResponse, false),
            (.networkError(.serverCertificateUntrusted), .tlsUntrusted, false),
        ]
        for (reply, expected, isDefinitive) in cases {
            server.on("GET stats", reply)
            do {
                _ = try await client.stats(connection)
                XCTFail("Expected \(expected)")
            } catch {
                XCTAssertEqual(error as? EmilyError, expected)
                XCTAssertEqual((error as? EmilyError)?.isDefinitiveRejection, isDefinitive)
            }
        }
    }
}
