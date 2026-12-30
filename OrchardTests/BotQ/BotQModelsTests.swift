import XCTest
@testable import Orchard

final class BotQModelsTests: XCTestCase {
    func testAddressParsingNormalizesSchemesAndTrailingSlash() {
        XCTAssertEqual(BotQAddress.parse("botq.example.com")?.absoluteString, "https://botq.example.com")
        XCTAssertEqual(BotQAddress.parse("https://botq.example.com/")?.absoluteString, "https://botq.example.com")
        XCTAssertEqual(BotQAddress.parse("  HTTPS://botq.example.com/sub/  ")?.absoluteString, "https://botq.example.com/sub")
        XCTAssertNil(BotQAddress.parse(""))
        XCTAssertNil(BotQAddress.parse("ftp://botq.example.com"))
    }

    func testIdentifierValidation() {
        XCTAssertTrue(BotQValidation.isValidName("sender"))
        XCTAssertTrue(BotQValidation.isValidName("Helper"))
        XCTAssertTrue(BotQValidation.isValidName("bot_1-test"))
        XCTAssertFalse(BotQValidation.isValidName(""))
        XCTAssertFalse(BotQValidation.isValidName("-bad"))
        XCTAssertFalse(BotQValidation.isValidName("has space"))
        XCTAssertFalse(BotQValidation.isValidName("../etc"))

        XCTAssertTrue(BotQValidation.isValidKind("note"))
        XCTAssertTrue(BotQValidation.isValidKind("spend"))
        XCTAssertFalse(BotQValidation.isValidKind("bad kind"))

        XCTAssertTrue(BotQValidation.isValidThread(""))
        XCTAssertTrue(BotQValidation.isValidThread("statement-reconciliation"))
        XCTAssertFalse(BotQValidation.isValidThread("two words"))
    }

    func testProfileAndMessageDecoding() throws {
        let profileJSON = """
        {
          "ok": true,
          "profiles": [
            {
              "id": "helper",
              "display_name": "Helper",
              "is_default": false,
              "model": "example-model",
              "accent_color": "#c40d0d",
              "has_avatar": true,
              "avatar_etag": "\\"abc-123\\"",
              "has_bot_inbox": true,
              "counts": {
                "total": 10,
                "pending": 5,
                "delayed": 0,
                "leased": 0,
                "done": 5,
                "dead": 0,
                "expired": 0
              },
              "last_message_at": 1797822529
            }
          ]
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(BotQProfilesResponse.self, from: profileJSON)
        XCTAssertTrue(decoded.ok)
        XCTAssertEqual(decoded.profiles.count, 1)
        XCTAssertEqual(decoded.profiles[0].id, "helper")
        XCTAssertEqual(decoded.profiles[0].counts.pending, 5)
        XCTAssertEqual(decoded.profiles[0].counts.done, 5)
        // Older servers don't send bot_type and list only Hermes profiles.
        XCTAssertEqual(decoded.profiles[0].botType, .hermes)

        let msgJSON = """
        {
          "id": 10,
          "inbox": "helper",
          "sender": "external-bot",
          "kind": "spend",
          "body": "Statement ready",
          "status": "pending",
          "priority": 5,
          "attempts": 0,
          "max_attempts": 3,
          "created_at": 1797822529,
          "deliver_at": 1797822529,
          "thread_id": "statement-reconciliation"
        }
        """.data(using: .utf8)!

        let msg = try JSONDecoder().decode(BotQMessage.self, from: msgJSON)
        XCTAssertEqual(msg.id, 10)
        XCTAssertEqual(msg.parsedStatus, .pending)
        XCTAssertTrue(msg.parsedStatus.isActionable)
        XCTAssertEqual(msg.threadID, "statement-reconciliation")
    }

    func testBotTypeDecoding() throws {
        func botType(_ raw: String) throws -> BotQBotType {
            let json = """
            {"id":"b","bot_type":"\(raw)","display_name":"B","is_default":false,"has_avatar":false,"has_bot_inbox":true,
             "counts":{"total":0,"pending":0,"delayed":0,"leased":0,"done":0,"dead":0,"expired":0}}
            """
            return try JSONDecoder().decode(BotQProfile.self, from: Data(json.utf8)).botType
        }
        XCTAssertEqual(try botType("hermes"), .hermes)
        XCTAssertEqual(try botType("external"), .external)
        XCTAssertEqual(try botType("unregistered"), .unregistered)
        XCTAssertEqual(try botType("something-new"), .unregistered)
    }
}
