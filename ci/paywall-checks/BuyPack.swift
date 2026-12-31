import StoreKit
import StoreKitTest
import XCTest
@testable import SightQuick

/// Capture-only: the released app's own store buys the 5-credit pack, inside the app's process. A UI test runner's
/// StoreKit session does not reach the app, so the purchase cannot be made from there.
@MainActor
final class BuyPack: XCTestCase {
    func testBuy() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Products", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.disableDialogs = true
        session.resetToDefaultState()
        session.clearTransactions()
        let ledger = CreditLedger()
        let before = ledger.balance
        let store = CreditStore(ledger: ledger)
        try await Task.sleep(for: .seconds(1))
        _ = try await session.buyProduct(identifier: "com.blainemiller.SightQuick.credits5")
        for _ in 0..<600 where ledger.balance != before + 5 { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(ledger.balance, before + 5)
        withExtendedLifetime(store) {}
    }
}
