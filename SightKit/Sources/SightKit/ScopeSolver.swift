import Foundation

/// Pure, unit-agnostic scope math. Inputs/outputs are ``Vec2`` values in a
/// consistent unit (clicks, or inches) — the calibration is scale-free.
/// Direct implementation of `Legacy/algo.pdf`.
public enum ScopeMath {

    /// Average of the points, discarding the single furthest flier when more
    /// than three points are present.
    public static func centroid(_ points: [Vec2], discardOutlier: Bool = true) -> Vec2 {
        guard !points.isEmpty else { return .zero }
        var working = points
        if discardOutlier && working.count > 3 {
            let mean = mean(working)
            if let flier = working.indices.max(by: {
                working[$0].distance(to: mean) < working[$1].distance(to: mean)
            }) {
                working.remove(at: flier)
            }
        }
        return mean(working)
    }

    static func mean(_ points: [Vec2]) -> Vec2 {
        let n = Double(points.count)
        let sum = points.reduce(Vec2.zero, +)
        return Vec2(sum.x / n, sum.y / n)
    }

    /// Two-group calibrated correction, per `algo.pdf`. `g1` is the first
    /// group's center (= clicks then dialed); `g2` the second group's center.
    public static func calibratedClicks(g1: Vec2, g2: Vec2) -> Vec2 {
        let a1 = g1 - g2
        let ex = g1.x != 0 ? a1.x / g1.x : 1
        let ey = g1.y != 0 ? a1.y / g1.y : 1
        let fx = abs(ex) > 1e-6 ? g2.x / ex : g2.x
        let fy = abs(ey) > 1e-6 ? g2.y / ey : g2.y
        return Vec2(fx, fy)
    }
}

/// Bridges ``ShotGroup`` / ``Profile`` to ``Adjustment``, dispatching on the
/// discipline (optic clicks for rifle/pistol, sight movement for archery).
public enum ScopeSolver {

    /// First-pass correction from a single group.
    public static func adjustment(
        group: ShotGroup, profile: Profile, system: MeasurementSystem
    ) -> Adjustment {
        switch profile.discipline {
        case .rifle, .pistol:
            return clicksAdjustment(group.centroidClicks(profile: profile),
                                    impact: group.centroidInches(), system: system)
        case .archery:
            return sightMoveAdjustment(impact: group.centroidInches(), system: system)
        }
    }

    /// Calibrated correction from two groups (the second fired after dialing the
    /// first). Archery has no click calibration, so it simply re-measures.
    public static func calibratedAdjustment(
        firstGroup: ShotGroup, secondGroup: ShotGroup, profile: Profile, system: MeasurementSystem
    ) -> Adjustment {
        switch profile.discipline {
        case .rifle, .pistol:
            let g1 = firstGroup.centroidClicks(profile: profile)
            let g2 = secondGroup.centroidClicks(profile: profile)
            return clicksAdjustment(ScopeMath.calibratedClicks(g1: g1, g2: g2),
                                    impact: secondGroup.centroidInches(), system: system)
        case .archery:
            return sightMoveAdjustment(impact: secondGroup.centroidInches(), system: system)
        }
    }

    static func clicksAdjustment(_ clicks: Vec2, impact: Vec2, system: MeasurementSystem) -> Adjustment {
        let zeroed = Int(abs(clicks.x).rounded()) == 0 && Int(abs(clicks.y).rounded()) == 0
        return Adjustment(kind: zeroed ? .zeroed : .clicks, clicks: clicks, impact: impact, system: system)
    }

    static func sightMoveAdjustment(impact: Vec2, system: MeasurementSystem) -> Adjustment {
        let zeroed = impact.magnitude < 0.2 // within ~3/16"
        return Adjustment(kind: zeroed ? .zeroed : .sightMove, clicks: .zero, impact: impact, system: system)
    }

    /// Isolates a freshly fired group from a re-photographed target by removing
    /// holes that match shots already recorded in earlier groups.
    public static func newShots(
        allShots: [Shot], known: [Shot], toleranceInches: Double = 0.3
    ) -> [Shot] {
        allShots.filter { candidate in
            !known.contains { $0.offsetInches.distance(to: candidate.offsetInches) < toleranceInches }
        }
    }
}
