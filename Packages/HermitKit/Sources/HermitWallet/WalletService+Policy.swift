import Foundation

extension WalletService {
    /// The spending policy every money move runs first: the daily limit and the address book.
    public var policy: SpendPolicy { SpendPolicy(limit: spendLimit, book: addressBook) }

    /// The user's own address at a place (where swap output lands by default).
    public func ownAddress(_ place: Relay.Place, walletID: UUID?) -> String? {
        guard let w = walletID.flatMap({ id in wallets.first { $0.id == id } }) ?? selected else { return nil }
        switch place {
        case .chain(let c): let a = w.address(on: c); return a.isEmpty ? nil : a
        case .hyperliquid: return w.evmAddress
        }
    }

    static func short(_ a: String) -> String { a.count > 14 ? "\(a.prefix(6))…\(a.suffix(4))" : a }
}
