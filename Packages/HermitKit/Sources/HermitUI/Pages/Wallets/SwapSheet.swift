import SwiftUI
import HermitCore
import HermitWallet

/// Swap or bridge any token Hermit holds on its chains (EVM, Solana) to another, Hyperliquid included. Quotes come from
/// Relay, with every step checked against what was asked before anything is signed.
///
/// `preview` is "Try a quote": quotes only, no funds needed, nothing can be signed.
struct SwapSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.askApproval) private var ask
    let vm: WalletsViewModel
    let preview: Bool
    let origin: ActionOrigin
    @State private var walletID: String
    @State private var fromChain: Chain
    @State private var to: Relay.Place
    @State private var fromSym: String
    @State private var toSym: String
    @State private var amount = ""
    @State private var relay: Relay.Quote?
    /// What the Relay quote on screen was asked for, and when, so Review can ask again with the same inputs.
    @State private var relayAsk: RelayAsk?
    @State private var relayError: String?
    @State private var quoting = false
    @State private var reviewing = false
    @State private var error: String?

    static let chains: [Chain] = Chain.mainnets.filter { Relay.Place.chain($0).relayID != nil }
    static let places: [Relay.Place] = chains.map { .chain($0) } + [.hyperliquid]

    init(vm: WalletsViewModel, fromID: String, bridge: Bool, token: String? = nil, chain: Chain? = nil, preview: Bool = false,
         intent: SwapIntent? = nil) {
        self.vm = vm
        self.preview = preview
        origin = intent?.origin ?? .user
        _walletID = State(initialValue: vm.wallet(fromID)?.id ?? vm.firstWalletID ?? "")
        // Opened plainly (Swap or Bridge button): start from the biggest balance the wallet can actually swap, not an
        // empty USDC on Base.
        let wid = vm.wallet(fromID)?.id ?? vm.firstWalletID ?? ""
        let biggest = (intent == nil && token == nil && chain == nil && !preview)
            ? vm.holdings(wallet: wid, chain: nil)
                .filter { h in !h.chain.isTestnet && h.amount > 0 && Self.chains.contains(h.chain)
                    && (h.symbol == h.chain.nativeSymbol || h.chain.token(h.symbol) != nil) }
                .max { ($0.usd, $0.amount) < ($1.usd, $1.amount) }
            : nil
        let from = intent?.from ?? chain.flatMap { Self.chains.contains($0) ? $0 : nil } ?? biggest?.chain ?? .base
        let fromSymbol = intent?.fromSymbol ?? token ?? biggest?.symbol ?? "USDC"
        let toChain: Chain = bridge ? (from == .arbitrum ? .base : .arbitrum) : from
        _fromChain = State(initialValue: from)
        _to = State(initialValue: intent?.to ?? (preview ? .chain(.solana) : .chain(toChain)))
        _fromSym = State(initialValue: fromSymbol)
        let plainTo: String = bridge
            ? (fromSymbol != from.nativeSymbol && toChain.token(fromSymbol) != nil ? fromSymbol : toChain.nativeSymbol)
            : (fromSymbol == from.nativeSymbol ? "USDC" : from.nativeSymbol)
        _toSym = State(initialValue: intent?.toSymbol ?? (preview ? "SOL" : plainTo))
        _amount = State(initialValue: intent?.amount ?? (preview ? "10" : ""))
    }

    // MARK: Derived

    private var wallet: WalletAccount? { vm.wallet(walletID) }
    private func fromSymbols(_ c: Chain) -> [String] { [c.nativeSymbol] + c.tokens.map(\.symbol) }
    private var toChain: Chain? { if case .chain(let c) = to { return c }; return nil }
    private var toSymbols: [String] { toChain.map(fromSymbols) ?? ["USDC"] }
    private func token(_ s: String, _ c: Chain) -> Token? { s == c.nativeSymbol ? nil : c.token(s) }
    private var held: Holding? { vm.holding(fromSym, wallet: walletID, chain: fromChain) }
    private var value: Double { AmountText.value(amount) ?? 0 }
    private var bridging: Bool { toChain != fromChain }
    private var overBalance: Bool { !preview && value > (held?.amount ?? 0) }
    private var quoteKey: String { "\(walletID)|\(fromChain.id)|\(fromSym)|\(to.name)|\(toSym)|\(amount)" }

    struct RelayAsk {
        let from: Chain, fromToken: Token?, to: Relay.Place, toToken: Token?, amount: UInt128, user: String, recipient: String
        let at: Date
    }

    private var outText: String { relay.map { SwapFmt.amount($0.amountOut) } ?? "0" }

    // MARK: Body

    var body: some View {
        SheetChrome(title: preview ? "Try a quote" : bridging ? "Bridge" : "Swap",
                    subtitle: preview ? "Live Relay prices, no funds needed" : bridging ? "\(fromChain.name) to \(to.name)" : "On \(fromChain.name)") {
            box("From", trailing: preview ? "Preview" : "\(held.map { MoneyFmt.amount($0.amount) } ?? "0") available") {
                HStack(spacing: 8) {
                    AmountTextField(text: $amount)
                    MenuField(selection: $fromSym, options: fromSymbols(fromChain), title: { $0 }, logo: { $0 }).frame(maxWidth: 120)
                }
                MenuField(selection: $fromChain, options: Self.chains, title: { $0.name }, logo: { $0.logo })
            }
            if !preview {
                WrapRow {
                    ForEach([("25%", 0.25), ("50%", 0.5)], id: \.0) { q in
                        SelectChip(title: q.0, on: amount == fractionText(held, q.1) && (held?.amount ?? 0) > 0) { amount = fractionText(held, q.1) }
                    }
                    SelectChip(title: "Max", on: amount == (held?.exact ?? "") && (held?.amount ?? 0) > 0) { amount = held?.exact ?? "0" }
                    Spacer(minLength: 0)
                    flipButton
                }
            }
            box("To") {
                HStack(spacing: 8) {
                    Group {
                        if quoting { ProgressView().controlSize(.small) } else { Text(outText) }
                    }
                    .font(.system(size: 14)).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading).modifier(FieldBox())
                    MenuField(selection: $toSym, options: toSymbols, title: { $0 }, logo: { $0 }).frame(maxWidth: 120)
                }
                MenuField(selection: $to, options: Self.places, title: { $0.name }, logo: { $0.logo })
            }
            if case .hyperliquid = to {
                NoteBox(symbol: "info.circle", text: "Lands as USDC in your Hyperliquid perps balance (your wallet's EVM address).")
            }
            routeDetails
            if overBalance && value > 0 {
                Text("Only \(held?.exact ?? "0") \(fromSym) on \(fromChain.name).").font(.system(size: 12.5)).foregroundStyle(Theme.red)
            }
            if let error { Text(error).font(.system(size: 12.5)).foregroundStyle(Theme.red).fixedSize(horizontal: false, vertical: true) }
        } foot: { foot }
        .onChange(of: fromChain) { _, c in if !fromSymbols(c).contains(fromSym) { fromSym = c.nativeSymbol } }
        .onChange(of: to) { _, _ in if !toSymbols.contains(toSym) { toSym = toSymbols.first ?? "USDC" } }
        .task(id: quoteKey) { await requote() }
        .sensoryFeedback(.error, trigger: error) { _, new in new != nil }
    }

    @ViewBuilder private var foot: some View {
        if preview {
            if vm.hasFunds {
                // Money is already here: go from the preview to the real swap.
                Button("Swap from your wallet") { model.open(.wallets, tab: "swap") }.buttonStyle(WideButton())
            } else {
                Button("Add funds to swap") { model.fundGoal = .wallet }.buttonStyle(WideButton())
            }
        } else {
            Button { review() } label: {
                HStack(spacing: 6) {
                    if reviewing { ProgressView().controlSize(.small).tint(.white) }
                    Text(reviewing ? "Getting a live quote" : "Review")
                }
            }
            .buttonStyle(WideButton())
            .disabled(relay == nil || quoting || reviewing || value <= 0 || overBalance)
        }
    }

    private var flipButton: some View {
        Button { flip() } label: { Image(systemName: "arrow.up.arrow.down").font(.system(size: 12, weight: .semibold)) }
            .buttonStyle(PressStyle()).frame(width: 30, height: 30).background(Theme.hover, in: Circle()).accessibilityLabel("Swap direction")
            .disabled(toChain == nil)
    }

    private var routeLines: [(String, String)] {
        guard let r = relay else { return [] }
        var lines: [(String, String)] = [("Route", "via Relay")]
        if let m = r.minAmountOut { lines.append(("You get at least", "\(SwapFmt.amount(m)) \(toSym)")) }
        lines += [("Fees", MoneyFmt.usd(r.feeUSD, digits: 2) + " incl. network"), ("Time", SwapFmt.seconds(r.seconds))]
        return lines
    }

    @ViewBuilder private var routeDetails: some View {
        if relay != nil {
            DetailLines(lines: routeLines)
        } else if !quoting, value > 0, let e = relayError {
            Text(e).font(.system(size: 12.5)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func box<C: View>(_ label: String, trailing: String? = nil, @ViewBuilder _ c: @escaping () -> C) -> some View {
        FormField(label: label, trailing: trailing) { VStack(spacing: 8) { c() } }
    }

    private func flip() {
        guard let c = toChain else { return }
        let s = fromSym
        fromSym = toSymbols.contains(toSym) && fromSymbols(c).contains(toSym) ? toSym : c.nativeSymbol
        toSym = s; amount = ""
        let f = fromChain; fromChain = c; to = .chain(f)
    }

    // MARK: Quotes

    private func requote() async {
        relay = nil; relayAsk = nil; relayError = nil; error = nil
        let tok = token(fromSym, fromChain)
        guard value > 0, !(toChain == fromChain && fromSym == toSym), let w = wallet,
              let amt = try? Units.parse(AmountText.clean(amount), decimals: tok?.decimals ?? fromChain.nativeDecimals), amt > 0 else { return }
        try? await Task.sleep(for: .milliseconds(450))   // let typing settle
        guard !Task.isCancelled else { return }
        quoting = true; defer { quoting = false }
        let (fc, tp, ts) = (fromChain, to, toSym)
        let user = w.record.address(on: fc)
        let recipient: String
        switch tp { case .chain(let c): recipient = w.record.address(on: c); case .hyperliquid: recipient = w.record.evmAddress }
        let tt: Token? = { if case .chain(let c) = tp { return ts == c.nativeSymbol ? nil : c.token(ts) }; return nil }()
        // Plain values into the task. (`async let x = { … }()` here once freed the captured strings before Relay's
        // request was encoded: a crash in the JSON writer.)
        let task = Task { () -> Result<Relay.Quote, Error> in
            do { return .success(try await Relay.quote(from: .chain(fc), fromToken: tok, to: tp, toToken: tt, amount: amt, user: user, recipient: recipient)) }
            catch { return .failure(error) }
        }
        let r = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        guard !Task.isCancelled else { return }
        withAnimation(.smooth(duration: 0.2)) {
            switch r {
            case .success(let q):
                relay = q
                relayAsk = RelayAsk(from: fc, fromToken: tok, to: tp, toToken: tt, amount: amt, user: user, recipient: recipient, at: Date())
            case .failure(let e): relayError = (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
            }
        }
    }

    // MARK: Review

    private func review() {
        guard let q = relay, let w = wallet else { return }
        reviewRelayFresh(q, w)
    }

    /// Relay quotes go stale fast. One older than 20 seconds is asked for again with the same inputs before the approval
    /// sheet opens, and blocked when it now gives more than 1% less than the screen showed .
    private func reviewRelayFresh(_ shown: Relay.Quote, _ w: WalletAccount) {
        guard let a = relayAsk, Date().timeIntervalSince(a.at) > 20 else { reviewRelay(shown, w); return }
        reviewing = true; error = nil
        Task {
            defer { reviewing = false }
            do {
                let fresh = try await Relay.quote(from: .chain(a.from), fromToken: a.fromToken, to: a.to, toToken: a.toToken, amount: a.amount,
                                                  user: a.user, recipient: a.recipient)
                guard let now = Decimal(string: fresh.amountOut), let was = Decimal(string: shown.amountOut) else {
                    throw WalletError.blocked("Relay didn't say how much you'd get. Try again.")
                }
                // The screen shows the new quote either way, so "check the new amount" points at a real number.
                withAnimation(.smooth(duration: 0.2)) {
                    relay = fresh
                    relayAsk = RelayAsk(from: a.from, fromToken: a.fromToken, to: a.to, toToken: a.toToken, amount: a.amount,
                                        user: a.user, recipient: a.recipient, at: Date())
                }
                guard now >= was - was / 100 else { throw WalletError.blocked("The price moved since the preview. Check the new amount and try again.") }
                reviewRelay(fresh, w)
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func reviewRelay(_ q: Relay.Quote, _ w: WalletAccount) {
        let svc = vm.service, wid = w.record.id
        let txs = q.steps.reduce(0) { n, s in if case .evm(_, let c) = s { return n + c.count }; return n + 1 }
        let verdict = svc.policy.evaluate(usd: q.amountOutUSD.map { $0 + q.feeUSD }, payee: nil, origin: origin)
        if verdict.decision == .block { error = verdict.blocks.joined(separator: " "); return }
        var lines: [[String]] = [["You pay", "\(amount) \(fromSym) on \(fromChain.name)"], ["You get", "about \(SwapFmt.amount(q.amountOut)) \(toSym) on \(to.name)"],
                                 ["Fee", MoneyFmt.usd(q.feeUSD, digits: 2)], ["Time", SwapFmt.seconds(q.seconds)],
                                 ["Steps", txs > 1 ? "\(txs) transactions, one \(Device.bio) each" : "One transaction"], ["Route", "Relay"]]
        if let m = q.minAmountOut { lines.insert(["You get at least", "\(SwapFmt.amount(m)) \(toSym)"], at: 2) }
        ask(Approval(kind: bridging ? "Bridge" : "Swap on \(fromChain.name)",
                     title: "\(amount) \(fromSym) to \(toSym)",
                     lines: lines,
                     checks: ["Every step is simulated before it's signed", "Signed on \(Device.here) with your wallet's key"] + verdict.passed,
                     success: bridging ? "On its way to \(to.name)" : "Swapped \(fromSym) to \(toSym)", warnings: verdict.warnings) {
            try await svc.execute(q, walletID: wid)
        }) {
            // The approval only says it's on its way; Relay's own status says when it arrived (or was refunded).
            let dest = to.name, requestID = q.requestID
            Task {
                try? await Task.sleep(for: .seconds(3)); await vm.refresh()
                guard let requestID else { return }
                switch await Relay.settle(requestID) ?? "" {
                case "success": model.toast("Arrived on \(dest)", kind: .success)
                case "refund", "refunded": model.toast("Relay refunded it to your wallet", kind: .info)
                case "failure": model.toast("Relay couldn't fill it. Check Activity.", kind: .error)
                default: return
                }
                await vm.refresh()
            }
        }
    }
}

enum SwapFmt {
    /// "2.704574174131954765039327" -> "2.7046"; keeps small amounts readable without cutting them off.
    static func amount(_ s: String) -> String { Double(s).map(MoneyFmt.amount) ?? s }
    static func seconds(_ s: Int) -> String { s < 60 ? "Under a minute" : s < 3600 ? "About \(Int((Double(s) / 60).rounded(.up))) min" : "About \(s / 3600) h" }
}
