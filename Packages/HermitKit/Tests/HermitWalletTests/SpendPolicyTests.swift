import XCTest
@testable import HermitWallet

/// The spending policy that holds the user and the assistant to their limits, and the wallet tools' parsing.
final class SpendPolicyTests: XCTestCase {
    func testSpendPolicy() {
        let d = UserDefaults(suiteName: "policy-\(UUID())")!
        let book = AddressBook(defaults: d), limit = SpendLimit(defaults: d)
        let p = SpendPolicy(limit: limit, book: book, defaults: d)
        // The user, to their own address, inside the limit: allowed.
        XCTAssertEqual(p.evaluate(usd: 40, payee: nil, origin: .user).decision, .allow)
        // Over the $500 daily limit: blocked.
        limit.record(usd: 480)
        XCTAssertEqual(p.evaluate(usd: 40, payee: nil, origin: .user).decision, .block)
        // A new address: warned, not blocked.
        let fresh = p.evaluate(usd: 5, payee: ("0x000000000000000000000000000000000000dEaD", .evm), origin: .user)
        XCTAssertEqual(fresh.decision, .warn); XCTAssertTrue(fresh.warnings[0].contains("First payment"))
        // The assistant: capped per move, never to someone else's address, never unpriced.
        XCTAssertEqual(p.evaluate(usd: 5, payee: nil, origin: .agent).decision, .allow)
        XCTAssertEqual(p.evaluate(usd: 25, payee: nil, origin: .agent).decision, .block)   // only $20 left today
        let inj = p.evaluate(usd: 5, payee: ("0x000000000000000000000000000000000000dEaD", .evm), origin: .agent)
        XCTAssertEqual(inj.decision, .block); XCTAssertTrue(inj.blocks.contains { $0.contains("own addresses") })
        XCTAssertEqual(p.evaluate(usd: nil, payee: nil, origin: .agent).decision, .block)
        let d2 = UserDefaults(suiteName: "policy-\(UUID())")!
        let p2 = SpendPolicy(limit: SpendLimit(defaults: d2), book: AddressBook(defaults: d2), defaults: d2)
        XCTAssertEqual(p2.evaluate(usd: 150, payee: nil, origin: .agent).decision, .block)  // over the $100 assistant cap
        XCTAssertEqual(p2.evaluate(usd: 150, payee: nil, origin: .user).decision, .allow)
    }

    /// AI-prepared Hyperliquid trades: margin counts toward the daily limit and the assistant's per-move cap.
    func testSpendPolicyAgentTrade() {
        let d = UserDefaults(suiteName: "policy-\(UUID())")!
        let limit = SpendLimit(defaults: d)
        let p = SpendPolicy(limit: limit, book: AddressBook(defaults: d), defaults: d)
        let small = p.evaluateAgentTrade(marginUSD: 20)
        XCTAssertEqual(small.decision, .allow)
        XCTAssertTrue(small.passed.contains { $0.contains("per-move cap") })
        let close = p.evaluateAgentTrade(marginUSD: 90)                       // close to the $100 cap: warned, not blocked
        XCTAssertEqual(close.decision, .warn)
        let over = p.evaluateAgentTrade(marginUSD: 150)                      // over the $100 assistant cap
        XCTAssertEqual(over.decision, .block)
        XCTAssertTrue(over.blocks.contains { $0.contains("margin per trade") })
        XCTAssertEqual(p.evaluateAgentTrade(marginUSD: 0).decision, .block)
        XCTAssertEqual(p.evaluateAgentTrade(marginUSD: .nan).decision, .block)
        // Daily limit: what's left today is what counts.
        limit.record(usd: limit.dailyLimitUSD - 10)
        let daily = p.evaluateAgentTrade(marginUSD: 15)
        XCTAssertEqual(daily.decision, .block)
        XCTAssertTrue(daily.blocks.contains { $0.contains("daily limit") })
    }

    @MainActor func testAgentToolsParseChainsAndPrepareIsGuarded() async throws {
        XCTAssertEqual(WalletTools.place("bsc"), .chain(.bnb))
        XCTAssertEqual(WalletTools.place("hyperliquid"), .hyperliquid)
        XCTAssertNil(WalletTools.place("near"))
        XCTAssertNil(WalletTools.place("narnia"))
        let defs = try JSONSerialization.jsonObject(with: Data(WalletTools.definitionsJSON.utf8)) as? [[String: Any]]
        let names = defs?.compactMap { ($0["function"] as? [String: Any])?["name"] as? String }
        XCTAssertEqual(Set(names ?? []), WalletTools.names)
        let tools = WalletTools(service: WalletService(vault: KeyVault(store: MemoryStore())))
        let out = await tools.call("prepare_swap", argumentsJSON: #"{"from_symbol":"USDC","from_chain":"hyperliquid","to_symbol":"ETH","to_chain":"base","amount":5}"#)
        XCTAssertTrue(out.contains("can only receive"), out)
    }
}
