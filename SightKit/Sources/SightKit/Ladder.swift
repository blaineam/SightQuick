import Foundation
import CoreGraphics

/// Output of a ladder (multi-dot) detection pass. Holes are absolute pixels in
/// `rectifiedImage`; the app clusters them to `dotPixels` (and lets the user
/// re-assign), then computes per-dot groups.
/// `@unchecked Sendable`: the only non-Sendable member is the immutable CGImage.
public struct LadderDetection: @unchecked Sendable {
    public var rectifiedImage: CGImage?
    public var imageSize: CGSize
    public var pixelsPerInch: Double
    public var dotPixels: [CGPoint]
    public var holePixels: [CGPoint]
    public var spec: TargetSpec?
    public var warnings: [String]

    public init(
        rectifiedImage: CGImage? = nil, imageSize: CGSize = .zero, pixelsPerInch: Double = 1,
        dotPixels: [CGPoint] = [], holePixels: [CGPoint] = [], spec: TargetSpec? = nil, warnings: [String] = []
    ) {
        self.rectifiedImage = rectifiedImage
        self.imageSize = imageSize
        self.pixelsPerInch = pixelsPerInch
        self.dotPixels = dotPixels
        self.holePixels = holePixels
        self.spec = spec
        self.warnings = warnings
    }

    /// A hole's offset (inches, x right+, y up+) relative to a dot pixel center.
    public func offsetInches(hole: CGPoint, dot: CGPoint) -> Vec2 {
        Vec2((Double(hole.x) - Double(dot.x)) / pixelsPerInch,
             (Double(dot.y) - Double(hole.y)) / pixelsPerInch)
    }
}

/// Pure clustering: assigns holes to the nearest dot within a max distance.
public enum LadderAnalyzer {
    /// For each hole, the index of the nearest dot within `maxDist`, else nil.
    public static func assign(holes: [Vec2], dots: [Vec2], maxDist: Double) -> [Int?] {
        holes.map { hole in
            var best: Int?
            var bestDist = maxDist
            for (i, dot) in dots.enumerated() {
                let d = hole.distance(to: dot)
                if d <= bestDist { bestDist = d; best = i }
            }
            return best
        }
    }
}
