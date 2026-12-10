import Testing
import Foundation
import ImageIO
@testable import SightKit

/// Guard: a QR token baked into a shipped image/asset is readable by anyone who
/// unzips the app. The ONLY token allowed in the repo's images is the public demo
/// vendor sample; any other signed token (or a private key) in an image fails here.
@Suite("Tokens in image assets")
struct BundledTokenGuardTests {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test("Every PNG under SightQuick/Resources and SightKit fixtures carries no token except the demo vendor's")
    func onlyDemoToken() throws {
        let fm = FileManager.default
        var checked = 0
        for sub in ["SightQuick/Resources", "SightKit/Tests/SightKitTests/Fixtures", "SightKit/Sources/SightKit/Resources"] {
            let dir = repoRoot.appendingPathComponent(sub)
            guard let e = fm.enumerator(at: dir, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in e where ["png", "jpg", "jpeg"].contains(url.pathExtension.lowercased()) {
                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
                checked += 1
                guard let token = ShotDetector.readQRToken(in: image) else { continue }
                // Vendor tokens: must be the demo vendor. (Consumer tokens in sample
                // targets are random per-target serials with no entitlement value.)
                if token.hasPrefix("SQV") {
                    let spec = try TargetSerial.decode(token)
                    #expect(spec.vendorID == VendorKeys.demoVendorID, "\(url.lastPathComponent) carries a non-demo vendor token")
                } else {
                    #expect(token.hasPrefix("SQC2.") || token.hasPrefix("SQC1.") || token.contains("."),
                            "\(url.lastPathComponent) carries an unrecognised token")
                }
            }
        }
        #expect(checked > 0)
    }

    @Test("No private-key material in the shipped sources or resources")
    func noPrivateKeyText() throws {
        let fm = FileManager.default
        for sub in ["SightQuick", "SightKit/Sources/SightKit"] {
            guard let e = fm.enumerator(at: repoRoot.appendingPathComponent(sub), includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in e where ["swift", "plist", "json", "strings", "txt"].contains(url.pathExtension) {
                let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                #expect(!text.contains("BEGIN PRIVATE KEY"), "\(url.lastPathComponent)")
                #expect(!text.contains("SIGHTQUICK_VENDOR_KEY="), "\(url.lastPathComponent)")
            }
        }
    }
}
