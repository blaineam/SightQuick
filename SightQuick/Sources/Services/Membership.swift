import Foundation
import Observation
import StoreKit
import MillerSuite

/// Miller Suite / Ultimate membership. SightQuick charges for one thing, print
/// credits, so a member generates targets without spending any. The credits
/// already bought are never touched and are there again if a membership ends.
///
/// Sold here (StoreView): Suite and Ultimate, monthly and yearly, and Ultimate
/// Lifetime. Honoured here: those, and the same bought in another of the apps.
@MainActor
@Observable
final class Membership {
    nonisolated static let bundleID = "com.blainemiller.SightQuick"
    /// `<team>.com.blainemiller.suite`: the keychain group every app of the Suite shares.
    nonisolated static let keychainGroup = "8ZVSPZYSVF.com.blainemiller.suite"
    nonisolated static let keychainService = "com.blainemiller.suite.entitlement"
    nonisolated static let cloudContainer = "iCloud.com.blainemiller.suite"
    /// The five plans this app sells.
    static var productIDs: [String] { StoreKitSuiteSource.productIDs(bundleID: bundleID, family: .utility) }

    /// What is being honoured right now.
    struct Grant: Equatable {
        var isMember = false
        var isLifetime = false
    }

    /// Where the answer comes from.
    enum Mode {
        /// The App Store, plus what the other apps share (keychain, CloudKit).
        case full
        /// The App Store only: UI tests against a StoreKit test session, which
        /// must not read or write the shared keychain or CloudKit.
        case storeKitOnly
        /// Nothing is sold or owned (unit-test host, screenshots, UI tests).
        case off
        #if DEBUG
        /// A UI-test member.
        case member
        #endif
    }

    private(set) var grant = Grant()
    /// The App Store lists at least one of the plans.
    private(set) var hasProducts = false

    var isMember: Bool { grant.isMember }
    var isLifetime: Bool { grant.isLifetime }
    /// Whether this run asks the App Store for the plans at all.
    var sellsPlans: Bool { mode == .full || mode == .storeKitOnly }
    /// The entry points show only when there is something to buy or to see.
    var isOffered: Bool { hasProducts || isMember }

    @ObservationIgnored private let mode: Mode
    @ObservationIgnored private lazy var access: SuiteAccess? = mode == .full ? Self.makeAccess() : nil

    init(mode: Mode) {
        self.mode = mode
        #if DEBUG
        if mode == .member { grant = Grant(isMember: true) }
        #endif
    }

    /// Call at launch.
    func start() async {
        await refresh()
        await loadProducts()
    }

    func loadProducts() async {
        guard mode == .full || mode == .storeKitOnly else { return }
        hasProducts = !((try? await Product.products(for: Self.productIDs)) ?? []).isEmpty
    }

    func refresh() async {
        guard mode == .full || mode == .storeKitOnly else { return }
        // StoreKit's own record of this app is enough, so a buyer never depends on the shared copy.
        var own: Set<String> = []
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.revocationDate == nil { own.insert(tx.productID) }
        }
        var sharedCovers = false
        var sharedLifetime = false
        if let access {
            let best = await access.refresh() // also passes this app's purchase on to the others
            sharedCovers = await access.covers(bundleID: Self.bundleID)
            sharedLifetime = sharedCovers && best?.isLifetime == true
        }
        grant = Self.grant(ownProductIDs: own, sharedCovers: sharedCovers, sharedLifetime: sharedLifetime)
    }

    /// The gate, kept pure so it is testable: a Suite or Ultimate product of
    /// this app, or a verified shared entitlement that covers it.
    nonisolated static func grant(ownProductIDs: Set<String>, sharedCovers: Bool, sharedLifetime: Bool) -> Grant {
        let own = ownProductIDs.compactMap(SuiteProductID.parse)
            .filter { $0.belongs(to: bundleID) && $0.tier.covers(.utility) }
        return Grant(isMember: sharedCovers || !own.isEmpty,
                     isLifetime: (sharedCovers && sharedLifetime) || own.contains(where: \.isLifetime))
    }

    /// Nobody is sold what they have. A subscriber is only offered the one-time Lifetime, so nobody is charged twice
    /// for the same months; a Lifetime owner has nothing left to buy.
    nonisolated static func isOwned(_ productID: String, isMember: Bool, isLifetime: Bool) -> Bool {
        isLifetime || (isMember && SuiteProductID.parse(productID)?.isLifetime != true)
    }

    /// The private list of apps the Suite covers, bundled with the app.
    nonisolated static func catalog(bundle: Bundle = .main) -> SuiteCatalog? {
        bundle.url(forResource: "miller-suite-registry", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? SuiteCatalog(registryJSON: $0) }
    }

    private static func makeAccess() -> SuiteAccess? {
        guard let catalog = catalog(),
              let root = Bundle.main.url(forResource: "AppleRootCA-G3", withExtension: "cer")
                .flatMap({ try? Data(contentsOf: $0) }) else { return nil }
        // TestFlight and App Review buy in Apple's sandbox; an App Store install still takes real purchases only.
        let verifier = SuiteVerifier.forThisBuild(trust: AppleChainTrust(rootCertificateDER: root),
                                                  allowedBundleIDs: catalog.sellingBundleIDs)
        var stores: [any SuiteEntitlementStore] = [
            KeychainEntitlementStore(accessGroup: keychainGroup, service: keychainService),
        ]
        // Never create a CKContainer on the simulator: it traps without the entitlement.
        #if !targetEnvironment(simulator)
        stores.append(CloudKitEntitlementStore(containerID: cloudContainer))
        #endif
        return SuiteAccess(verifier: verifier, stores: stores,
                           own: StoreKitSuiteSource(bundleID: bundleID), catalog: catalog)
    }
}
