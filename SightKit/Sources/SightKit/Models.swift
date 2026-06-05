import Foundation
import CoreGraphics

/// A simple 2D vector used throughout the scope math. In *impact space* the
/// convention is: `x` positive = point-of-impact to the **right** of aim,
/// `y` positive = point-of-impact **above** aim. Values are either inches
/// (geometry) or clicks (after conversion through ``RifleProfile``).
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

/// Printable paper sizes the generator supports. Dimensions are portrait.
public enum PaperSize: String, CaseIterable, Sendable, Codable, Identifiable {
    case letter
    case a4
    case tabloid

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .letter: "US Letter"
        case .a4: "A4"
        case .tabloid: "Tabloid"
        }
    }

    public var dimensionsText: String {
        switch self {
        case .letter: "8.5 × 11 in"
        case .a4: "210 × 297 mm"
        case .tabloid: "11 × 17 in"
        }
    }

    /// Portrait page size in inches.
    public var sizeInches: CGSize {
        switch self {
        case .letter: CGSize(width: 8.5, height: 11)
        case .a4: CGSize(width: 8.2677, height: 11.6929) // 210 × 297 mm
        case .tabloid: CGSize(width: 11, height: 17)
        }
    }

    /// Portrait page size in PostScript points (72 pt = 1 in).
    public var sizePoints: CGSize {
        CGSize(width: sizeInches.width * 72.0, height: sizeInches.height * 72.0)
    }
}

/// A rifle/scope configuration that maps physical impact offsets to clicks.
public struct RifleProfile: Identifiable, Sendable, Codable, Hashable {
    public var id: UUID
    public var name: String
    /// Click value in MOA (e.g. 0.25 for a ¼-MOA scope).
    public var clickValueMOA: Double
    /// Distance to target in yards.
    public var distanceYards: Double

    public init(id: UUID = UUID(), name: String, clickValueMOA: Double = 0.25, distanceYards: Double = 100) {
        self.id = id
        self.name = name
        self.clickValueMOA = clickValueMOA
        self.distanceYards = distanceYards
    }

    /// Inches the point of impact shifts per click at this distance.
    /// 1 MOA ≈ 1.0472 in at 100 yd.
    public var inchesPerClick: Double {
        clickValueMOA * 1.0471975512 * (distanceYards / 100.0)
    }

    public static let `default` = RifleProfile(name: "My Rifle")
}

/// A single detected (or user-placed) bullet hole, as an offset from the aim
/// point in inches.
public struct Shot: Identifiable, Sendable, Codable, Hashable {
    public var id: UUID
    public var offsetInches: Vec2
    /// 0...1 detector confidence (1 for user-placed shots).
    public var confidence: Double

    public init(id: UUID = UUID(), offsetInches: Vec2, confidence: Double = 1) {
        self.id = id
        self.offsetInches = offsetInches
        self.confidence = confidence
    }
}

/// A group of shots (typically three) fired with a single scope setting.
public struct ShotGroup: Identifiable, Sendable, Codable, Hashable {
    public var id: UUID
    public var shots: [Shot]

    public init(id: UUID = UUID(), shots: [Shot]) {
        self.id = id
        self.shots = shots
    }

    /// Group center in inches, optionally discarding the single furthest flier
    /// (only when more than three shots are present — per the algorithm).
    public func centroidInches(discardOutlier: Bool = true) -> Vec2 {
        ScopeMath.centroid(shots.map(\.offsetInches), discardOutlier: discardOutlier)
    }

    /// Group center converted to clicks for the given rifle profile.
    public func centroidClicks(profile: RifleProfile, discardOutlier: Bool = true) -> Vec2 {
        let c = centroidInches(discardOutlier: discardOutlier)
        let ipc = profile.inchesPerClick
        guard ipc > 0 else { return .zero }
        return Vec2(c.x / ipc, c.y / ipc)
    }

    /// Extreme spread (largest pairwise distance) in inches — the group size.
    public var extremeSpreadInches: Double {
        var maxD = 0.0
        for i in shots.indices {
            for j in (i + 1)..<shots.count {
                maxD = max(maxD, shots[i].offsetInches.distance(to: shots[j].offsetInches))
            }
        }
        return maxD
    }
}

/// A scope correction expressed in clicks. `clicks` is in *impact space*
/// (x right-positive, y up-positive); the labels translate that into the
/// reverse turret directions the shooter dials.
public struct Adjustment: Sendable, Equatable, Codable {
    public let clicks: Vec2

    public init(clicks: Vec2) {
        self.clicks = clicks
    }

    public var horizontalClicks: Int { Int(abs(clicks.x).rounded()) }
    public var verticalClicks: Int { Int(abs(clicks.y).rounded()) }

    /// Impact right of aim → dial **Left**, and vice versa.
    public var horizontalLabel: String {
        horizontalClicks == 0 ? "Centered" : (clicks.x > 0 ? "Left" : "Right")
    }

    /// Impact above aim → dial **Down**, and vice versa.
    public var verticalLabel: String {
        verticalClicks == 0 ? "Centered" : (clicks.y > 0 ? "Down" : "Up")
    }

    public var isZeroed: Bool { horizontalClicks == 0 && verticalClicks == 0 }

    public var summary: String {
        if isZeroed { return "Zeroed — no adjustment needed" }
        var parts: [String] = []
        if horizontalClicks > 0 { parts.append("\(horizontalLabel) \(horizontalClicks)") }
        if verticalClicks > 0 { parts.append("\(verticalLabel) \(verticalClicks)") }
        return parts.joined(separator: ", ") + " clicks"
    }
}
