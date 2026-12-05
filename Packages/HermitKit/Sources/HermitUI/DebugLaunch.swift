import SwiftUI
import HermitCore
import HermitWallet

#if DEBUG

/// Debug builds only: launch arguments that open a sheet or scroll a page, for the simulator screenshots
/// (scripts/phone-shots.sh). Never compiled into Release.
///   -hermitSheet <name>   opens one sheet once (see `DebugLaunch.Sheet` for the names)
///   -hermitScroll bottom  scrolls the page to its end; a number scrolls to that y offset
@MainActor
enum DebugLaunch {
    private static var used: Set<String> = []
    static var sheet: String? { UserDefaults.standard.string(forKey: "hermitSheet") }
    static var scroll: String? { UserDefaults.standard.string(forKey: "hermitScroll") }

    /// True once, for the view that owns the sheet called `name`.
    static func take(_ name: String) -> Bool {
        guard sheet == name, !used.contains(name) else { return false }
        used.insert(name)
        return true
    }

    /// Sheets RootView owns: the approval sheet, Add funds, the live swap status.
    static func applyRoot(_ model: AppModel) {
        guard let s = sheet else { return }
        switch s {
        case "approval":
            guard take(s) else { return }
            model.approval = Approval(
                kind: "Send on Base", title: "Send 25 USDC",
                lines: [["From", "Test wallet"], ["To", shortAddr("0x8c3F2b9A41D0e7C5a96B1f2E4d3C0a9B8e7D6c51")], ["Amount", "25 USDC"],
                        ["Network fee", "$0.01"], ["Arrives", "Under a minute"]],
                checks: Approval.checks(["Recipient is not a known scam address"]), success: "Sent 25 USDC",
                warnings: ["First payment to \(shortAddr("0x8c3F2b9A41D0e7C5a96B1f2E4d3C0a9B8e7D6c51")). Check it character by character.",
                           "This send is $25 of your $100 daily limit for the assistant."])
        case "fund", "fund-wallet": if take(s) { model.fundGoal = .wallet }
        case "fund-hyperliquid": if take(s) { model.fundGoal = .hyperliquid }
        default:
            // Batch sends and Aave reviews (Debug/DebugFixtures.swift).
            if ["batch-review", "batch-status", "batch-card", "aave-deposit", "aave-withdraw", "sites", "sites-empty"].contains(s), take(s) { _ = DebugFixtures.applyRoot(s, model: model) }
        }
    }
}

/// `-hermitScroll bottom` (or a y offset) on a page's scroll view.
struct DebugScroll: ViewModifier {
    @State private var position = ScrollPosition(idType: Int.self)
    func body(content: Content) -> some View {
        if let s = DebugLaunch.scroll {
            content.scrollPosition($position)
                .task {
                    try? await Task.sleep(for: .seconds(2.2))
                    if let y = Double(s) { position.scrollTo(y: y) } else { position.scrollTo(edge: .bottom) }
                }
        } else {
            content
        }
    }
}
#endif

extension View {
    /// Debug builds: honours `-hermitScroll`. Release: nothing.
    @ViewBuilder func debugScroll() -> some View {
        #if DEBUG
        modifier(DebugScroll())
        #else
        self
        #endif
    }
}
