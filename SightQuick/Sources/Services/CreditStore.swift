import Foundation
import StoreKit
import Observation
import MillerSuite

/// StoreKit 2 wrapper for the consumable credit packs.
@MainActor
@Observable
final class CreditStore {
    /// Product identifier → number of credits granted.
    static let creditAmounts: [String: Int] = [
        "com.blainemiller.SightQuick.credits1": 1,
        "com.blainemiller.SightQuick.credits5": 5,
        "com.blainemiller.SightQuick.credits20": 20,
    ]

    var available: [Product] = []
    var purchasingID: String?
    var lastError: String?

    /// Called for a verified transaction that isn't a credit pack (a Miller Suite plan).
    @ObservationIgnored var onOtherTransaction: (@MainActor () async -> Void)?

    private let ledger: CreditLedger
    private var updatesTask: Task<Void, Never>?

    /// `observesTransactions: false` skips the `Transaction.updates` listener
    /// (UI-test mode never talks to StoreKit).
    init(ledger: CreditLedger, observesTransactions: Bool = true) {
        self.ledger = ledger
        if observesTransactions { updatesTask = listenForTransactions() }
    }

    func load() async {
        #if DEBUG
        // UI tests: never reach StoreKit; the plans screen shows the static packs.
        if LaunchConfig.isUITest { return }
        #endif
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

    @discardableResult
    func purchase(_ product: Product) async -> SuiteShowcaseOutcome {
        purchasingID = product.id
        lastError = nil
        defer { purchasingID = nil }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else { return .failed }
                apply(transaction)
                await transaction.finish()
                return .bought
            case .pending: return .pending
            default: return .cancelled
            }
        } catch {
            lastError = error.localizedDescription
            return .failed
        }
    }

    #if DEBUG
    /// UI-test stand-in for a purchase: grants the pack's credits in memory.
    /// The real StoreKit path is covered by CreditStoreTests (StoreKitTest).
    func purchaseStub(credits: Int) {
        guard LaunchConfig.isUITest else { return }
        ledger.grant(credits)
    }
    #endif

    /// Grants (or, for a refunded/revoked transaction, claws back) a pack's
    /// credits. Transaction.updates also delivers refunds — which must never
    /// pay out again — and may re-deliver a transaction, so each id applies once.
    private func apply(_ transaction: Transaction) {
        guard let amount = Self.creditAmounts[transaction.productID] else {
            if let onOtherTransaction { Task { await onOtherTransaction() } }
            return
        }
        if transaction.revocationDate != nil {
            ledger.revokeOnce(amount, transactionID: transaction.id)
        } else {
            ledger.grantOnce(amount, transactionID: transaction.id)
        }
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task { [weak self] in
            // A purchase that finished while nothing was listening (an interrupted one, one approved on another device
            // before launch) is waiting in `unfinished`, not in `updates`: grant and finish it first. Each id applies once.
            for await update in Transaction.unfinished {
                guard case .verified(let transaction) = update else { continue }
                self?.apply(transaction)
                await transaction.finish()
            }
            for await update in Transaction.updates {
                guard case .verified(let transaction) = update else { continue }
                self?.apply(transaction)
                await transaction.finish()
            }
        }
    }
}
