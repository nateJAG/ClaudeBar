import Foundation

enum FetchError: Error, CustomStringConvertible {
    case noCredentials
    case tokenExpired
    case rateLimited
    case http(Int)
    case network(String)
    case decode

    var description: String {
        switch self {
        case .noCredentials: return "No Claude Code credentials found"
        case .tokenExpired:  return "Token expired — run `claude` once to refresh"
        case .rateLimited:   return "Rate limited — will retry"
        case .http(let c):   return "HTTP \(c)"
        case .network(let m): return m
        case .decode:        return "Unexpected response format"
        }
    }
}

enum Fetchers {

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    // MARK: Plan limits (unofficial OAuth endpoint used by Claude Code /usage)

    static func planUsage(completion: @escaping (Result<PlanUsage, FetchError>) -> Void) {
        guard let creds = Credentials.claudeOAuthToken() else {
            completion(.failure(.noCredentials)); return
        }
        guard !creds.expired else {
            completion(.failure(.tokenExpired)); return
        }

        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.httpMethod = "GET"
        req.setValue("Bearer \(creds.token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Required — without a claude-code UA this endpoint 429s aggressively.
        req.setValue("claude-code/2.1.0", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { data, resp, err in
            if let err = err { completion(.failure(.network(err.localizedDescription))); return }
            guard let http = resp as? HTTPURLResponse else { completion(.failure(.decode)); return }
            switch http.statusCode {
            case 200:
                guard let data = data,
                      let usage = try? JSONDecoder().decode(PlanUsage.self, from: data) else {
                    completion(.failure(.decode)); return
                }
                completion(.success(usage))
            case 401:
                // Server rejected the cached token — drop it so the next poll
                // re-reads the Keychain (Claude Code may have refreshed it).
                Credentials.invalidateOAuthCache()
                completion(.failure(.tokenExpired))
            case 429: completion(.failure(.rateLimited))
            default:  completion(.failure(.http(http.statusCode)))
            }
        }.resume()
    }

    // MARK: Month-to-date API spend (official Admin API)

    static func monthToDateSpend(completion: @escaping (Result<Double, FetchError>) -> Void) {
        guard let key = Credentials.adminKey() else {
            completion(.failure(.noCredentials)); return
        }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date()
        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: now))!

        let iso = ISO8601DateFormatter()
        var comps = URLComponents(string: "https://api.anthropic.com/v1/organizations/cost_report")!
        comps.queryItems = [
            .init(name: "starting_at", value: iso.string(from: monthStart)),
            .init(name: "ending_at", value: iso.string(from: now)),
            .init(name: "bucket_width", value: "1d"),
            .init(name: "limit", value: "31"),
        ]

        fetchCostPages(url: comps.url!, key: key, runningTotal: 0, completion: completion)
    }

    private static func fetchCostPages(url: URL, key: String, runningTotal: Double,
                                       completion: @escaping (Result<Double, FetchError>) -> Void) {
        var req = URLRequest(url: url)
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        session.dataTask(with: req) { data, resp, err in
            if let err = err { completion(.failure(.network(err.localizedDescription))); return }
            guard let http = resp as? HTTPURLResponse else { completion(.failure(.decode)); return }
            guard http.statusCode == 200 else {
                completion(.failure(http.statusCode == 429 ? .rateLimited : .http(http.statusCode)))
                return
            }
            guard let data = data,
                  let report = try? JSONDecoder().decode(CostReport.self, from: data) else {
                completion(.failure(.decode)); return
            }
            let pageTotal = report.data
                .flatMap { $0.results ?? [] }
                .reduce(0) { $0 + $1.amountUSD }
            let total = runningTotal + pageTotal

            if report.hasMore == true, let next = report.nextPage,
               var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                var items = (comps.queryItems ?? []).filter { $0.name != "page" }
                items.append(.init(name: "page", value: next))
                comps.queryItems = items
                fetchCostPages(url: comps.url!, key: key, runningTotal: total, completion: completion)
            } else {
                completion(.success(total))
            }
        }.resume()
    }
}
