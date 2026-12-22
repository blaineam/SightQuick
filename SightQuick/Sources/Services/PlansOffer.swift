import SwiftUI

/// Shows the credit packs on their own, rarely, to someone who is using their free target and has bought nothing. The rule is the one
/// the owner's other apps use (SuiteOffer.swift, a copy). There is only one free target, so it asks for less use than elsewhere: three
/// solved adjustments on two different days. Three offers in all, weeks apart, a quiet week around a review request, and only on Home
/// with no credits left, never during a scan or on a result.
@MainActor
enum PlansOffer {
    static let rules = SuiteOfferRules(daysOfUse: 2, wins: 3, repeats: [.init(days: 30, wins: 1), .init(days: 90, wins: 1)])

    /// Set once by the root view, which owns both.
    static var ledger: CreditLedger?
    static var router: Router?

    static let center = makeCenter()

    private static func makeCenter() -> SuiteOfferCenter {
        let center = SuiteOfferCenter(
            policy: SuiteOfferPolicy(appID: "com.blainemiller.SightQuick", rules: rules),
            productIDs: Array(CreditStore.creditAmounts.keys),
            isBusy: { (ledger?.canGenerate ?? true) || router?.path.isEmpty != true },
            ownership: {
                guard let ledger else { return .unknown }
                return await .check(alreadyPaid: ledger.hasBought)
            })
        center.isEnabled = !LaunchConfig.isDemo && !LaunchConfig.isUITest
        return center
    }
}

/// On the root view: Home with nothing open is the calm moment.
struct PlansOfferHost: ViewModifier {
    @Environment(Router.self) private var router
    @Environment(CreditLedger.self) private var ledger
    @Environment(CreditStore.self) private var store

    func body(content: Content) -> some View {
        content
            .onAppear { PlansOffer.ledger = ledger; PlansOffer.router = router }
            .onChange(of: router.path.isEmpty) { _, home in
                if home { PlansOffer.center.calmMoment() } else { PlansOffer.center.startedSomething() }
            }
            .suiteOffer(PlansOffer.center) {
                NavigationStack {
                    StoreView().toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button(role: .close) { PlansOffer.center.isPresented = false } }
                    }
                }
                .environment(ledger).environment(store)
            }
    }
}
