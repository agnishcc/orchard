import Foundation
import XCTest
@testable import Orchard

/// Stands in for the Emily server: answers by route and records what was sent.
final class EmilyFakeServer: @unchecked Sendable {
    struct Request: Sendable {
        let method: String
        /// Without `/api/v1/`.
        let path: String
        let query: [String: String]
        let headers: [String: String]
        let body: Data

        var route: String { "\(method) \(path)" }
        var idempotencyKey: String? { headers["Idempotency-Key"] }

        func json() throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        }
    }

    enum Reply: Sendable {
        case json(String, status: Int = 200)
        case csv(String)
        case svg(String)
        case networkError(URLError.Code)
    }

    static let shared = EmilyFakeServer()

    private let lock = NSLock()
    private var replies: [String: [Reply]] = [:]
    private var recorded: [Request] = []

    var requests: [Request] { lock.withLock { recorded } }

    func requests(_ route: String) -> [Request] {
        requests.filter { $0.route == route }
    }

    /// Answers `route` with each reply in turn, repeating the last.
    func on(_ route: String, _ next: Reply...) {
        lock.withLock { replies[route] = next }
    }

    func reset() {
        lock.withLock {
            replies = [:]
            recorded = []
        }
    }

    /// Everything a refresh loads.
    func onRefresh(emis: [String] = [], scopes: [EmilyScope] = EmilyScope.allCases) {
        on("GET auth/me", .json(EmilyFixtures.auth(scopes.map(\.rawValue))))
        on("GET emis", .json(EmilyFixtures.page(emis, total: emis.count)))
        on("GET accounts", .json(#"{"items":[]}"#))
        on("GET tags", .json(#"{"items":[]}"#))
        on("GET stats", .json(EmilyFixtures.stats))
    }

    func handle(_ request: URLRequest) throws -> (HTTPURLResponse, Data) {
        let url = try XCTUnwrap(request.url)
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let received = Request(
            method: request.httpMethod ?? "",
            path: url.path.replacingOccurrences(of: "/api/v1/", with: ""),
            query: Dictionary(
                (components?.queryItems ?? []).map { ($0.name, $0.value ?? "") },
                uniquingKeysWith: { first, _ in first }
            ),
            headers: request.allHTTPHeaderFields ?? [:],
            body: Self.body(of: request)
        )
        let reply: Reply = lock.withLock {
            recorded.append(received)
            guard let queue = replies[received.route], let next = queue.first else {
                return .json(#"{"code":"not_found","message":"no reply set"}"#, status: 404)
            }
            if queue.count > 1 { replies[received.route] = Array(queue.dropFirst()) }
            return next
        }
        switch reply {
        case .networkError(let code):
            throw URLError(code)
        case .json(let text, let status):
            return try Self.response(url, status, "application/json", text)
        case .csv(let text):
            return try Self.response(url, 200, "text/csv; charset=utf-8", text)
        case .svg(let text):
            return try Self.response(url, 200, "image/svg+xml", text)
        }
    }

    private static func response(
        _ url: URL, _ status: Int, _ type: String, _ text: String
    ) throws -> (HTTPURLResponse, Data) {
        let response = try XCTUnwrap(HTTPURLResponse(
            url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": type]
        ))
        return (response, Data(text.utf8))
    }

    /// URLSession hands URLProtocol the body as a stream.
    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(contentsOf: buffer[0..<count])
        }
        return data
    }
}

final class EmilyMockURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            let (response, data) = try EmilyFakeServer.shared.handle(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    static func makeClient() -> EmilyClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [EmilyMockURLProtocol.self]
        return EmilyClient(session: URLSession(configuration: config))
    }
}

@MainActor
final class EmilyInMemoryTokenStore: EmilyTokenStoring {
    var value = ""
    var shouldFailWrite = false

    func readToken() -> String { value }

    func writeToken(_ token: String) -> Bool {
        guard !shouldFailWrite else { return false }
        value = token
        return true
    }
}

enum EmilyFixtures {
    static let connection = EmilyConnection(
        baseURL: URL(string: "https://emily.example.com")!,
        apiToken: "test-token"
    )

    static func decode<T: Decodable>(_ json: String, as type: T.Type = T.self) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: Data(json.utf8))
    }

    static func auth(_ scopes: [String]) -> String {
        let list = scopes.map { "\"\($0)\"" }.joined(separator: ",")
        return #"{"authenticated":true,"actor":"token:phone","auth_type":"token","scopes":[\#(list)]}"#
    }

    static func page(_ emis: [String], total: Int, offset: Int = 0) -> String {
        #"{"items":[\#(emis.joined(separator: ","))],"total":\#(total),"limit":200,"offset":\#(offset)}"#
    }

    static func payment(id: String = "pay-1", emi: String = "emi-1", period: String = "2030-01", kind: String = "regular") -> String {
        """
        {"id":"\(id)","emi_id":"\(emi)","period":"\(period)","amount_paise":100050,"paid_on":"2030-01-05",
         "method":"","kind":"\(kind)","note":"","created_at":"2030-01-05T04:00:00.123456789Z"}
        """
    }

    /// Two months of ₹1,000.50, the first of them due on 5 January 2030.
    static func emi(
        id: String = "emi-1",
        name: String = "Desk",
        version: Int = 1,
        status: String = "active",
        archived: Bool = false,
        prepaidPaise: Int = 0,
        overdue: Bool = false,
        firstMonthPayment: String? = nil,
        extra: String = ""
    ) -> String {
        let paid = firstMonthPayment != nil
        let paidPaise = paid ? 100_050 : prepaidPaise
        return """
        {"id":"\(id)","name":"\(name)","merchant":"Shop","amount_paise":100050,"duration_months":2,
         "start_month":"2030-01","end_month":"2030-02","due_day":5,"note":"","beneficiary":"self",
         "tags":[{"id":"tag-1","name":"Home","color":"#2563EB","created_at":"2030-01-01T00:00:00Z"}],
         "cost":{"processing_fee_paise":0,"no_cost_emi":false,"total_installments_paise":200100,
                 "total_payable_paise":200100},
         "version":\(version),"created_at":"2030-01-01T00:00:00Z","updated_at":"2030-01-01T00:00:00Z",
         \(archived ? "\"archived_at\":\"2030-01-02T00:00:00Z\"," : "")\(extra)
         "status":"\(status)","foreclosed":false,"total_paise":200100,"paid_paise":\(paidPaise),
         "remaining_paise":\(200_100 - paidPaise),"paid_months":\(paid ? 1 : 0),"remaining_months":\(paid ? 1 : 2),
         "progress":0.5,"overdue_count":\(overdue ? 1 : 0),"overdue_paise":\(overdue ? 100_050 : 0),
         "next_due":{"period":"\(paid ? "2030-02" : "2030-01")","due_date":"\(paid ? "2030-02-05" : "2030-01-05")",
                     "amount_paise":100050,"days_until":4,"overdue":\(overdue)},
         "months":[
          {"index":1,"period":"2030-01","due_date":"2030-01-05","scheduled_paise":100050,"paid_paise":\(paidPaise),
           "prepay_paise":\(prepaidPaise),"foreclosure_paise":0,"paid":\(paid),"overdue":\(overdue),"due_today":false,"payment_ids":[]},
          {"index":2,"period":"2030-02","due_date":"2030-02-05","scheduled_paise":100050,"paid_paise":0,
           "prepay_paise":0,"foreclosure_paise":0,"paid":false,"overdue":false,"due_today":false,"payment_ids":[]}],
         "payments":[\(firstMonthPayment ?? "")]}
        """
    }

    /// As of 1 January 2030.
    static let stats = """
    {"summary":{"as_of":"2030-01-01",
      "totals":{"total_emis":1,"active_emis":1,"upcoming_emis":0,"done_emis":0,"overdue_emis":0,
        "overdue_installments":0,"overdue_paise":0,"monthly_active_paise":100050,"total_scheduled_paise":200100,
        "total_paid_paise":0,"total_remaining_paise":200100,"total_interest_paise":0,"total_processing_fee_paise":0},
      "outstanding":{"self_paise":200100,"other_paise":0,"total_paise":200100},
      "split":{"self_monthly_paise":100050,"other_monthly_paise":0,"self_remaining_paise":200100,
        "other_remaining_paise":0,"by_beneficiary":{"self":200100}},
      "horizon":{"last_emi_month":"2030-02","months_until_debt_free":2,"debt_free_date":"2030-02-05"}},
     "monthly_schedule":[{"period":"2030-01","scheduled_paise":100050,"paid_paise":0,"due_paise":100050,"emi_count":1}],
     "by_account":[{"name":"Unassigned","issuer":"","emi_count":1,"active_emi_count":1,
        "monthly_active_paise":100050,"remaining_paise":200100}],
     "by_tag":[{"tag_id":"tag-1","name":"Home","color":"#2563EB","emi_count":1,"active_emi_count":1,
        "monthly_active_paise":100050,"remaining_paise":200100}]}
    """

    static func activity(_ ids: [String], limit: Int) -> String {
        let items = ids.map {
            """
            {"id":"\($0)","actor":"token:phone","action":"emi.create","entity_type":"emi","entity_id":"emi-1",
             "summary":"Created EMI Desk","metadata":{"amount_paise":1},"created_at":"2030-01-01T10:20:30.123456Z"}
            """
        }
        return #"{"items":[\#(items.joined(separator: ","))],"limit":\#(limit),"offset":0}"#
    }

    static let fields = EmilyEMIFields(
        name: "Desk", merchant: "Shop", amountPaise: 100_050, durationMonths: 2,
        startMonth: EmilyMonth(year: 2030, month: 1)!, dueDay: 5, note: "",
        beneficiary: .me, beneficiaryName: nil, accountId: nil, tagIds: [],
        principalPaise: nil, interestRateBps: nil, processingFeePaise: 0, noCostEmi: false
    )
}
