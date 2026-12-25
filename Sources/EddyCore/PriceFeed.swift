import Foundation

/// Current list prices from models.dev, an open price list kept up to date by its community.
/// The request carries nothing about you or your usage: it downloads the same public file for everyone.
public struct PriceFeed: Codable, Sendable {
    public var fetched: Date
    public var rates: [String: Rate]

    public static let source = URL(string: "https://models.dev/api.json")!
    /// First-party prices only. Resellers list the same models at their own rates.
    static let providers = ["anthropic", "openai", "xai", "google"]

    public enum Failure: LocalizedError {
        case server(Int), unreadable
        public var errorDescription: String? {
            switch self {
            case .server(let code): "models.dev answered with an error (\(code))."
            case .unreadable: "The price list was not in the expected format."
            }
        }
    }

    public static func fetch() async throws -> PriceFeed {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        let (data, response) = try await URLSession(configuration: configuration).data(from: source)
        if let code = (response as? HTTPURLResponse)?.statusCode, code != 200 { throw Failure.server(code) }
        return try PriceFeed(json: data)
    }

    public init(json data: Data, fetched: Date = .now) throws {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Failure.unreadable }
        var rates: [String: Rate] = [:]
        for provider in Self.providers {
            guard let models = (root[provider] as? [String: Any])?["models"] as? [String: Any] else { continue }
            for (id, value) in models {
                guard let cost = (value as? [String: Any])?["cost"] as? [String: Any], let base = Self.tier(cost, provider) else { continue }
                var rate = Rate(base: base)
                if let tier = (cost["tiers"] as? [[String: Any]])?.first(where: { ($0["tier"] as? [String: Any])?["type"] as? String == "context" }),
                   let long = Self.tier(tier, provider), let size = number((tier["tier"] as? [String: Any])?["size"]) {
                    rate.long = long
                    // xAI charges the higher price from the threshold itself, the others from one token past it.
                    rate.longFrom = Int(size) + (provider == "xai" ? 0 : 1)
                }
                let key = Pricing.canonical(id)
                // A dated snapshot must not replace the price of the model it is a snapshot of.
                if rates[key] == nil || key == id { rates[key] = rate }
            }
        }
        // A short list means the format changed, and half a price list is worse than an old one.
        guard rates.count >= 20 else { throw Failure.unreadable }
        self.fetched = fetched
        self.rates = rates
    }

    private static func tier(_ c: [String: Any], _ provider: String) -> Rate.Tier? {
        guard let input = number(c["input"]), let output = number(c["output"]),
              (0...1000).contains(input), (0...5000).contains(output), output > 0 else { return nil }
        let write = number(c["cache_write"]) ?? input
        // The list has one cache-write price. Both providers that sell a longer cache price it off input.
        let long = switch provider {
        case "anthropic": input * 2
        case "openai": write > input ? input * 2.5 : input
        default: write
        }
        return Rate.Tier(input: input, output: output, cacheRead: number(c["cache_read"]) ?? input, cacheWrite: write, cacheWriteLong: long)
    }

    static func file(in folder: URL) -> URL { folder.appending(path: "price-feed.json") }

    public static func load(from folder: URL) -> PriceFeed? {
        guard let data = try? Data(contentsOf: file(in: folder)) else { return nil }
        return try? JSONDecoder().decode(PriceFeed.self, from: data)
    }

    public func save(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: Self.file(in: folder), options: .atomic)
    }
}

/// One model whose price moved in an update.
public struct PriceChange: Identifiable, Sendable {
    public let model: String
    public let old: Rate
    public let new: Rate
    public var id: String { model }

    public static func between(_ old: Pricing, _ new: Pricing, models: Set<String>) -> [PriceChange] {
        models.sorted().compactMap { m in
            guard let a = old.rates[m], let b = new.rates[m], !a.isClose(to: b) else { return nil }
            return PriceChange(model: m, old: a, new: b)
        }
    }
}
