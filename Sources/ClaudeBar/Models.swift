import Foundation

// MARK: - Plan usage (GET https://api.anthropic.com/api/oauth/usage)
// Fields can be null or missing depending on plan tier / outages — decode defensively.

struct UsageWindow: Decodable {
    let utilization: Double?
    let resetsAt: Date?

    enum CodingKeys: String, CodingKey {
        case utilization
        case resetsAt = "resets_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        utilization = try? c.decodeIfPresent(Double.self, forKey: .utilization)
        if let s = try? c.decodeIfPresent(String.self, forKey: .resetsAt) {
            resetsAt = ISO8601.parse(s)
        } else {
            resetsAt = nil
        }
    }
}

struct ExtraUsage: Decodable {
    let isEnabled: Bool?
    let monthlyLimit: Double?
    let usedCredits: Double?
    let utilization: Double?

    enum CodingKeys: String, CodingKey {
        case isEnabled = "is_enabled"
        case monthlyLimit = "monthly_limit"
        case usedCredits = "used_credits"
        case utilization
    }
}

struct PlanUsage: Decodable {
    let fiveHour: UsageWindow?
    let sevenDay: UsageWindow?
    let sevenDayOpus: UsageWindow?
    let sevenDaySonnet: UsageWindow?
    let extraUsage: ExtraUsage?

    enum CodingKeys: String, CodingKey {
        case fiveHour = "five_hour"
        case sevenDay = "seven_day"
        case sevenDayOpus = "seven_day_opus"
        case sevenDaySonnet = "seven_day_sonnet"
        case extraUsage = "extra_usage"
    }
}

// MARK: - Claude Code OAuth credentials (Keychain / ~/.claude/.credentials.json)

struct ClaudeCredentialsFile: Decodable {
    let claudeAiOauth: OAuthBlob?
}

struct OAuthBlob: Decodable {
    let accessToken: String?
    let expiresAt: Double? // epoch ms
}

// MARK: - Admin cost report (GET /v1/organizations/cost_report)
// "amount" has shipped as both string-decimal and number; accept either.

struct CostReport: Decodable {
    let data: [CostBucket]
    let hasMore: Bool?
    let nextPage: String?

    enum CodingKeys: String, CodingKey {
        case data
        case hasMore = "has_more"
        case nextPage = "next_page"
    }
}

struct CostBucket: Decodable {
    let results: [CostResult]?
}

struct CostResult: Decodable {
    let amountUSD: Double

    enum CodingKeys: String, CodingKey { case amount, currency }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let d = try? c.decode(Double.self, forKey: .amount) {
            amountUSD = d
        } else if let s = try? c.decode(String.self, forKey: .amount), let d = Double(s) {
            amountUSD = d
        } else {
            amountUSD = 0
        }
    }
}

// MARK: - ISO8601 with fractional seconds tolerance

enum ISO8601 {
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func parse(_ s: String) -> Date? {
        // API returns 6-digit fractional seconds; ISO8601DateFormatter only accepts 3.
        // Trim to milliseconds if needed.
        if let d = fractional.date(from: s) ?? plain.date(from: s) { return d }
        if let dotRange = s.range(of: ".") {
            let head = s[..<dotRange.lowerBound]
            let tail = s[dotRange.upperBound...]
            let digits = tail.prefix(while: { $0.isNumber })
            let suffix = tail.dropFirst(digits.count) // timezone part
            let ms = digits.prefix(3)
            let rebuilt = "\(head).\(ms)\(suffix)"
            return fractional.date(from: rebuilt)
        }
        return nil
    }
}
