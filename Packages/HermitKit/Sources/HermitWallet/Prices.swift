import Foundation

/// A USD price with its 24-hour change, from CoinGecko's free `simple/price` endpoint (no key).
public struct PriceQuote: Equatable, Sendable {
    public let usd: Double
    /// Percent, e.g. 1.5 for +1.5%. nil when the source gave none.
    public let change24h: Double?
}

/// USD prices for the coins the wallet holds. Mainnet symbols only: testnet coins have no price and get none.
/// From CoinGecko. On any failure the answer is simply missing, never a guess, and prices older than `staleAfter` are never served as live.
public actor PriceFeed {
    public static let shared = PriceFeed()

    /// Symbol -> CoinGecko id. USDT0 is Tether's omnichain USDT, priced as USDT; USDC.e is bridged USDC.
    public static let ids: [String: String] = [
        "ETH": "ethereum", "BNB": "binancecoin", "SOL": "solana", "MON": "monad", "POL": "polygon-ecosystem-token",
        "USDC": "usd-coin", "USDC.e": "usd-coin", "USDT": "tether", "USDT0": "tether",
    ]


    /// Cached prices are dropped after this long without a successful fetch.
    public static let staleAfter: TimeInterval = 15 * 60

    let session: URLSession
    let maxAge: TimeInterval
    private var cache: [String: PriceQuote] = [:]
    private var fetched: Date?

    public init(session: URLSession = .shared, maxAge: TimeInterval = 60) {
        self.session = session; self.maxAge = maxAge
    }

    /// When the prices `quotes()` serves were fetched. nil before the first success.
    public var updated: Date? { fetched }
    /// True when the last good prices are more than five minutes old (the feeds have been failing), so the UI can say so.
    public var stale: Bool { fetched.map { Date().timeIntervalSince($0) > 5 * 60 } ?? true }

    /// The latest quotes, refetched when older than `maxAge`. Symbols neither source answered for are left out.
    public func quotes() async -> [String: PriceQuote] {
        if let f = fetched, Date().timeIntervalSince(f) < maxAge, !cache.isEmpty { return cache }
        let out = await coinGecko()
        if !out.isEmpty { cache = out; fetched = Date(); return cache }
        // Nothing answered: keep what we had while it's recent; callers show "no price" once it's empty.
        if let f = fetched, Date().timeIntervalSince(f) < Self.staleAfter { return cache }
        cache = [:]
        return [:]
    }

    func coinGecko() async -> [String: PriceQuote] {
        let ids = Set(Self.ids.values).sorted().joined(separator: ",")
        guard let url = URL(string: "https://api.coingecko.com/api/v3/simple/price?ids=\(ids)&vs_currencies=usd&include_24hr_change=true") else {
            return [:]
        }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await session.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONDecoder().decode([String: [String: Double?]].self, from: data) else {
            return [:]
        }
        var out: [String: PriceQuote] = [:]
        for (sym, id) in Self.ids {
            if let q = json[id], let usd = q["usd"] ?? nil, usd > 0 { out[sym] = PriceQuote(usd: usd, change24h: q["usd_24h_change"] ?? nil) }
        }
        return out
    }

}
