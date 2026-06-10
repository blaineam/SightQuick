import Testing
import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import CryptoKit
@testable import SightKit

// MARK: - Vendor signing & anti-abuse

@Suite("Vendor & abuse")
struct VendorTests {
    @Test("Vendor target signs and verifies (Ed25519)")
    func roundTrip() throws {
        let priv = Curve25519.Signing.PrivateKey()
        let spec = TargetSpec(serial: UUID().uuidString, paperSize: .letter,
                              origin: .vendor, vendorID: "RidgeRange", packID: "P1")
        let token = try TargetSerial.vendorEncode(spec, privateKey: priv)
        #expect(token.hasPrefix("SQV2."))
        let decoded = try TargetSerial.decode(token, vendorPublicKey: priv.publicKey)
        #expect(decoded.origin == .vendor)
        #expect(decoded.vendorID == "RidgeRange")
    }

    @Test("Tampered vendor token is rejected")
    func tamper() throws {
        let priv = Curve25519.Signing.PrivateKey()
        var token = try TargetSerial.vendorEncode(
            TargetSpec(serial: "s", paperSize: .letter, origin: .vendor), privateKey: priv)
        token.removeLast()
        #expect(throws: (any Error).self) { try TargetSerial.decode(token, vendorPublicKey: priv.publicKey) }
    }

    @Test("Vendor token signed by the wrong key fails")
    func wrongKey() throws {
        let priv = Curve25519.Signing.PrivateKey()
        let other = Curve25519.Signing.PrivateKey()
        let token = try TargetSerial.vendorEncode(
            TargetSpec(serial: "s", paperSize: .letter, origin: .vendor), privateKey: priv)
        #expect(throws: (any Error).self) { try TargetSerial.decode(token, vendorPublicKey: other.publicKey) }
    }

    @Test("Consumer HMAC tokens still decode")
    func consumer() throws {
        let token = try TargetSerial.encode(TargetSpec.mint(paperSize: .letter))
        #expect(!token.hasPrefix("SQV1."))
        #expect(try TargetSerial.decode(token).origin == .consumer)
    }

    @Test("Pack PDF has one page per target")
    func pack() throws {
        let priv = Curve25519.Signing.PrivateKey()
        var specs: [TargetSpec] = []
        var tokens: [String] = []
        for _ in 0..<3 {
            let s = TargetSpec(serial: UUID().uuidString, paperSize: .letter, origin: .vendor)
            specs.append(s)
            tokens.append(try TargetSerial.vendorEncode(s, privateKey: priv))
        }
        let pdf = try TargetGenerator.makePackPDF(specs: specs, tokens: tokens)
        let provider = try #require(CGDataProvider(data: pdf as CFData))
        let doc = try #require(CGPDFDocument(provider))
        #expect(doc.numberOfPages == 3)
    }

    @Test("Bundled vendor sample verifies against the embedded public key")
    func bundledSampleVerifies() throws {
        let url = try #require(Bundle.module.url(forResource: "vendor-sample", withExtension: "png", subdirectory: "Fixtures"))
        let src = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
        let token = try #require(ShotDetector.readQRToken(in: image))
        #expect(token.hasPrefix("SQV2."))
        // No override key → uses the embedded VendorKeys.publicKey.
        let spec = try TargetSerial.decode(token)
        #expect(spec.origin == .vendor)
    }

    @Test("Forgery lockout escalates and caps at 30 days")
    func lockout() {
        #expect(LockoutPolicy.cooldown(forgeryCount: 1) == 0)
        #expect(LockoutPolicy.cooldown(forgeryCount: 2) == 3_600)
        #expect(LockoutPolicy.cooldown(forgeryCount: 3) == 21_600)
        #expect(LockoutPolicy.cooldown(forgeryCount: 4) == 86_400)
        #expect(LockoutPolicy.cooldown(forgeryCount: 5) == 345_600)
        #expect(LockoutPolicy.cooldown(forgeryCount: 100) == 2_592_000)
    }
}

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
        let adj = Adjustment(kind: .clicks, clicks: Vec2(16, 14), impact: .zero, system: .imperial)
        #expect(adj.windageLabel == "Left")
        #expect(adj.horizontalClicks == 16)
        #expect(adj.elevationLabel == "Down")
        #expect(adj.verticalClicks == 14)
    }

    @Test("Calibrated adjustment: G1 (16,14), G2 (-5,3) → Right 4, Down 4")
    func calibrated() {
        let final = ScopeMath.calibratedClicks(g1: Vec2(16, 14), g2: Vec2(-5, 3))
        // PDF result ≈ (-3.81, 3.82)
        #expect(abs(final.x - (-3.81)) < 0.05)
        #expect(abs(final.y - 3.82) < 0.05)
        let adj = Adjustment(kind: .clicks, clicks: final, impact: .zero, system: .imperial)
        #expect(adj.windageLabel == "Right")
        #expect(adj.horizontalClicks == 4)
        #expect(adj.elevationLabel == "Down")
        #expect(adj.verticalClicks == 4)
    }
}

// MARK: - Units, disciplines, optics

@Suite("Units & disciplines")
struct UnitsTests {

    @Test("¼-MOA at 100 yd ≈ 0.262 in/click")
    func moa() {
        let p = Profile(name: "T", discipline: .rifle, clickUnit: .moa, clickValue: 0.25,
                        distanceValue: 100, distanceUnit: .yards)
        #expect(abs(p.inchesPerClick - 0.2618) < 0.001)
        // A 1.309" offset ≈ 5 clicks.
        let g = ShotGroup(shots: [Shot(offsetInches: Vec2(1.309, 0))])
        #expect(abs(g.centroidClicks(profile: p).x - 5) < 0.05)
    }

    @Test("0.1-MIL at 100 yd ≈ 0.36 in/click")
    func mil() {
        let p = Profile(name: "T", discipline: .rifle, clickUnit: .mil, clickValue: 0.1,
                        distanceValue: 100, distanceUnit: .yards)
        #expect(abs(p.inchesPerClick - 0.36) < 0.005)
    }

    @Test("0.1-MIL at 100 m ≈ 1 cm/click")
    func milMetric() {
        let p = Profile(name: "T", discipline: .rifle, clickUnit: .mil, clickValue: 0.1,
                        distanceValue: 100, distanceUnit: .meters)
        #expect(abs(p.inchesPerClick * 2.54 - 1.0) < 0.02) // ≈ 1 cm
    }

    @Test("Pistol red-dot at 10 yd scales down")
    func closeRange() {
        let p = Profile(name: "RDS", discipline: .pistol, clickUnit: .moa, clickValue: 1.0,
                        distanceValue: 10, distanceUnit: .yards)
        // 1 MOA @ 10 yd ≈ 0.105"
        #expect(abs(p.inchesPerClick - 0.1047) < 0.002)
    }

    @Test("Archery returns a sight-move toward the impact")
    func archery() {
        let p = Profile(name: "Bow", discipline: .archery, distanceValue: 20, distanceUnit: .yards)
        // Group hit right and low → move sight right and down ("chase the arrow").
        let g = ShotGroup(shots: [Shot(offsetInches: Vec2(2.0, -1.5))])
        let adj = ScopeSolver.adjustment(group: g, profile: p, system: .imperial)
        #expect(adj.kind == .sightMove)
        #expect(adj.moveHorizontalLabel == "Right")
        #expect(adj.moveVerticalLabel == "Down")
        #expect(adj.horizontalMoveText == "2.00 in")
    }

    @Test("Group size: extreme spread, mean radius, and angular size")
    func groupSize() {
        let g = ShotGroup(shots: [
            Shot(offsetInches: Vec2(0, 0)),
            Shot(offsetInches: Vec2(1, 0)),
            Shot(offsetInches: Vec2(0.5, 0.5)),
        ])
        #expect(abs(g.extremeSpreadInches - 1.0) < 1e-9) // (0,0)→(1,0)
        #expect(g.meanRadiusInches > 0 && g.meanRadiusInches < g.extremeSpreadInches)
        let p = Profile.default // ¼ MOA @ 100 yd → 1 MOA ≈ 1.047"
        #expect(abs(p.angularSize(inches: 1.047) - 1.0) < 0.01)
        #expect(p.angularUnitName == "MOA")
    }

    @Test("Grid units size squares by angle (MOA/MIL) or length")
    func gridUnits() {
        // 100 yd = 3600 inches.
        #expect(GridUnit.none.spacingInches(distanceInches: 3600) == 0)
        #expect(GridUnit.none.label(distanceText: "100 yd") == "No grid")
        #expect(abs(GridUnit.inches.spacingInches(distanceInches: 3600) - 0.25) < 1e-9)
        #expect(abs(GridUnit.moa(1).spacingInches(distanceInches: 3600) - 1.047) < 0.002)
        #expect(abs(GridUnit.mil(1).spacingInches(distanceInches: 3600) - 3.6) < 0.01)
        #expect(GridUnit.moa(0.5).label(distanceText: "100 yd") == "0.5 MOA grid · 100 yd")
        #expect(GridUnit.mil(1).menuName == "1 mil")
    }

    @Test("Rifle click adjustment is the reverse of the impact")
    func rifleReverse() {
        let p = Profile.default // ¼ MOA @ 100 yd
        let g = ShotGroup(shots: [Shot(offsetInches: Vec2(2.618, 1.309))]) // right & high
        let adj = ScopeSolver.adjustment(group: g, profile: p, system: .imperial)
        #expect(adj.kind == .clicks)
        #expect(adj.windageLabel == "Left")   // impact right → dial left
        #expect(adj.elevationLabel == "Down") // impact high → dial down
    }
}

// MARK: - Load-development ladder

@Suite("Ladder")
struct LadderTests {
    @Test("Ladder spec yields a reading-order dot grid")
    func dots() {
        let s = TargetSpec(serial: "s", paperSize: .letter, ladderRows: 2, ladderCols: 5)
        #expect(s.isLadder)
        #expect(s.dotsInches.count == 10)
        let d = s.dotsInches
        #expect(d.first!.x < d.last!.x)  // left → right
        #expect(d.first!.y < d.last!.y)  // top → bottom
    }

    @Test("A single target has exactly one dot")
    func single() {
        #expect(TargetSpec.mint(paperSize: .letter).dotsInches.count == 1)
    }

    @Test("Clustering assigns each hole to the nearest dot, dropping far strays")
    func cluster() {
        let dots = [Vec2(0, 0), Vec2(10, 0)]
        let holes = [Vec2(0.2, 0.1), Vec2(9.8, -0.2), Vec2(0, -0.3), Vec2(50, 50)]
        let a = LadderAnalyzer.assign(holes: holes, dots: dots, maxDist: 3)
        #expect(a[0] == 0)
        #expect(a[1] == 1)
        #expect(a[2] == 0)
        #expect(a[3] == nil) // far stray dropped
    }

    @Test("Ladder spec QR round-trips rows/cols")
    func roundTrip() throws {
        let s = TargetSpec(serial: UUID().uuidString, paperSize: .letter, ladderRows: 2, ladderCols: 3)
        let decoded = try TargetSerial.decode(TargetSerial.encode(s))
        #expect(decoded.ladderRows == 2)
        #expect(decoded.ladderCols == 3)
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
        let img = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: 300)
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

    @Test("Ladder detection finds all dots and clusters shots onto fired dots")
    func ladderSample() throws {
        // The fixture is a 2×5 ladder with 3-shot groups on dots 1, 3, 6, 8.
        let det = ShotDetector.detectLadder(in: try fixture("ladder-sample"))
        #expect(det.dotPixels.count == 10)
        #expect(det.holePixels.count >= 10) // ~12 holes (4 groups × 3)

        // Cluster each hole to its nearest dot and count per dot (inches space).
        let ppi = det.pixelsPerInch
        let dotsIn = det.dotPixels.map { Vec2(Double($0.x) / ppi, Double($0.y) / ppi) }
        let holesIn = det.holePixels.map { Vec2(Double($0.x) / ppi, Double($0.y) / ppi) }
        let assigned = LadderAnalyzer.assign(holes: holesIn, dots: dotsIn, maxDist: 3)
        let fired = Set(assigned.compactMap { $0 })
        #expect(fired == Set([0, 2, 5, 7]))
    }

    @Test("Border auto-rectify: flattens off the page border, upright + inner-page scale")
    func fiducialAutoUpright() throws {
        let spec = TargetSpec.mint(paperSize: .letter)
        let img = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: 200)
        let (rect, widthIn, markers) = ShotDetector.correctedRectified(img, spec: spec, paper: .letter, margin: spec.marginInches)
        #expect(markers, "expected the page border to be detected")
        // The refined crop spans the inside of the border ink: paper − 2·margin
        // − the stroke width (the line-scan trims the ink itself).
        let innerInk = spec.paperSize.sizeInches.width - 2 * spec.marginInches - 0.06 * spec.cosmeticScale
        #expect(abs(widthIn - Double(innerInk)) < 0.05, "widthIn \(widthIn) want \(innerInk)")
        // Orientation: the QR must land in the BOTTOM-LEFT (left half, lower half).
        let box = try #require(ShotDetector.detectQRBox(in: rect, bufWidth: rect.width, bufHeight: rect.height))
        #expect(box.midX < Double(rect.width) / 2, "QR x \(box.midX) of \(rect.width)")
        #expect(box.midY > Double(rect.height) / 2, "QR y \(box.midY) of \(rect.height)")
    }

    @Test("Manual corner warp keeps an upright target upright (QR bottom-left)")
    func manualWarpUpright() throws {
        let spec = TargetSpec.mint(paperSize: .letter)
        let img = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: 200)
        let pageW = spec.paperSize.sizeInches.width, pageH = spec.paperSize.sizeInches.height
        let m = spec.marginInches
        // Border corners in normalized top-left coords: TL, TR, BR, BL.
        let corners = [
            CGPoint(x: m / pageW, y: m / pageH),
            CGPoint(x: (pageW - m) / pageW, y: m / pageH),
            CGPoint(x: (pageW - m) / pageW, y: (pageH - m) / pageH),
            CGPoint(x: m / pageW, y: (pageH - m) / pageH),
        ]
        let warped = try #require(ShotDetector.flattenToCorners(img, corners: corners))
        let box = try #require(ShotDetector.detectQRBox(in: warped, bufWidth: warped.width, bufHeight: warped.height))
        // Upright ⇒ QR sits in the bottom-left: left half, lower half.
        #expect(box.midX < Double(warped.width) / 2, "QR x \(box.midX) of \(warped.width)")
        #expect(box.midY > Double(warped.height) / 2, "QR y \(box.midY) of \(warped.height)")
    }

    @Test("Corner-fiducial homography flattens a perspective-warped target, aim centered")
    func fiducialPerspective() throws {
        let spec = TargetSpec.mint(paperSize: .letter)
        let flat = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: 150)
        // Warp it like an angled phone photo (top edge pushed in / keystoned).
        let ci = CIImage(cgImage: flat)
        let e = ci.extent
        let f = try #require(CIFilter(name: "CIPerspectiveTransform"))
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(CIVector(x: e.minX + 0.12 * e.width, y: e.maxY - 0.05 * e.height), forKey: "inputTopLeft")
        f.setValue(CIVector(x: e.maxX - 0.12 * e.width, y: e.maxY), forKey: "inputTopRight")
        f.setValue(CIVector(x: e.maxX, y: e.minY), forKey: "inputBottomRight")
        f.setValue(CIVector(x: e.minX, y: e.minY + 0.03 * e.height), forKey: "inputBottomLeft")
        let out = try #require(f.outputImage)
        let warped = try #require(CIContext().createCGImage(out, from: out.extent))

        let r = ShotDetector.detect(in: warped)
        #expect(r.aimDetected)
        // The aim dot should land near the center of the flattened image
        // (fiducial-to-fiducial span), regardless of the warp.
        let fx = r.aimPixel.x / r.imageSize.width
        let fy = r.aimPixel.y / r.imageSize.height
        #expect(abs(fx - 0.5) < 0.12, "aim x frac \(fx)")
        #expect(abs(fy - 0.5) < 0.12, "aim y frac \(fy)")
    }

    /// Renders an upright letter target with one dark hole at a known offset
    /// (inches) from the centered aim, optionally padded with a background to
    /// simulate a phone photo of the sheet lying on a table.
    private func targetWithHole(dxIn: Double, dyUpIn: Double, ppi: Double = 200, pad: Int = 0) throws -> CGImage {
        let spec = TargetSpec.mint(paperSize: .letter)
        let base = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: ppi)
        let W = base.width + pad * 2, H = base.height + pad * 2
        let ctx = try #require(CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 0.55, green: 0.55, blue: 0.58, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.draw(base, in: CGRect(x: pad, y: pad, width: base.width, height: base.height))
        let aim = spec.aimPointInches
        let px = Double(pad) + (Double(aim.x) + dxIn) * ppi
        let pyTop = Double(pad) + (Double(aim.y) - dyUpIn) * ppi
        let r = 0.09 * ppi
        ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: px - r, y: Double(H) - pyTop - r, width: 2 * r, height: 2 * r))
        return try #require(ctx.makeImage())
    }

    @Test("Detection is upright, correctly signed, and crop-invariant in scale")
    func uprightSignedScale() throws {
        // A hole 1.5\" right and 1.0\" UP from the aim must come back with the
        // right sign (up = +y) and the right magnitude — independent of how much
        // background surrounds the sheet (the scale comes from the aim dot, not
        // the crop). Regression guard for the vertical-flip + crop-scale bugs.
        for pad in [0, 220] {
            let res = ShotDetector.detect(in: try targetWithHole(dxIn: 1.5, dyUpIn: 1.0, pad: pad))
            #expect(res.aimDetected)
            // Orientation: rectified output has the QR in the bottom-left.
            let ri = try #require(res.rectifiedImage)
            let qr = try #require(ShotDetector.detectQRBox(in: ri, bufWidth: ri.width, bufHeight: ri.height))
            #expect(qr.midX < Double(ri.width) / 2 && qr.midY > Double(ri.height) / 2, "QR not bottom-left (pad \(pad))")
            // Sign + scale of the hole.
            let s = try #require(res.shots.max(by: { $0.offsetInches.magnitude < $1.offsetInches.magnitude }))
            #expect(abs(s.offsetInches.x - 1.5) < 0.18, "dx \(s.offsetInches.x) (pad \(pad))")
            #expect(abs(s.offsetInches.y - 1.0) < 0.18, "dy \(s.offsetInches.y) (pad \(pad))")
        }
    }

    @Test("Scale survives the aim dot being shot through (anchor redundancy)")
    func shotOutDotScale() throws {
        // People shoot AT the orange dot, so the dot is the most likely anchor to
        // be destroyed. With holes punched through it, the consensus (border span,
        // corner markers, QR) must still place a reference hole at +2.0\"/+1.5\".
        let ppi = 200.0
        let spec = TargetSpec.mint(paperSize: .letter)
        let base = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: ppi)
        let w = base.width, h = base.height
        let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
        let aim = spec.aimPointInches
        func hole(_ dxIn: Double, _ dyUpIn: Double) {
            let px = (Double(aim.x) + dxIn) * ppi
            let pyTop = (Double(aim.y) - dyUpIn) * ppi
            let r = 0.09 * ppi
            ctx.fillEllipse(in: CGRect(x: px - r, y: Double(h) - pyTop - r, width: 2 * r, height: 2 * r))
        }
        // Three holes chew up the aim dot itself…
        hole(0.10, 0.08); hole(-0.12, 0.02); hole(0.0, -0.11)
        // …plus a reference hole at a known offset.
        hole(2.0, 1.5)
        let img = try #require(ctx.makeImage())

        let res = ShotDetector.detect(in: img)
        let far = try #require(res.shots.max(by: { $0.offsetInches.magnitude < $1.offsetInches.magnitude }))
        #expect(abs(far.offsetInches.x - 2.0) < 0.2, "dx \(far.offsetInches.x)")
        #expect(abs(far.offsetInches.y - 1.5) < 0.2, "dy \(far.offsetInches.y)")
    }
}
