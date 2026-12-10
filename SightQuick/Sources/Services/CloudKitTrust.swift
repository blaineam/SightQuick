import Foundation
import CloudKit
import UIKit
import Network
import Observation
import SightKit

/// A queued claim awaiting online verification (store-and-forward).
struct PendingClaim: Codable, Identifiable, Sendable, Equatable {
    var id: String { serial }
    let serial: String
    let vendorID: String?
    let queuedAt: Date
}

/// The server-side verdict source. Production uses CloudKit (``CloudKitTrust``
/// itself); unit tests inject a fake so the store-and-forward logic runs
/// without a network or an iCloud account.
@MainActor
protocol ClaimVerifier: AnyObject {
    func verifyAndClaim(serial: String, vendorID: String?) async -> CloudKitTrust.Verdict
    func recordAbuse(serial: String, vendorID: String?, reason: String) async
}

/// Always-on online trust layer over the CloudKit **public** database:
/// remote-void checks, first-claim-wins duplicate detection, and abuse logging.
///
/// Required (not user-toggleable), but offline-first: a scan at a dead-zone range
/// is allowed immediately and **queued**; when the device next gets online the
/// queue is reconciled, and any target that turns out voided/duplicate triggers a
/// retroactive forgery + lockout. The only deployment gate is `containerEnabled`
/// (the iCloud container entitlement) — without it `CKContainer` would crash, so
/// the layer stays dormant and scans simply remain single-use-per-device.
@MainActor
@Observable
final class CloudKitTrust {
    enum Verdict { case ok, voided, duplicate, unknown }

    /// Flip to `true` once the iCloud/CloudKit container entitlement is added.
    static let containerEnabled = true

    @ObservationIgnored private lazy var container = CKContainer(identifier: "iCloud.com.blainemiller.SightQuick")
    // A STABLE per-device id kept in the Keychain. `identifierForVendor` resets on
    // reinstall, which made a device's own prior claim look like a different
    // device → false "duplicate" → wrongful lockout. Keychain survives reinstall.
    @ObservationIgnored private static let deviceID: String = {
        if let id = Keychain.string("sq.deviceID"), !id.isEmpty { return id }
        let id = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        Keychain.setString(id, "sq.deviceID")
        return id
    }()
    @ObservationIgnored private let monitor = NWPathMonitor()
    private let outboxKey = "sq.vendor.outbox"
    @ObservationIgnored private let defaults: UserDefaults
    /// Injected verdict source; nil = CloudKit (production).
    @ObservationIgnored private let verifier: (any ClaimVerifier)?

    /// Pending claims still awaiting online verification.
    private(set) var pending: [PendingClaim]
    /// A user-facing warning produced by reconciliation (shown next foreground).
    var pendingWarning: String?
    /// Applies the lockout for a retroactively-detected forgery. Wired by the app.
    @ObservationIgnored var onRetroactiveForgery: ((ForgeryReason) -> Void)?

    /// CloudKit is deployed (entitlement present). When false the whole layer is
    /// a graceful no-op and the offline single-use-per-device guarantee stands.
    var available: Bool { Self.containerEnabled }

    init(defaults: UserDefaults = .standard, verifier: (any ClaimVerifier)? = nil, startMonitor: Bool = true) {
        self.defaults = defaults
        self.verifier = verifier
        if let data = defaults.data(forKey: outboxKey),
           let decoded = try? JSONDecoder().decode([PendingClaim].self, from: data) {
            pending = decoded
        } else {
            pending = []
        }
        if startMonitor { startMonitoring() }
    }

    // MARK: - Online verification

    func verifyAndClaim(serial: String, vendorID: String?) async -> Verdict {
        guard available else { return .unknown }
        if let verifier { return await verifier.verifyAndClaim(serial: serial, vendorID: vendorID) }
        let db = container.publicCloudDatabase
        do {
            // "Not found" is the only error that means "no such record". Any other
            // failure (network, throttling, auth) is inconclusive: treating it as
            // "absent" would skip a real void/claim and, worse, let the save below
            // hit serverRecordChanged for this device's OWN earlier claim and
            // report a false duplicate (→ wrongful lockout).
            if let void = try await Self.fetch(db, Self.voidName(serial)), Self.isGenuine(void, type: Self.voidType) {
                return .voided
            }
            let claimID = CKRecord.ID(recordName: Self.claimName(serial))
            if let existing = try await Self.fetch(db, claimID.recordName) {
                // A record under this name but another type is a stranger's plant
                // (the public DB lets any iCloud user create some types): it is not
                // a claim, so it neither blocks nor counts as another device's.
                if Self.isGenuine(existing, type: Self.claimType) {
                    return (existing["deviceID"] as? String) == Self.deviceID ? .ok : .duplicate
                }
                return .unknown
            }
            let record = CKRecord(recordType: Self.claimType, recordID: claimID)
            record["deviceID"] = Self.deviceID as CKRecordValue
            if let vendorID { record["vendorID"] = vendorID as CKRecordValue }
            do {
                _ = try await db.save(record)
                return .ok
            } catch let error as CKError where error.code == .serverRecordChanged {
                // Lost a race. If the winner is THIS device (e.g. reconcile and an
                // activation claiming the same serial concurrently), it's ours.
                guard let winner = error.serverRecord, Self.isGenuine(winner, type: Self.claimType) else { return .unknown }
                return (winner["deviceID"] as? String) == Self.deviceID ? .ok : .duplicate
            }
        } catch {
            return .unknown
        }
    }

    // Public-database schema (see SECURITY-AUDIT.md for the dashboard roles).
    static let claimType = "Claim"
    static let voidType = "Void"
    static let abuseType = "Abuse"
    static func claimName(_ serial: String) -> String { "claim_\(serial)" }
    static func voidName(_ serial: String) -> String { "void_\(serial)" }

    /// A record is only trusted for a verdict when it has the record type that
    /// verdict belongs to. Records are fetched by NAME, and the name space is shared
    /// by every record type, so a stranger allowed to create *any* type could
    /// otherwise plant `void_<serial>` (lock a victim out) or `claim_<serial>`.
    static func isGenuine(_ record: CKRecord, type: String) -> Bool {
        record.recordType == type
    }

    /// Fetches a record by name; nil only when CloudKit says it doesn't exist.
    private static func fetch(_ db: CKDatabase, _ name: String) async throws -> CKRecord? {
        do {
            return try await db.record(for: CKRecord.ID(recordName: name))
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    func recordAbuse(serial: String, vendorID: String?, reason: String) async {
        guard available, let vendorID else { return }
        if let verifier { return await verifier.recordAbuse(serial: serial, vendorID: vendorID, reason: reason) }
        let record = CKRecord(recordType: Self.abuseType)
        record["serial"] = serial as CKRecordValue
        record["vendorID"] = vendorID as CKRecordValue
        record["reason"] = reason as CKRecordValue
        record["deviceID"] = Self.deviceID as CKRecordValue
        _ = try? await container.publicCloudDatabase.save(record)
    }

    // MARK: - Store-and-forward

    /// Queues a serial activated while offline, for later verification.
    func enqueue(serial: String, vendorID: String?) {
        guard available, !pending.contains(where: { $0.serial == serial }) else { return }
        pending.append(PendingClaim(serial: serial, vendorID: vendorID, queuedAt: Date()))
        persist()
    }

    /// Verifies all queued claims. Confirmed ones are dropped; voided/duplicate
    /// ones trigger a retroactive forgery; still-offline ones stay queued.
    func reconcile() async {
        guard available, !pending.isEmpty else { return }
        var remaining: [PendingClaim] = []
        for item in pending {
            switch await verifyAndClaim(serial: item.serial, vendorID: item.vendorID) {
            case .ok:
                break // confirmed → drop
            case .voided:
                pendingWarning = ForgeryReason.voided.message
                onRetroactiveForgery?(.voided)
                await recordAbuse(serial: item.serial, vendorID: item.vendorID, reason: ForgeryReason.voided.rawValue)
            case .duplicate:
                // Duplicate detection is inherently fragile (device-id changes,
                // races, re-activations), so a retroactive duplicate WARNS but
                // never locks the device. Only a deliberate remote void, or a
                // bad-signature counterfeit at scan time, applies a lockout.
                pendingWarning = ForgeryReason.duplicate.message
            case .unknown:
                remaining.append(item) // still offline → retry later
            }
        }
        pending = remaining
        persist()
    }

    /// Drops all queued claims (e.g. one-time cleanup of stale demo/test serials).
    func clearPending() {
        pending = []
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(pending) {
            defaults.set(data, forKey: outboxKey)
        }
    }

    private func startMonitoring() {
        guard available else { return }
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in await self?.reconcile() }
        }
        monitor.start(queue: DispatchQueue(label: "com.blainemiller.SightQuick.netmonitor"))
    }
}
