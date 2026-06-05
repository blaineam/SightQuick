import Foundation
import SightKit

/// A persisted zeroing session: one physical target sheet, its rifle profile,
/// and the shot groups fired against it.
struct ZeroingSession: Identifiable, Codable, Hashable {
    var id: UUID
    var serial: String
    var paperSize: PaperSize
    var createdAt: Date
    var profile: RifleProfile
    var groups: [ShotGroup]
    var title: String

    init(
        id: UUID = UUID(),
        serial: String,
        paperSize: PaperSize,
        createdAt: Date = Date(),
        profile: RifleProfile,
        groups: [ShotGroup] = [],
        title: String? = nil
    ) {
        self.id = id
        self.serial = serial
        self.paperSize = paperSize
        self.createdAt = createdAt
        self.profile = profile
        self.groups = groups
        self.title = title ?? "\(profile.name) · \(Int(profile.distanceYards)) yd"
    }

    var shortSerial: String { String(serial.prefix(8)).uppercased() }

    /// The correction to dial given the groups fired so far.
    var currentAdjustment: Adjustment? {
        guard let first = groups.first else { return nil }
        if groups.count >= 2 {
            return ScopeSolver.calibratedAdjustment(
                firstGroup: first, secondGroup: groups[1], profile: profile)
        }
        return ScopeSolver.initialAdjustment(group: first, profile: profile)
    }

    var isCalibrated: Bool { groups.count >= 2 }
    var isZeroed: Bool { currentAdjustment?.isZeroed ?? false }

    /// Deterministically reconstructs the printable spec from stored fields, so
    /// reprinting a session yields the identical serialized target.
    var targetSpec: TargetSpec {
        TargetSpec(serial: serial, paperSize: paperSize, createdAt: createdAt)
    }
}

// MARK: - Demo data (screenshots / previews — deterministic, no PII)

enum DemoData {
    static let profile = RifleProfile(name: "Tikka T3x .308", clickValueMOA: 0.25, distanceYards: 100)

    static func sessions() -> [ZeroingSession] {
        [
            ZeroingSession(
                serial: "DEMO-0001-AAAA",
                paperSize: .letter,
                createdAt: Date(timeIntervalSince1970: 1_717_000_000),
                profile: profile,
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
                createdAt: Date(timeIntervalSince1970: 1_716_000_000),
                profile: RifleProfile(name: "AR-15 5.56", clickValueMOA: 0.5, distanceYards: 50),
                groups: [
                    ShotGroup(shots: [
                        Shot(offsetInches: Vec2(0.1, -0.05)),
                        Shot(offsetInches: Vec2(-0.08, 0.06)),
                        Shot(offsetInches: Vec2(0.02, 0.0)),
                    ]),
                    ShotGroup(shots: [
                        Shot(offsetInches: Vec2(0.03, 0.02)),
                        Shot(offsetInches: Vec2(-0.02, -0.01)),
                        Shot(offsetInches: Vec2(0.0, 0.03)),
                    ]),
                ],
                title: "AR-15 5.56 · 50 yd"
            ),
        ]
    }
}
