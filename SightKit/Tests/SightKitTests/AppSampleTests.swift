import Testing
import Foundation
import ImageIO
@testable import SightKit

/// The app's "Try a Sample" images (SightQuick/Resources) are separate files
/// from the SightKit fixtures. If one is regenerated with the wrong key or a
/// layout the detector can't read, the demo flow breaks — check them here,
/// where Vision barcode reading works (it doesn't in the iOS 27 simulator).
@Suite("App bundled samples")
struct AppSampleTests {
    private func appResource(_ name: String) throws -> CGImage {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()      // SightKitTests
            .deletingLastPathComponent()      // Tests
            .deletingLastPathComponent()      // SightKit
            .deletingLastPathComponent()      // repo root
            .appendingPathComponent("SightQuick/Resources/\(name).png")
        let src = try #require(CGImageSourceCreateWithURL(url as CFURL, nil), "missing \(url.path)")
        return try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
    }

    @Test("Range-target sample is a vendor token signed by the embedded key")
    func vendorSample() throws {
        let token = try #require(ShotDetector.readQRToken(in: try appResource("vendor-sample")))
        let spec = try TargetSerial.decode(token)
        #expect(spec.origin == .vendor)
        #expect(spec.vendorID == "DemoRange")
    }

    @Test("Zeroing sample detects a group and yields a real click adjustment")
    func zeroingSample() throws {
        let res = ShotDetector.detect(in: try appResource("sample-target"))
        #expect(res.spec?.origin == .consumer)
        #expect(res.aimDetected)
        #expect(res.shots.count >= 3)
        let adj = ScopeSolver.adjustment(group: ShotGroup(shots: res.shots), profile: .default, system: .imperial)
        #expect(adj.kind == .clicks)
    }

    @Test("Ladder sample finds every dot and some fired dots")
    func ladderSample() throws {
        let det = ShotDetector.detectLadder(in: try appResource("sample-ladder"))
        let spec = try #require(det.spec)
        #expect(spec.isLadder)
        #expect(det.dotPixels.count == spec.ladderRows * spec.ladderCols)
        #expect(!det.holePixels.isEmpty)
    }
}
