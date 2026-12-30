import SwiftUI
import StoreKit
import MillerSuite

/// The one screen that sells: the target packs, Miller Suite and Ultimate, on the shared showcase paywall
/// (what it shows is in SightQuickPaywallContent.swift). The packs are bought by `CreditStore`, the plans by the
/// shared package's `SuitePaywallModel`.
struct StoreView: View {
    /// What a tap on "Miller Suite" in Settings opens on.
    static let suitePlan = "com.blainemiller.SightQuick.suite.suite.yearly"

    var focus: String?

    @Environment(CreditStore.self) private var store
    @Environment(CreditLedger.self) private var ledger
    @Environment(Membership.self) private var membership

    var body: some View {
        StorePaywall(focus: focus, credits: store, membership: membership,
                     balance: membership.isMember ? nil : "\(ledger.balance) " + (ledger.balance == 1
                         ? String(localized: "credit remaining") : String(localized: "credits remaining")))
            // The paywall has its own close button.
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { PlansOffer.center.plansOpened() }
    }
}

private struct StorePaywall: View {
    let focus: String?
    let balance: String?
    let membership: Membership
    @State private var showcase: SightQuickShowcaseStore

    init(focus: String?, credits: CreditStore, membership: Membership, balance: String?) {
        self.focus = focus
        self.balance = balance
        self.membership = membership
        _showcase = State(initialValue: SightQuickShowcaseStore(credits: credits, membership: membership))
    }

    var body: some View {
        SuiteShowcaseView(store: showcase,
                          content: .sightquick(thanks: membership.isMember ? String(localized: "Your membership is active. Thank you.") : nil,
                                               balance: balance),
                          style: .sightquick, focus: focus)
    }
}

/// SightQuick's purchases as the showcase needs them.
@MainActor
@Observable
final class SightQuickShowcaseStore: SuiteShowcaseStore {
    private let credits: CreditStore
    private let membership: Membership
    private let model: SuitePaywallModel
    private let plans: SuiteModelShowcaseStore

    init(credits: CreditStore, membership: Membership) {
        self.credits = credits
        self.membership = membership
        let model = SuitePaywallModel(bundleID: Membership.bundleID, family: .utility)
        model.onPurchased = { await membership.refresh() }
        self.model = model
        plans = SuiteModelShowcaseStore(model: model) { id, _ in
            Membership.isOwned(id, isMember: membership.isMember, isLifetime: membership.isLifetime)
        }
    }

    var offers: [SuiteShowcaseOffer] { packs + plans.offers }

    /// The credit packs. A member generates targets without credits, so has them already.
    private var packs: [SuiteShowcaseOffer] {
        func offer(_ id: String, _ count: Int, _ price: String, _ amount: Decimal) -> SuiteShowcaseOffer {
            let name = switch count {
            case 1: String(localized: "1 target")
            case 5: String(localized: "5 targets")
            default: String(localized: "20 targets")
            }
            return SuiteShowcaseOffer(id: id, name: name, displayPrice: price, price: amount, term: .once, owned: membership.isMember)
        }
        if !credits.available.isEmpty {
            return credits.available.map { offer($0.id, credits.credits(for: $0), $0.displayPrice, $0.price) }
        }
        #if DEBUG
        // Screenshots and UI tests never ask the App Store for the packs.
        if LaunchConfig.isDemo || LaunchConfig.isUITest {
            return [(1, "$1.99", Decimal(199) / 100), (5, "$8.99", Decimal(899) / 100), (20, "$29.99", Decimal(2999) / 100)]
                .map { offer("com.blainemiller.SightQuick.credits\($0.0)", $0.0, $0.1, $0.2) }
        }
        #endif
        return []
    }

    var busy: Bool { credits.purchasingID != nil || model.busy }
    var message: String? { credits.lastError ?? plans.message }

    func load() async {
        await credits.load()
        guard membership.sellsPlans else { return }
        await membership.refresh()
        await plans.load()
    }

    func buy(_ id: String) async -> SuiteShowcaseOutcome {
        guard CreditStore.creditAmounts[id] != nil else { return await plans.buy(id) }
        if let product = credits.available.first(where: { $0.id == id }) { return await credits.purchase(product) }
        #if DEBUG
        if LaunchConfig.isUITest, let count = CreditStore.creditAmounts[id] {
            credits.purchaseStub(credits: count)
            return .bought
        }
        #endif
        return .failed
    }

    func restore() async {
        guard membership.sellsPlans else { return }
        await plans.restore()
    }
}
