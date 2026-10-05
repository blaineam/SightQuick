import Testing
import Foundation
import CoreGraphics
@testable import SightKit

/// Detection inputs the bundled fixtures don't cover: photos that aren't a
/// target at all, sideways / upside-down photos, and ladder dot ordering.
@Suite("Detection robustness")
struct DetectionRobustnessTests {

    private func context(_ w: Int, _ h: Int) throws -> CGContext {
        try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    }

    /// Upright letter target with one hole at a known offset (inches, y up+).
    private func targetWithHole(dxIn: Double, dyUpIn: Double, ppi: Double = 200) throws -> CGImage {
        let spec = TargetSpec.mint(paperSize: .letter)
        let base = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: ppi)
        let ctx = try context(base.width, base.height)
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
        let aim = spec.aimPointInches
        let px = (Double(aim.x) + dxIn) * ppi
        let pyTop = (Double(aim.y) - dyUpIn) * ppi
        let r = 0.09 * ppi
        ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: px - r, y: Double(base.height) - pyTop - r, width: 2 * r, height: 2 * r))
        return try #require(ctx.makeImage())
    }

    /// Rotates an image by a multiple of 90° (clockwise quarter turns).
    private func rotated(_ img: CGImage, quarterTurns: Int) throws -> CGImage {
        let q = ((quarterTurns % 4) + 4) % 4
        let w = q % 2 == 0 ? img.width : img.height
        let h = q % 2 == 0 ? img.height : img.width
        let ctx = try context(w, h)
        ctx.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
        ctx.rotate(by: -CGFloat(q) * .pi / 2) // CG is y-up: negative = clockwise on screen
        ctx.draw(img, in: CGRect(x: -CGFloat(img.width) / 2, y: -CGFloat(img.height) / 2,
                                 width: CGFloat(img.width), height: CGFloat(img.height)))
        return try #require(ctx.makeImage())
    }

    @Test("A blank sheet (no target) returns no aim, no shots, and a warning — no crash")
    func blankImage() throws {
        let ctx = try context(850, 1100)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 850, height: 1100))
        let res = ShotDetector.detect(in: try #require(ctx.makeImage()))
        #expect(res.spec == nil)
        #expect(res.shots.isEmpty)
        #expect(!res.warnings.isEmpty)
    }

    @Test("A tiny image doesn't crash detection or ladder detection")
    func tinyImage() throws {
        let ctx = try context(4, 4)
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        let img = try #require(ctx.makeImage())
        _ = ShotDetector.detect(in: img)
        let ladder = ShotDetector.detectLadder(in: img)
        #expect(ladder.dotPixels.count <= 1)
    }

    @Test("Sideways and upside-down photos give the same hole offset as upright", arguments: [1, 2, 3])
    func rotatedPhoto(quarterTurns: Int) throws {
        let upright = try targetWithHole(dxIn: 1.5, dyUpIn: 1.0)
        let res = ShotDetector.detect(in: try rotated(upright, quarterTurns: quarterTurns))
        #expect(res.aimDetected, "aim not found at \(quarterTurns * 90)°")
        let s = try #require(res.shots.max(by: { $0.offsetInches.magnitude < $1.offsetInches.magnitude }))
        #expect(abs(s.offsetInches.x - 1.5) < 0.2, "dx \(s.offsetInches.x) at \(quarterTurns * 90)°")
        #expect(abs(s.offsetInches.y - 1.0) < 0.2, "dy \(s.offsetInches.y) at \(quarterTurns * 90)°")
    }

    @Test("orderDots sorts a shuffled 2×5 grid into reading order")
    func orderShuffled() {
        var grid: [CGPoint] = []
        for r in 0..<2 { for c in 0..<5 { grid.append(CGPoint(x: 100 + c * 150, y: 300 + r * 400)) } }
        let shuffled = [grid[7], grid[2], grid[9], grid[0], grid[5], grid[4], grid[1], grid[8], grid[3], grid[6]]
        #expect(ShotDetector.orderDots(shuffled, rows: 2, cols: 5) == grid)
    }

    @Test("orderDots tolerates a slightly skewed sheet (rows not perfectly level)")
    func orderSkewed() {
        // Each row drifts down 8 px per column (a small rotation), rows 400 px apart.
        var grid: [CGPoint] = []
        for r in 0..<2 { for c in 0..<3 { grid.append(CGPoint(x: 100 + c * 200, y: 300 + r * 400 + c * 8)) } }
        #expect(ShotDetector.orderDots(grid.reversed(), rows: 2, cols: 3) == grid)
    }

    @Test("orderDots falls back to row-major sort when the count doesn't match the layout")
    func orderFallback() {
        let pts = [CGPoint(x: 5, y: 2), CGPoint(x: 1, y: 2), CGPoint(x: 9, y: 1)]
        #expect(ShotDetector.orderDots(pts, rows: 2, cols: 5) == [CGPoint(x: 9, y: 1), CGPoint(x: 1, y: 2), CGPoint(x: 5, y: 2)])
        #expect(ShotDetector.orderDots([], rows: 2, cols: 5).isEmpty)
    }

    @Test("A generated 2×3 ladder is detected with all six dots in reading order")
    func sixDotLadder() throws {
        let spec = TargetSpec(serial: UUID().uuidString, paperSize: .letter, ladderRows: 2, ladderCols: 3)
        let token = try TargetSerial.encode(spec)
        let img = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: 200, token: token)
        let det = ShotDetector.detectLadder(in: img)
        #expect(det.dotPixels.count == 6)
        if det.dotPixels.count == 6 {
            let d = det.dotPixels
            #expect(d[0].x < d[1].x && d[1].x < d[2].x)
            #expect(d[0].y < d[3].y)
        }
        #expect(det.holePixels.isEmpty)
    }
}
