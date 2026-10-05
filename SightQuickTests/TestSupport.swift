import Foundation
import Testing
@testable import SightQuick

/// Every app-level suite that touches the Keychain, UserDefaults, or shared
/// files nests under this one serialized suite: `Keychain.service` is a single
/// global, so two tests must never swap namespaces concurrently.
@Suite("SightQuick app", .serialized)
struct AppTests {}

/// Points the Keychain at a fresh, throwaway namespace for one test and gives
/// it an isolated UserDefaults suite. Tear down wipes both and restores the
/// production namespace, so the simulator's real ledger/profiles are never
/// read or clobbered.
final class Sandbox {
    let defaults: UserDefaults
    private let suiteName: String
    private let previousService: String
    let dir: URL

    init() {
        previousService = Keychain.service
        Keychain.service = "com.blainemiller.SightQuick.tests.\(UUID().uuidString)"
        suiteName = "SightQuickTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SightQuickTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    deinit {
        Keychain.deleteAll()
        Keychain.service = previousService
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: dir)
    }
}

/// A scriptable stand-in for the CloudKit verdict source.
@MainActor
final class FakeVerifier: ClaimVerifier {
    var verdicts: [String: CloudKitTrust.Verdict] = [:]
    var defaultVerdict: CloudKitTrust.Verdict = .ok
    private(set) var verifyCalls: [String] = []
    private(set) var abuse: [(serial: String, vendorID: String?, reason: String)] = []

    func verifyAndClaim(serial: String, vendorID: String?) async -> CloudKitTrust.Verdict {
        verifyCalls.append(serial)
        return verdicts[serial] ?? defaultVerdict
    }

    func recordAbuse(serial: String, vendorID: String?, reason: String) async {
        abuse.append((serial, vendorID, reason))
    }
}

/// A Bundle anchor for the test bundle's resources.
final class TestBundle {
    static var bundle: Bundle { Bundle(for: TestBundle.self) }
}
