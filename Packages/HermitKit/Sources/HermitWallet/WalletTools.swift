import Foundation
import HermitCore

/// A swap the assistant prepared for the user to review. Nothing has moved; the Swap sheet opens prefilled and the
/// user taps Review, sees the approval sheet and approves with Face ID (or doesn't).
public struct SwapIntent: Sendable, Equatable, Identifiable {
    public let id = UUID()
    public let from: Chain
    public let fromSymbol: String
    public let to: Relay.Place
    public let toSymbol: String
    public let amount: String
    public let origin: ActionOrigin
    /// The policy's verdict at preparation time (re-checked on Review with the live quote).
    public let verdict: PolicyVerdict
    public init(from: Chain, fromSymbol: String, to: Relay.Place, toSymbol: String, amount: String, origin: ActionOrigin, verdict: PolicyVerdict) {
        self.from = from; self.fromSymbol = fromSymbol; self.to = to; self.toSymbol = toSymbol; self.amount = amount; self.origin = origin; self.verdict = verdict
    }
    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// Wallet tools the on-device model (and Hermit 1.2) can call. Names and parameters follow the tool contract
/// (hermit-lab/train/hermit_tools.json): `get_balances`, `prepare_swap`; plus `get_quote` for a priced answer without
/// opening anything. Quotes come from Relay. The assistant only prepares: `prepare_swap` runs the spending policy as
/// `.agent` and hands a `SwapIntent` to the UI, which still needs the user's approval.
@MainActor
public final class WalletTools {
    public let service: WalletService
    /// Set by the app: opens the Swap review for a prepared intent.
    public var presentSwap: (@MainActor (SwapIntent) -> Void)?

    public init(service: WalletService) { self.service = service }

    /// OpenAI-style function definitions, the same shape as hermit_tools.json.
    public static let definitionsJSON = #"""
    [
      {"type": "function", "function": {"name": "get_balances", "description": "Get the user's wallet holdings: a list of {symbol, chain, amount, usd}. Optionally filter to one chain.", "parameters": {"type": "object", "properties": {"chain": {"type": "string", "description": "Optional chain filter, e.g. 'ethereum', 'base', 'arbitrum', 'bsc', 'solana'."}}, "required": []}}},
      {"type": "function", "function": {"name": "get_quote", "description": "Get a live Relay quote for a swap or bridge without preparing anything: amount out, dollar values, fee and time. Chains: ethereum, base, arbitrum, bsc, polygon, monad, solana, hyperliquid (USDC destination only).", "parameters": {"type": "object", "properties": {"from_symbol": {"type": "string"}, "from_chain": {"type": "string"}, "to_symbol": {"type": "string"}, "to_chain": {"type": "string"}, "amount": {"type": "number", "description": "Amount of from_symbol."}}, "required": ["from_symbol", "from_chain", "to_symbol", "to_chain", "amount"]}}},
      {"type": "function", "function": {"name": "prepare_swap", "description": "Prepare a swap or bridge (Relay) and open the Swap/Bridge review screen for the user to approve. Nothing is executed by this call. Output always goes to the user's own address.", "parameters": {"type": "object", "properties": {"from_symbol": {"type": "string"}, "from_chain": {"type": "string"}, "to_symbol": {"type": "string"}, "to_chain": {"type": "string"}, "amount": {"type": "number", "description": "Amount of from_symbol to swap."}}, "required": ["from_symbol", "from_chain", "to_symbol", "to_chain", "amount"]}}}
    ]
    """#
    public static let names: Set<String> = ["get_balances", "get_quote", "prepare_swap"]
    /// The route name in tool results and step lines.
    public static let route = "Relay"
    /// A swap that loses more than this share of its value is never prepared by the assistant.
    public static let agentMaxLoss = 0.10

    /// "base", "bsc", "hl"… to a place.
    public static func place(_ name: String) -> Relay.Place? {
        let n = name.lowercased().trimmingCharacters(in: .whitespaces)
        switch n {
        case "hyperliquid", "hl", "hypercore": return .hyperliquid
        case "bsc", "bnb", "bnb chain", "binance smart chain": return .chain(.bnb)
        case "eth", "ethereum", "mainnet": return .chain(.ethereum)
        case "arb", "arbitrum", "arbitrum one": return .chain(.arbitrum)
        case "pol", "polygon", "matic": return .chain(.polygon)
        case "sol", "solana": return .chain(.solana)
        default: return Chain.mainnets.first { $0.id == n || $0.name.lowercased() == n }.map { .chain($0) }
        }
    }

    /// Runs a tool and returns its JSON result (errors are JSON too, so the model can explain them).
    public func call(_ name: String, arguments: [String: Any]) async -> String {
        do {
            switch name {
            case "get_balances": return try await balances(chain: arguments["chain"] as? String)
            case "get_quote": return try await quote(arguments, prepare: false)
            case "prepare_swap": return try await quote(arguments, prepare: true)
            default: return Self.json(["error": "unknown tool \(name)"])
            }
        } catch {
            return Self.json(["error": (error as? LocalizedError)?.errorDescription ?? "\(error)"])
        }
    }

    public func call(_ name: String, argumentsJSON: String) async -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8))) as? [String: Any] ?? [:]
        return await call(name, arguments: args)
    }

    func balances(chain: String?) async throws -> String {
        guard let w = service.selected else { return Self.json(["holdings": [Any](), "note": "No wallet on this device yet."]) }
        var chains = Chain.mainnets
        if let c = chain, !c.isEmpty {
            guard let p = Self.place(c), case .chain(let ch) = p else { return Self.json(["error": "Unknown chain \(c)."]) }
            chains = [ch]
        }
        async let pricesA = PriceFeed.shared.quotes()
        let r = await service.fetchBalances(for: w, chains: chains)
        let prices = await pricesA
        var rows: [[String: Any]] = []
        for c in chains {
            for b in r.balances[c.id] ?? [] where b.amount > 0 {
                let amount = Units.format(b.amount, decimals: b.decimals)
                var row: [String: Any] = ["symbol": b.symbol, "chain": c.id, "amount": amount]
                let px = TokenTable.stableSymbols.contains(b.symbol) ? 1 : prices[b.symbol]?.usd
                if let px, let a = Double(amount) { row["usd"] = (a * px * 100).rounded() / 100 }
                rows.append(row)
            }
        }
        var out: [String: Any] = ["holdings": rows]
        // Only the selected wallet is read, while the Wallets page totals every wallet: with more than one wallet, say
        // which one this is and name the others, so the two aren't mixed up (the shape the model is trained on).
        let others = service.wallets.filter { $0.id != w.id }.map(\.name)
        if !others.isEmpty {
            out["wallet"] = w.name
            out["note"] = "Showing the selected wallet (\(w.name)). Other wallets: \(others.joined(separator: ", "))."
        }
        if !r.failed.isEmpty { out["unreachable"] = r.failed.map(\.id) }
        return Self.json(out)
    }

    func quote(_ a: [String: Any], prepare: Bool) async throws -> String {
        guard let fs = a["from_symbol"] as? String, let fc = (a["from_chain"] as? String).flatMap(Self.place),
              let ts = a["to_symbol"] as? String, let tc = (a["to_chain"] as? String).flatMap(Self.place),
              let amt = (a["amount"] as? NSNumber)?.doubleValue ?? (a["amount"] as? String).flatMap(Double.init), amt > 0 else {
            return Self.json(["error": "Need from_symbol, from_chain, to_symbol, to_chain and a positive amount."])
        }
        guard case .chain(let from) = fc else { return Self.json(["error": "Hermit can't send from \(fc.name); it can only receive there."]) }
        guard let w = service.selected else { return Self.json(["error": "Create or import a wallet first."]) }
        let fromToken = try service.resolveToken(fs, on: from)
        var toToken: Token? = nil
        if case .chain(let toChain) = tc { toToken = try service.resolveToken(ts, on: toChain) }
        let decimals = fromToken?.decimals ?? from.nativeDecimals
        let value = try Units.parse(String(format: "%.\(min(decimals, 12))f", amt), decimals: decimals)
        let user = w.address(on: from)
        let recipient: String
        switch tc { case .hyperliquid: recipient = w.evmAddress; case .chain(let c): recipient = w.address(on: c) }
        let q = try await Relay.quote(from: fc, fromToken: fromToken, to: tc, toToken: toToken, amount: value, user: user, recipient: recipient)
        let out_ = Units.approx(q.amountOut)
        var out: [String: Any] = [
            "route": Self.route, "from": "\(Units.format(value, decimals: decimals)) \(fs.uppercased()) on \(from.name)",
            "to": "about \(out_) \(ts.uppercased()) on \(tc.name)", "amount_out": out_, "seconds": q.seconds,
            "fee_usd": (q.feeUSD * 100).rounded() / 100,
        ]
        if let u = q.amountInUSD { out["amount_in_usd"] = (u * 100).rounded() / 100 }
        if let u = q.amountOutUSD { out["amount_out_usd"] = (u * 100).rounded() / 100 }
        if let i = q.amountInUSD, let o = q.amountOutUSD { out["total_cost_usd"] = (max(i - o, 0) * 100).rounded() / 100 }
        // A swap that loses more than 3% of its value is flagged; the assistant may not prepare one that loses over 10%.
        var lossWarnings: [String] = []
        var loss: Double? = nil
        if let i = q.amountInUSD, let o = q.amountOutUSD, i > 0 {
            loss = (i - o) / i
            if loss! > 0.03 { lossWarnings.append("This swap loses about \(Int((loss! * 100).rounded()))% of its value to fees and price.") }
        }
        if !lossWarnings.isEmpty { out["warnings"] = lossWarnings }
        guard prepare else { return Self.json(out) }
        if let loss, loss > Self.agentMaxLoss {
            out["status"] = "blocked"; out["reasons"] = lossWarnings
            out["note"] = "Nothing was prepared. Tell the user why. They can still swap it themselves from the Swap screen."
            return Self.json(out)
        }
        let verdict = service.policy.evaluate(usd: q.spendUSD, payee: nil, origin: .agent)
        out["policy"] = verdict.decision.rawValue
        if verdict.decision == .block {
            out["status"] = "blocked"; out["reasons"] = verdict.blocks
            out["note"] = "Nothing was prepared. Tell the user why."
            return Self.json(out)
        }
        let intent = SwapIntent(from: from, fromSymbol: fromToken?.symbol ?? from.nativeSymbol, to: tc, toSymbol: ts, amount: Units.format(value, decimals: decimals),
                                origin: .agent, verdict: verdict)
        presentSwap?(intent)
        out["status"] = "prepared_for_review"
        let warnings = verdict.warnings + lossWarnings
        if !warnings.isEmpty { out["warnings"] = warnings }
        out["note"] = "Nothing has moved. The Swap review is open with this \(Self.route) quote; the user approves it with Face ID or cancels."
        return Self.json(out)
    }

    static func json(_ o: [String: Any]) -> String {
        (try? JSONSerialization.safeData(withJSONObject: o, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }
}
