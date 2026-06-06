import Foundation
import CoreGraphics

/// A simple 2D vector. In *impact space* the convention is: `x` positive =
/// point-of-impact to the **right** of aim, `y` positive = **above** aim.
public struct Vec2: Equatable, Sendable, Codable, Hashable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(0, 0)

    public static func - (lhs: Vec2, rhs: Vec2) -> Vec2 { Vec2(lhs.x - rhs.x, lhs.y - rhs.y) }
    public static func + (lhs: Vec2, rhs: Vec2) -> Vec2 { Vec2(lhs.x + rhs.x, lhs.y + rhs.y) }
    public static func * (lhs: Vec2, rhs: Double) -> Vec2 { Vec2(lhs.x * rhs, lhs.y * rhs) }

    public func distance(to other: Vec2) -> Double { hypot(x - other.x, y - other.y) }
    public var magnitude: Double { hypot(x, y) }
}

// MARK: - Units

/// Display unit system. Drives the printed grid and on-screen measurements.
public enum MeasurementSystem: String, CaseIterable, Sendable, Codable, Identifiable {
    case imperial
    case metric

    public var id: String { rawValue }
    public var displayName: String { self == .imperial ? "Imperial (in / yd)" : "Metric (cm / m)" }

    /// The printed grid spacing in inches: ¼" imperial, 1 cm metric.
    public var gridSpacingInches: Double { self == .imperial ? 0.25 : 1.0 / 2.54 }

    /// Formats a length given in inches for this system.
    public func length(_ inches: Double, fractionDigits: Int? = nil) -> String {
        switch self {
        case .imperial:
            return String(format: "%.\(fractionDigits ?? 2)f in", inches)
        case .metric:
            return String(format: "%.\(fractionDigits ?? 1)f cm", inches * 2.54)
        }
    }

    /// Best default for the current device locale.
    public static var deviceDefault: MeasurementSystem {
        if #available(iOS 16, macOS 13, *) {
            return Locale.current.measurementSystem == .metric ? .metric : .imperial
        }
        return (Locale.current.usesMetricSystem) ? .metric : .imperial
    }
}

public enum DistanceUnit: String, CaseIterable, Sendable, Codable, Identifiable {
    case yards
    case meters
    public var id: String { rawValue }
    public var short: String { self == .yards ? "yd" : "m" }
    public var inchesPerUnit: Double { self == .yards ? 36.0 : 39.3700787 }
}

/// What you're sighting in. Rifle/pistol use optic clicks; archery moves a sight.
public enum Discipline: String, CaseIterable, Sendable, Codable, Identifiable {
    case rifle
    case pistol
    case archery
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .rifle: "Rifle"
        case .pistol: "Pistol / Red Dot"
        case .archery: "Archery"
        }
    }
    public var usesClicks: Bool { self != .archery }
}

/// Optic adjustment unit.
public enum ClickUnit: String, CaseIterable, Sendable, Codable, Identifiable {
    case moa
    case mil
    public var id: String { rawValue }
    public var displayName: String { self == .moa ? "MOA" : "MIL" }
    /// Radians subtended by one of these units.
    public var radiansPerUnit: Double {
        switch self {
        case .moa: (1.0 / 60.0) * (.pi / 180.0) // 1 MOA
        case .mil: 0.001                          // 1 milliradian
        }
    }
}

/// How the printed grid squares are sized. Length grids are distance-agnostic;
/// MOA/MIL grids subtend a fixed angle at the target's zero distance, turning the
/// grid into an adjustment ruler (count squares from the dot = MOA/MIL of error).
/// Detection always measures inches from the orange dot — the grid is a visual aid.
public enum GridUnit: Sendable, Hashable {
    case none              // no grid lines — works at any distance
    case inches            // ¼"
    case centimeters       // 1 cm
    case moa(Double)       // N MOA per square
    case mil(Double)       // N mil per square

    /// Spacing in inches (0 = no grid); angular grids need the zero distance.
    public func spacingInches(distanceInches: Double) -> Double {
        switch self {
        case .none: 0
        case .inches: 0.25
        case .centimeters: 1.0 / 2.54
        case .moa(let n): n * ClickUnit.moa.radiansPerUnit * distanceInches
        case .mil(let n): n * ClickUnit.mil.radiansPerUnit * distanceInches
        }
    }

    /// Caption printed on the target, e.g. "1 MOA grid · 100 yd".
    public func label(distanceText: String) -> String {
        switch self {
        case .none: "No grid"
        case .inches: "¼ in grid"
        case .centimeters: "1 cm grid"
        case .moa(let n): "\(GridUnit.fmt(n)) MOA grid · \(distanceText)"
        case .mil(let n): "\(GridUnit.fmt(n)) mil grid · \(distanceText)"
        }
    }

    /// Short menu name, e.g. "1 MOA".
    public var menuName: String {
        switch self {
        case .none: "No grid"
        case .inches: "¼ inch"
        case .centimeters: "1 cm"
        case .moa(let n): "\(GridUnit.fmt(n)) MOA"
        case .mil(let n): "\(GridUnit.fmt(n)) mil"
        }
    }

    private static func fmt(_ n: Double) -> String {
        n == n.rounded() ? String(Int(n)) : String(format: "%g", n)
    }
}

// MARK: - Paper

public enum PaperSize: String, CaseIterable, Sendable, Codable, Identifiable {
    case letter
    case a4
    case tabloid
    case ansiC
    case archD
    case a3
    case a2

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .letter: "US Letter"
        case .a4: "A4"
        case .tabloid: "Tabloid"
        case .ansiC: "ANSI C"
        case .archD: "ARCH D"
        case .a3: "A3"
        case .a2: "A2"
        }
    }

    public var dimensionsText: String {
        switch self {
        case .letter: "8.5 × 11 in"
        case .a4: "210 × 297 mm"
        case .tabloid: "11 × 17 in"
        case .ansiC: "17 × 22 in"
        case .archD: "24 × 36 in"
        case .a3: "297 × 420 mm"
        case .a2: "420 × 594 mm"
        }
    }

    /// True for sizes that need a large-format / print-shop printer.
    public var isLargeFormat: Bool {
        switch self {
        case .letter, .a4, .tabloid: false
        case .ansiC, .archD, .a3, .a2: true
        }
    }

    /// Portrait page size in inches.
    public var sizeInches: CGSize {
        switch self {
        case .letter: CGSize(width: 8.5, height: 11)
        case .a4: CGSize(width: 8.2677, height: 11.6929)   // 210 × 297 mm
        case .tabloid: CGSize(width: 11, height: 17)
        case .ansiC: CGSize(width: 17, height: 22)
        case .archD: CGSize(width: 24, height: 36)
        case .a3: CGSize(width: 11.6929, height: 16.5354)  // 297 × 420 mm
        case .a2: CGSize(width: 16.5354, height: 23.3858)  // 420 × 594 mm
        }
    }

    /// Portrait page size in PostScript points (72 pt = 1 in).
    public var sizePoints: CGSize {
        CGSize(width: sizeInches.width * 72.0, height: sizeInches.height * 72.0)
    }
}

// MARK: - Profile

/// A sighting setup: the discipline, its optic's click value (rifle/pistol),
/// and the zero distance. Maps physical impact offsets to clicks.
public struct Profile: Identifiable, Sendable, Codable, Hashable {
    public var id: UUID
    public var name: String
    public var discipline: Discipline
    public var clickUnit: ClickUnit
    /// Value per click in `clickUnit` (e.g. 0.25 MOA, 0.1 MIL). Unused for archery.
    public var clickValue: Double
    public var distanceValue: Double
    public var distanceUnit: DistanceUnit

    public init(
        id: UUID = UUID(),
        name: String,
        discipline: Discipline = .rifle,
        clickUnit: ClickUnit = .moa,
        clickValue: Double = 0.25,
        distanceValue: Double = 100,
        distanceUnit: DistanceUnit = .yards
    ) {
        self.id = id
        self.name = name
        self.discipline = discipline
        self.clickUnit = clickUnit
        self.clickValue = clickValue
        self.distanceValue = distanceValue
        self.distanceUnit = distanceUnit
    }

    enum CodingKeys: String, CodingKey {
        case id, name, discipline, clickUnit, clickValue, distanceValue, distanceUnit
    }

    /// Tolerant decode: a missing or changed field falls back to a default
    /// instead of failing — so a model change never silently wipes saved
    /// profiles. (The synthesized encoder writes the same keys.)
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? "My Rifle"
        discipline = (try? c.decode(Discipline.self, forKey: .discipline)) ?? .rifle
        clickUnit = (try? c.decode(ClickUnit.self, forKey: .clickUnit)) ?? .moa
        clickValue = (try? c.decode(Double.self, forKey: .clickValue)) ?? 0.25
        distanceValue = (try? c.decode(Double.self, forKey: .distanceValue)) ?? 100
        distanceUnit = (try? c.decode(DistanceUnit.self, forKey: .distanceUnit)) ?? .yards
    }

    public var distanceInches: Double { distanceValue * distanceUnit.inchesPerUnit }

    /// Angle subtended by one click.
    public var radiansPerClick: Double { clickValue * clickUnit.radiansPerUnit }

    /// Inches the point of impact shifts per click at this distance.
    /// `radiansPerClick · distanceInches` — unifies MOA, MIL, yards and meters,
    /// and scales naturally to close range.
    public var inchesPerClick: Double { radiansPerClick * distanceInches }

    public var distanceText: String { "\(Int(distanceValue)) \(distanceUnit.short)" }

    /// Inches subtended by one of the optic's angular units (MOA/MIL) at distance.
    public var inchesPerAngularUnit: Double { clickUnit.radiansPerUnit * distanceInches }

    /// A linear size (inches) expressed in the profile's angular unit (0 if N/A).
    public func angularSize(inches: Double) -> Double {
        inchesPerAngularUnit > 0 ? inches / inchesPerAngularUnit : 0
    }

    /// "MOA" / "MIL".
    public var angularUnitName: String { clickUnit.displayName }

    public static let `default` = Profile(name: "My Rifle")
}

// MARK: - Shots

/// A detected (or user-placed) bullet/arrow hole, as an offset from the aim
/// point in inches (x right+, y up+).
public struct Shot: Identifiable, Sendable, Codable, Hashable {
    public var id: UUID
    public var offsetInches: Vec2
    public var confidence: Double

    public init(id: UUID = UUID(), offsetInches: Vec2, confidence: Double = 1) {
        self.id = id
        self.offsetInches = offsetInches
        self.confidence = confidence
    }
}

/// A group of shots fired with a single sight setting.
public struct ShotGroup: Identifiable, Sendable, Codable, Hashable {
    public var id: UUID
    public var shots: [Shot]

    public init(id: UUID = UUID(), shots: [Shot]) {
        self.id = id
        self.shots = shots
    }

    /// Group center in inches, optionally discarding the furthest flier (>3 shots).
    public func centroidInches(discardOutlier: Bool = true) -> Vec2 {
        ScopeMath.centroid(shots.map(\.offsetInches), discardOutlier: discardOutlier)
    }

    /// Group center converted to clicks for the given profile.
    public func centroidClicks(profile: Profile, discardOutlier: Bool = true) -> Vec2 {
        let c = centroidInches(discardOutlier: discardOutlier)
        let ipc = profile.inchesPerClick
        guard ipc > 0 else { return .zero }
        return Vec2(c.x / ipc, c.y / ipc)
    }

    /// Extreme spread (largest pairwise distance) in inches — the group "size".
    /// Uses *all* shots (a flier counts against your group size).
    public var extremeSpreadInches: Double {
        var maxD = 0.0
        for i in shots.indices {
            for j in (i + 1)..<shots.count {
                maxD = max(maxD, shots[i].offsetInches.distance(to: shots[j].offsetInches))
            }
        }
        return maxD
    }

    /// Mean radius: average distance of each shot from the group center. More
    /// flier-tolerant than extreme spread. Uses all shots.
    public var meanRadiusInches: Double {
        guard !shots.isEmpty else { return 0 }
        let c = centroidInches(discardOutlier: false)
        return shots.map { $0.offsetInches.distance(to: c) }.reduce(0, +) / Double(shots.count)
    }
}

// MARK: - Adjustment

public enum AdjustmentKind: String, Sendable, Codable {
    case clicks      // dial the optic turrets
    case sightMove   // move an archery sight ("chase the arrow")
    case zeroed
}

/// The correction to make. For `clicks`, directions are the *reverse* of the
/// impact (impact right → dial Left). For `sightMove`, directions are *toward*
/// the impact (chase the arrow) and magnitudes are distances.
public struct Adjustment: Sendable, Equatable, Codable {
    public let kind: AdjustmentKind
    /// Signed clicks in impact space (x right+, y up+). Zero for archery.
    public let clicks: Vec2
    /// Group center offset from aim, in inches (impact space).
    public let impact: Vec2
    public let system: MeasurementSystem

    public init(kind: AdjustmentKind, clicks: Vec2, impact: Vec2, system: MeasurementSystem) {
        self.kind = kind
        self.clicks = clicks
        self.impact = impact
        self.system = system
    }

    public var isZeroed: Bool { kind == .zeroed }

    // MARK: Clicks (rifle / pistol)
    public var horizontalClicks: Int { Int(abs(clicks.x).rounded()) }
    public var verticalClicks: Int { Int(abs(clicks.y).rounded()) }
    /// Reverse of impact: impact right → dial Left.
    public var windageLabel: String { clicks.x > 0 ? "Left" : "Right" }
    public var elevationLabel: String { clicks.y > 0 ? "Down" : "Up" }

    // MARK: Sight move (archery) — toward the impact
    public var horizontalMoveText: String { system.length(abs(impact.x)) }
    public var verticalMoveText: String { system.length(abs(impact.y)) }
    /// Move the sight toward the impact (chase the arrow).
    public var moveHorizontalLabel: String { impact.x >= 0 ? "Right" : "Left" }
    public var moveVerticalLabel: String { impact.y >= 0 ? "Up" : "Down" }

    public var summary: String {
        switch kind {
        case .zeroed:
            return "Dialed in"
        case .clicks:
            var parts: [String] = []
            if horizontalClicks > 0 { parts.append("\(windageLabel) \(horizontalClicks)") }
            if verticalClicks > 0 { parts.append("\(elevationLabel) \(verticalClicks)") }
            return parts.joined(separator: ", ") + " clicks"
        case .sightMove:
            var parts: [String] = []
            if abs(impact.x) >= 0.05 { parts.append("\(moveHorizontalLabel) \(horizontalMoveText)") }
            if abs(impact.y) >= 0.05 { parts.append("\(moveVerticalLabel) \(verticalMoveText)") }
            return "Move sight " + parts.joined(separator: ", ")
        }
    }
}
