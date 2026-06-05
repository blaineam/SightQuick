import Foundation

/// Pure, unit-agnostic scope math. Inputs and outputs are ``Vec2`` values in
/// *click space* (or any consistent unit — the calibration is scale-free).
/// This is a direct implementation of the SightQuick algorithm
/// (see `Legacy/algo.pdf`).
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

    /// Two-group calibrated correction, per `algo.pdf`.
    ///
    /// `g1` is the first group's center (which equals the clicks that were then
    /// dialed). `g2` is the second group's center after dialing `g1`. The
    /// actual movement `A1 = g1 - g2` reveals the true inches-per-click `E =
    /// A1 / g1`, and the remaining correction is `g2 / E`.
    public static func calibratedClicks(g1: Vec2, g2: Vec2) -> Vec2 {
        let a1 = g1 - g2
        // E = movement per click on each axis. Fall back to 1 (the nominal
        // grid==click assumption) if an axis had no first-group offset.
        let ex = g1.x != 0 ? a1.x / g1.x : 1
        let ey = g1.y != 0 ? a1.y / g1.y : 1
        // Final correction = remaining error / movement-per-click. If an axis
        // didn't move at all (E≈0) we can't calibrate it, so fall back to the
        // nominal remaining error.
        let fx = abs(ex) > 1e-6 ? g2.x / ex : g2.x
        let fy = abs(ey) > 1e-6 ? g2.y / ey : g2.y
        return Vec2(fx, fy)
    }
}

/// High-level solver that bridges ``ShotGroup`` / ``RifleProfile`` to
/// ``Adjustment``.
public enum ScopeSolver {

    /// First-pass correction: dial the negative of the group center. Direction
    /// labels on ``Adjustment`` encode the reverse turret movement.
    public static func initialAdjustment(group: ShotGroup, profile: RifleProfile) -> Adjustment {
        Adjustment(clicks: group.centroidClicks(profile: profile))
    }

    /// Calibrated correction from a first and second group fired on the same
    /// target (the second after dialing the first correction).
    public static func calibratedAdjustment(
        firstGroup: ShotGroup,
        secondGroup: ShotGroup,
        profile: RifleProfile
    ) -> Adjustment {
        let g1 = firstGroup.centroidClicks(profile: profile)
        let g2 = secondGroup.centroidClicks(profile: profile)
        return Adjustment(clicks: ScopeMath.calibratedClicks(g1: g1, g2: g2))
    }

    /// Isolates a freshly fired group from a re-photographed target by removing
    /// holes that match shots already recorded in earlier groups.
    public static func newShots(
        allShots: [Shot],
        known: [Shot],
        toleranceInches: Double = 0.3
    ) -> [Shot] {
        allShots.filter { candidate in
            !known.contains { $0.offsetInches.distance(to: candidate.offsetInches) < toleranceInches }
        }
    }
}
