import Testing
import Foundation
import CoreGraphics
import ImageIO
import CryptoKit
@testable import SightKit

/// Behavioural tests of the built `sqvendor` binary (SwiftPM builds every
/// product before `swift test`, so it sits next to the test bundle).
///
/// SAFETY: every invocation passes a throwaway key via SIGHTQUICK_VENDOR_KEY,
/// which `sqvendor` reads before the key file. `genkey` is deliberately NOT
/// exercised: it writes to NSHomeDirectory()/.sightquick/vendor_key, and
/// NSHomeDirectory() ignores $HOME on macOS — running it here would overwrite
/// the real vendor signing key.
@Suite("sqvendor CLI", .serialized)
struct SqvendorCLITests {

    struct Run { let status: Int32; let stdout: String; let stderr: String }

    private func binary() throws -> URL {
        // The products dir (.build/<config>/) holds the executables. Depending on
        // the build backend, Bundle.module is either a sibling of them or nested
        // inside SightKitTests.xctest/Contents/Resources — walk up to find it.
        var dir = Bundle.module.bundleURL.deletingLastPathComponent()
        for _ in 0..<5 {
            let url = dir.appendingPathComponent("sqvendor")
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
            dir = dir.deletingLastPathComponent()
        }
        Issue.record("sqvendor not built near \(Bundle.module.bundleURL.path)")
        throw CocoaError(.fileNoSuchFile)
    }

    private func run(_ args: [String], key: Curve25519.Signing.PrivateKey?, cwd: URL) throws -> Run {
        let p = Process()
        p.executableURL = try binary()
        p.arguments = args
        p.currentDirectoryURL = cwd
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = cwd.path
        if let key {
            env["SIGHTQUICK_VENDOR_KEY"] = key.rawRepresentation.base64EncodedString()
        } else {
            env.removeValue(forKey: "SIGHTQUICK_VENDOR_KEY")
        }
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        try p.run()
        let o = out.fileHandleForReading.readDataToEndOfFile()
        let e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return Run(status: p.terminationStatus,
                   stdout: String(decoding: o, as: UTF8.self),
                   stderr: String(decoding: e, as: UTF8.self))
    }

    private func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("sqvendor-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func pdf(_ url: URL) throws -> CGPDFDocument {
        try #require(CGPDFDocument(url as CFURL))
    }

    private func png(_ url: URL) throws -> CGImage {
        let src = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
    }

    @Test("pack mints N signed pages + a manifest whose serials match the QR tokens")
    func pack() throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let key = Curve25519.Signing.PrivateKey()
        let r = try run(["pack", "--vendor", "RidgeRange", "--count", "3", "--paper", "a4",
                         "--system", "metric", "--out", "pack.pdf"], key: key, cwd: dir)
        #expect(r.status == 0, "stderr: \(r.stderr)")
        #expect(r.stdout.contains("Minted 3 target(s) for vendor 'RidgeRange'"))

        let doc = try pdf(dir.appendingPathComponent("pack.pdf"))
        #expect(doc.numberOfPages == 3)
        let box = try #require(doc.page(at: 1)).getBoxRect(.mediaBox)
        #expect(abs(box.width - PaperSize.a4.sizePoints.width) < 0.5)

        let manifest = try String(contentsOf: dir.appendingPathComponent("pack.serials.txt"), encoding: .utf8)
        let serials = manifest.split(separator: "\n").map(String.init)
        #expect(serials.count == 3)
        #expect(Set(serials).count == 3)
        #expect(serials.allSatisfy { UUID(uuidString: $0) != nil })

        // Each printed page's QR is a vendor token signed by OUR key, carrying
        // the vendor ID and the manifest serial for that page.
        for i in 1...3 {
            let page = try #require(doc.page(at: i))
            let token = try #require(ShotDetector.readQRToken(in: try rasterize(page)), "no QR on page \(i)")
            let spec = try TargetSerial.decode(token, vendorPublicKey: key.publicKey)
            #expect(spec.origin == .vendor)
            #expect(spec.vendorID == "RidgeRange")
            #expect(spec.system == .metric)
            #expect(spec.paperSize == .a4)
            #expect(spec.serial == serials[i - 1])
        }
    }

    private func rasterize(_ page: CGPDFPage, ppi: CGFloat = 200) throws -> CGImage {
        let box = page.getBoxRect(.mediaBox)
        let s = ppi / 72
        let w = Int(box.width * s), h = Int(box.height * s)
        let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: s, y: s)
        ctx.drawPDFPage(page)
        return try #require(ctx.makeImage())
    }

    @Test("samplepng renders a vendor target whose QR verifies against the signing key only")
    func samplePNG() throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let key = Curve25519.Signing.PrivateKey()
        let r = try run(["samplepng", "--out", "s.png"], key: key, cwd: dir)
        #expect(r.status == 0, "stderr: \(r.stderr)")
        let token = try #require(ShotDetector.readQRToken(in: try png(dir.appendingPathComponent("s.png"))))
        let spec = try TargetSerial.decode(token, vendorPublicKey: key.publicKey)
        #expect(spec.origin == .vendor)
        #expect(spec.vendorID == "DemoRange")
        #expect(throws: SerialError.badSignature) {
            try TargetSerial.decode(token, vendorPublicKey: Curve25519.Signing.PrivateKey().publicKey)
        }
    }

    @Test("targetsample renders a consumer target with a 4-shot group up and right of the aim")
    func targetSample() throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let r = try run(["targetsample", "--out", "t.png"], key: nil, cwd: dir)
        #expect(r.status == 0, "stderr: \(r.stderr)")
        let res = ShotDetector.detect(in: try png(dir.appendingPathComponent("t.png")))
        #expect(res.spec?.origin == .consumer)
        #expect(res.aimDetected)
        #expect(res.shots.count == 4)
        let c = ShotGroup(shots: res.shots).centroidInches(discardOutlier: false)
        // Group is drawn ~0.8" right and ~1.1" up of the aim (mean of offsets ≈ +0.0/−0.0).
        #expect(abs(c.x - 0.8) < 0.2, "cx \(c.x)")
        #expect(abs(c.y - 1.1) < 0.2, "cy \(c.y)")
    }

    @Test("laddersample renders a ladder with holes on dots 0, 2, 5, 7")
    func ladderSample() throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let r = try run(["laddersample", "--out", "l.png"], key: nil, cwd: dir)
        #expect(r.status == 0, "stderr: \(r.stderr)")
        let det = ShotDetector.detectLadder(in: try png(dir.appendingPathComponent("l.png")))
        #expect(det.dotPixels.count == 10)
        let ppi = det.pixelsPerInch
        let dots = det.dotPixels.map { Vec2(Double($0.x) / ppi, Double($0.y) / ppi) }
        let holes = det.holePixels.map { Vec2(Double($0.x) / ppi, Double($0.y) / ppi) }
        #expect(Set(LadderAnalyzer.assign(holes: holes, dots: dots, maxDist: 3).compactMap { $0 }) == [0, 2, 5, 7])
    }

    @Test("pack validates its arguments and exits non-zero without writing")
    func packValidation() throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let key = Curve25519.Signing.PrivateKey()
        let noVendor = try run(["pack", "--count", "2"], key: key, cwd: dir)
        #expect(noVendor.status != 0)
        #expect(noVendor.stderr.contains("--vendor"))
        let badCount = try run(["pack", "--vendor", "V", "--count", "0"], key: key, cwd: dir)
        #expect(badCount.status != 0)
        #expect(badCount.stderr.contains("--count"))
        let badPaper = try run(["pack", "--vendor", "V", "--count", "1", "--paper", "legal"], key: key, cwd: dir)
        #expect(badPaper.status != 0)
        #expect(badPaper.stderr.contains("--paper"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
    }

    @Test("Unknown commands fail with usage; help succeeds")
    func usage() throws {
        let dir = try tempDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let bad = try run(["frobnicate"], key: nil, cwd: dir)
        #expect(bad.status != 0)
        #expect(bad.stderr.contains("Unknown command 'frobnicate'"))
        let help = try run(["help"], key: nil, cwd: dir)
        #expect(help.status == 0)
        #expect(help.stdout.contains("pack --vendor"))
    }
}
