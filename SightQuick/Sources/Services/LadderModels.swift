import Foundation
import SightKit

/// One dot on a load-development ladder: a label (charge/name) and its group.
struct LadderDot: Identifiable, Codable, Hashable {
    var index: Int
    var label: String
    var shots: [Shot] = []

    var id: Int { index }
    var group: ShotGroup { ShotGroup(shots: shots) }
    var hasShots: Bool { !shots.isEmpty }
}

/// A charge-ladder session: one multi-dot sheet, one group per dot.
struct LadderSession: Identifiable, Codable, Hashable {
    var id: UUID
    var serial: String
    var paperSize: PaperSize
    var system: MeasurementSystem
    var rows: Int
    var cols: Int
    var createdAt: Date
    var profile: Profile
    var dots: [LadderDot]
    var title: String

    init(
        id: UUID = UUID(), serial: String, paperSize: PaperSize, system: MeasurementSystem = .imperial,
        rows: Int, cols: Int, createdAt: Date = Date(), profile: Profile, dots: [LadderDot], title: String? = nil
    ) {
        self.id = id
        self.serial = serial
        self.paperSize = paperSize
        self.system = system
        self.rows = rows
        self.cols = cols
        self.createdAt = createdAt
        self.profile = profile
        self.dots = dots
        self.title = title ?? "Load ladder · \(profile.name)"
    }

    var shortSerial: String { String(serial.prefix(8)).uppercased() }
    var shotDotCount: Int { dots.filter(\.hasShots).count }

    /// Dots with shots, smallest group first.
    var ranked: [LadderDot] {
        dots.filter(\.hasShots).sorted { $0.group.extremeSpreadInches < $1.group.extremeSpreadInches }
    }
    /// The accuracy node — the tightest group's dot index.
    var bestDotIndex: Int? { ranked.first?.index }

    var targetSpec: TargetSpec {
        TargetSpec(serial: serial, paperSize: paperSize, system: system,
                   ladderRows: rows, ladderCols: cols, createdAt: createdAt)
    }

    /// Auto charge-ladder labels, e.g. 43.1, 43.3, … from a start + step.
    static func chargeLabels(count: Int, start: Double, step: Double) -> [String] {
        (0..<count).map { String(format: "%.1f", start + Double($0) * step) }
    }
}

enum LadderDemo {
    static func session() -> LadderSession {
        let profile = Profile(name: "6.5 Creedmoor", discipline: .rifle, clickUnit: .moa,
                              clickValue: 0.25, distanceValue: 100, distanceUnit: .yards)
        // 2×5 ladder; tighter groups around the 44.1 node.
        let sizes: [Double] = [0.9, 1.3, 0.8, 1.1, 1.5, 0.5, 0.7, 1.0, 1.2, 1.4]
        let labels = LadderSession.chargeLabels(count: 10, start: 43.1, step: 0.2)
        var dots: [LadderDot] = []
        for i in 0..<10 {
            let r = sizes[i] / 2
            dots.append(LadderDot(index: i, label: labels[i], shots: [
                Shot(offsetInches: Vec2(-r, 0.2)),
                Shot(offsetInches: Vec2(r, 0.1)),
                Shot(offsetInches: Vec2(0, 0.2 - r * 0.3)),
            ]))
        }
        return LadderSession(serial: "DEMO-LAD-0001", paperSize: .letter,
                             rows: 2, cols: 5,
                             createdAt: Date(timeIntervalSince1970: 1_717_200_000),
                             profile: profile, dots: dots,
                             title: "6.5 Creedmoor · Varget ladder")
    }
}
