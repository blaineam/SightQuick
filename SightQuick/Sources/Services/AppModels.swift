import Foundation
import SightKit

/// A persisted zeroing session: one physical target sheet, its sighting profile,
/// the shot groups fired against it, and the measurement system it was made in.
struct ZeroingSession: Identifiable, Codable, Hashable {
    var id: UUID
    var serial: String
    var paperSize: PaperSize
    var system: MeasurementSystem
    var gridSpacingInches: Double
    var gridLabel: String
    var createdAt: Date
    var profile: Profile
    var groups: [ShotGroup]
    var title: String
    /// Optional (nil for legacy data) — a vendor/range target the user activated
    /// rather than generated. Range targets can't be reprinted or shared.
    var origin: TargetOrigin?
    var vendorID: String?

    /// A range target activated from a vendor — the user must not reprint/share it.
    var isRangeTarget: Bool { origin == .vendor }

    init(
        id: UUID = UUID(),
        serial: String,
        paperSize: PaperSize,
        system: MeasurementSystem = .imperial,
        gridSpacingInches: Double? = nil,
        gridLabel: String? = nil,
        createdAt: Date = Date(),
        profile: Profile,
        groups: [ShotGroup] = [],
        title: String? = nil,
        origin: TargetOrigin? = nil,
        vendorID: String? = nil
    ) {
        self.id = id
        self.serial = serial
        self.paperSize = paperSize
        self.system = system
        // Printed targets are gridless by design — the grid is shown virtually at
        // scan time, perspective-corrected and sized to the shooter's profile.
        self.gridSpacingInches = gridSpacingInches ?? 0
        self.gridLabel = gridLabel ?? ""
        self.createdAt = createdAt
        self.profile = profile
        self.groups = groups
        self.title = title ?? "\(profile.name) · \(profile.distanceText)"
        self.origin = origin
        self.vendorID = vendorID
    }

    var shortSerial: String { String(serial.prefix(8)).uppercased() }

    /// The correction to make given the groups fired so far.
    var currentAdjustment: Adjustment? {
        guard let first = groups.first else { return nil }
        if groups.count >= 2 {
            return ScopeSolver.calibratedAdjustment(
                firstGroup: first, secondGroup: groups[1], profile: profile, system: system)
        }
        return ScopeSolver.adjustment(group: first, profile: profile, system: system)
    }

    /// Two-group calibration only applies to optic clicks (not archery).
    var isCalibrated: Bool { groups.count >= 2 && profile.discipline.usesClicks }
    var isZeroed: Bool { currentAdjustment?.isZeroed ?? false }

    /// Deterministically reconstructs the printable spec from stored fields.
    var targetSpec: TargetSpec {
        TargetSpec(serial: serial, paperSize: paperSize, system: system,
                   gridSpacingInches: gridSpacingInches, gridLabel: gridLabel, createdAt: createdAt)
    }
}

// MARK: - Demo data (screenshots / previews — deterministic, no PII)

enum DemoData {
    static func sessions() -> [ZeroingSession] {
        [
            ZeroingSession(
                serial: "DEMO-0001-AAAA",
                paperSize: .letter,
                createdAt: Date(timeIntervalSince1970: 1_717_000_000),
                profile: Profile(name: "Tikka T3x .308", discipline: .rifle,
                                 clickUnit: .moa, clickValue: 0.25, distanceValue: 100, distanceUnit: .yards),
                groups: [
                    ShotGroup(shots: [
                        Shot(offsetInches: Vec2(1.0, 0.75)),
                        Shot(offsetInches: Vec2(0.9, 0.95)),
                        Shot(offsetInches: Vec2(1.1, 0.85)),
                    ])
                ],
                title: "Tikka T3x .308 · 100 yd"
            ),
            ZeroingSession(
                serial: "DEMO-0002-BBBB",
                paperSize: .letter,
                createdAt: Date(timeIntervalSince1970: 1_716_500_000),
                profile: Profile(name: "Glock MOS red-dot", discipline: .pistol,
                                 clickUnit: .moa, clickValue: 1.0, distanceValue: 15, distanceUnit: .yards),
                groups: [
                    ShotGroup(shots: [
                        Shot(offsetInches: Vec2(0.05, -0.03)),
                        Shot(offsetInches: Vec2(-0.04, 0.05)),
                        Shot(offsetInches: Vec2(0.02, 0.0)),
                    ])
                ],
                title: "Glock MOS red-dot · 15 yd"
            ),
            ZeroingSession(
                serial: "DEMO-0003-CCCC",
                paperSize: .letter,
                createdAt: Date(timeIntervalSince1970: 1_716_000_000),
                profile: Profile(name: "Hoyt compound", discipline: .archery,
                                 distanceValue: 20, distanceUnit: .yards),
                groups: [
                    ShotGroup(shots: [
                        Shot(offsetInches: Vec2(-1.6, -2.1)),
                        Shot(offsetInches: Vec2(-1.4, -1.9)),
                        Shot(offsetInches: Vec2(-1.7, -2.0)),
                    ])
                ],
                title: "Hoyt compound · 20 yd"
            ),
        ]
    }
}
