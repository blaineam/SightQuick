import Foundation
import StoreKit
import Observation

/// StoreKit 2 wrapper for the consumable credit packs.
@MainActor
@Observable
final class CreditStore {
    /// Product identifier → number of credits granted.
    static let creditAmounts: [String: Int] = [
        "com.blainemiller.SightQuick.credits5": 5,
        "com.blainemiller.SightQuick.credits20": 20,
        "com.blainemiller.SightQuick.credits50": 50,
    ]

    var available: [Product] = []
    var purchasingID: String?
    var lastError: String?

    private let ledger: CreditLedger
    private var updatesTask: Task<Void, Never>?

    init(ledger: CreditLedger) {
        self.ledger = ledger
        updatesTask = listenForTransactions()
    }

    func load() async {
        do {
            let products = try await Product.products(for: Array(Self.creditAmounts.keys))
            available = products.sorted { $0.price < $1.price }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func credits(for product: Product) -> Int {
        Self.creditAmounts[product.id] ?? 0
    }

    func purchase(_ product: Product) async {
        purchasingID = product.id
        defer { purchasingID = nil }
        do {
            let result = try await product.purchase()
            if case .success(let verification) = result,
               case .verified(let transaction) = verification {
                grant(for: transaction.productID)
                await transaction.finish()
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func grant(for productID: String) {
        if let amount = Self.creditAmounts[productID] {
            ledger.grant(amount)
        }
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task { [weak self] in
            for await update in Transaction.updates {
                guard case .verified(let transaction) = update else { continue }
                self?.grant(for: transaction.productID)
                await transaction.finish()
            }
        }
    }
}
