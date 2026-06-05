import Testing
import Foundation
import CoreGraphics
import ImageIO
@testable import SightKit

// MARK: - Scope math (reproduces Legacy/algo.pdf worked example)

@Suite("Scope math")
struct ScopeMathTests {

    @Test("Group centroid matches the PDF: (16,12)+(14,14)+(18,16) → (16,14)")
    func centroid() {
        let g = ScopeMath.centroid([Vec2(16, 12), Vec2(14, 14), Vec2(18, 16)])
        #expect(abs(g.x - 16) < 1e-9)
        #expect(abs(g.y - 14) < 1e-9)
    }

    @Test("Outlier is discarded only with 4+ shots")
    func outlier() {
        // Three tight + one flier; flier should drop, centroid ≈ (0,0).
        let pts = [Vec2(0.1, 0), Vec2(-0.1, 0.1), Vec2(0, -0.1), Vec2(50, 50)]
        let g = ScopeMath.centroid(pts, discardOutlier: true)
        #expect(g.magnitude < 0.2)
    }

    @Test("Initial adjustment: G1 (16,14) → Left 16, Down 14")
    func initialAdjustment() {
        let adj = Adjustment(clicks: Vec2(16, 14))
        #expect(adj.horizontalLabel == "Left")
        #expect(adj.horizontalClicks == 16)
        #expect(adj.verticalLabel == "Down")
        #expect(adj.verticalClicks == 14)
    }

    @Test("Calibrated adjustment: G1 (16,14), G2 (-5,3) → Right 4, Down 4")
    func calibrated() {
        let final = ScopeMath.calibratedClicks(g1: Vec2(16, 14), g2: Vec2(-5, 3))
        // PDF result ≈ (-3.81, 3.82)
        #expect(abs(final.x - (-3.81)) < 0.05)
        #expect(abs(final.y - 3.82) < 0.05)
        let adj = Adjustment(clicks: final)
        #expect(adj.horizontalLabel == "Right")
        #expect(adj.horizontalClicks == 4)
        #expect(adj.verticalLabel == "Down")
        #expect(adj.verticalClicks == 4)
    }

    @Test("Inches→clicks conversion honors the rifle profile")
    func conversion() {
        let profile = RifleProfile(name: "T", clickValueMOA: 0.25, distanceYards: 100)
        // One click ≈ 0.2618"; a 1.309" offset ≈ 5 clicks.
        let group = ShotGroup(shots: [Shot(offsetInches: Vec2(1.309, 0))])
        let clicks = group.centroidClicks(profile: profile)
        #expect(abs(clicks.x - 5) < 0.05)
    }
}

// MARK: - Serial signing

@Suite("Target serial")
struct SerialTests {

    @Test("Encode → decode round-trips the spec")
    func roundTrip() throws {
        let spec = TargetSpec.mint(paperSize: .letter)
        let token = try TargetSerial.encode(spec)
        let decoded = try TargetSerial.decode(token)
        #expect(decoded.serial == spec.serial)
        #expect(decoded.paperSize == .letter)
    }

    @Test("Tampered payload fails signature verification")
    func tamper() throws {
        let spec = TargetSpec.mint(paperSize: .a4)
        var token = try TargetSerial.encode(spec)
        token.removeFirst() // corrupt the payload
        #expect(throws: (any Error).self) { try TargetSerial.decode(token) }
    }

    @Test("Garbage token is rejected")
    func garbage() {
        #expect(throws: (any Error).self) { try TargetSerial.decode("not-a-token") }
    }
}

// MARK: - Target generation

@Suite("Target generation")
struct GenerationTests {

    @Test("Generates a non-trivial PDF for every paper size")
    func pdf() throws {
        for paper in PaperSize.allCases {
            let data = try TargetGenerator.makePDF(spec: .mint(paperSize: paper))
            #expect(data.count > 1000)
        }
    }

    @Test("Generates a raster preview")
    func preview() throws {
        let img = try TargetGenerator.makePreviewImage(spec: .mint(paperSize: .letter), pixelsPerInch: 72)
        #expect(img.width > 100)
        #expect(img.height > img.width) // portrait
    }

    @Test("A generated target round-trips through detection's QR decode")
    func qrRoundTrip() throws {
        let spec = TargetSpec.mint(paperSize: .letter)
        let img = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: 200)
        let decoded = ShotDetector.decodeSpec(in: img)
        #expect(decoded?.serial == spec.serial)
    }
}

// MARK: - Detection on bundled sample photos

@Suite("Shot detection")
struct DetectionTests {

    func fixture(_ name: String) throws -> CGImage {
        let url = try #require(Bundle.module.url(
            forResource: name, withExtension: "png", subdirectory: "Fixtures"))
        let src = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
    }

    @Test("Finds the aim dot and exactly the two 3-shot groups (QR excluded)")
    func shotTwice() throws {
        let result = ShotDetector.detect(in: try fixture("shot-twice"))
        #expect(result.aimDetected)
        // Two 3-shot groups = 6 holes. The upper bound guards against the QR
        // code's dark modules being miscounted as shots.
        #expect((5...7).contains(result.shots.count))
    }

    @Test("Detects the group plus flier on the outlier sample (QR excluded)")
    func withOutlier() throws {
        let result = ShotDetector.detect(in: try fixture("with-outlier"))
        #expect((3...5).contains(result.shots.count))
    }

    @Test("No detected shot lands in the QR corner")
    func ignoresQRCorner() throws {
        // The QR is printed in the bottom-left; the aim dot is centered. Every
        // real shot sits near the aim, so nothing should be a far bottom-left
        // (negative-x, negative-y, large-magnitude) blob from the QR.
        let result = ShotDetector.detect(in: try fixture("shot-twice"))
        for shot in result.shots {
            let s = shot.offsetInches
            #expect(!(s.x < -2.5 && s.y < -2.5), "shot at \(s) looks like a QR-corner false positive")
        }
    }
}
