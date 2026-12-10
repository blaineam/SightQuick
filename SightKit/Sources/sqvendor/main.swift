import Foundation
import CryptoKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import SightKit

// sqvendor — SightQuick's offline vendor-target tool. Holds the private signing
// key; mints Ed25519-signed target packs the consumer app can verify offline.

let usage = """
sqvendor — SightQuick vendor target tool

  genkey
      Generate a vendor signing keypair. Saves the private key to
      ~/.sightquick/vendor_key (chmod 600) and prints the public key to paste
      into SightKit's VendorKeys.publicKeyBase64.

  pack --vendor <id> --count <n> [--paper <size>] [--system imperial|metric] [--out <file.pdf>]
      Mint <n> uniquely-serialized, signed vendor targets into a print-ready
      multi-page PDF (+ a .serials.txt manifest). Paper sizes:
      \(PaperSize.allCases.map(\.rawValue).joined(separator: ", ")).
      The private key is read from $SIGHTQUICK_VENDOR_KEY or ~/.sightquick/vendor_key.
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data(("✗ " + message + "\n").utf8))
    exit(1)
}

func option(_ name: String) -> String? {
    guard let i = CommandLine.arguments.firstIndex(of: name), i + 1 < CommandLine.arguments.count else { return nil }
    return CommandLine.arguments[i + 1]
}

func keyFileURL() -> URL {
    // NSHomeDirectory() rather than homeDirectoryForCurrentUser: the latter is
    // macOS-only, and `xcodebuild -exportLocalizations` compiles every package
    // target — including this vendor CLI — for iOS during string extraction.
    URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".sightquick/vendor_key")
}

func loadPrivateKey() -> Curve25519.Signing.PrivateKey {
    if let b64 = ProcessInfo.processInfo.environment["SIGHTQUICK_VENDOR_KEY"],
       let data = Data(base64Encoded: b64.trimmingCharacters(in: .whitespacesAndNewlines)),
       let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) {
        return key
    }
    let url = keyFileURL()
    // The private key must not be readable by other local users.
    if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
       let mode = attrs[.posixPermissions] as? NSNumber, mode.intValue & 0o077 != 0 {
        fail("\(url.path) is accessible to other users (mode \(String(mode.intValue & 0o777, radix: 8))). Run: chmod 600 \(url.path)")
    }
    if let text = try? String(contentsOf: url, encoding: .utf8),
       let data = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
       let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) {
        return key
    }
    fail("No vendor key found. Set $SIGHTQUICK_VENDOR_KEY or run `sqvendor genkey`.")
}

let command = CommandLine.arguments.dropFirst().first

switch command {
case "genkey":
    let key = Curve25519.Signing.PrivateKey()
    let url = keyFileURL()
    // Never clobber an existing signing key: it is irreplaceable (the public half
    // is baked into every shipped app and every printed vendor target).
    if FileManager.default.fileExists(atPath: url.path) {
        fail("\(url.path) already exists — refusing to overwrite the vendor signing key. Move it away first if you really mean to rotate.")
    }
    do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        // Created 0600 from the start (no world-readable window before a chmod).
        guard FileManager.default.createFile(atPath: url.path,
                                             contents: Data(key.rawRepresentation.base64EncodedString().utf8),
                                             attributes: [.posixPermissions: 0o600]) else {
            fail("Couldn't save key: could not create \(url.path)")
        }
    } catch {
        fail("Couldn't save key: \(error.localizedDescription)")
    }
    print("✓ Private key saved to \(url.path) — keep it secret, never commit it.")
    print("\nPublic key — paste into SightKit/Sources/SightKit/VendorKeys.swift:")
    print(key.publicKey.rawRepresentation.base64EncodedString())

case "pack":
    guard let vendor = option("--vendor") else { fail("--vendor <id> is required") }
    guard let count = Int(option("--count") ?? ""), count > 0 else { fail("--count <n> is required") }
    guard let paper = PaperSize(rawValue: option("--paper") ?? "letter") else {
        fail("--paper must be one of: \(PaperSize.allCases.map(\.rawValue).joined(separator: ", "))")
    }
    // Vendor ids are signed into every token, which stores them with a one-byte
    // length: anything longer would be silently truncated (and mis-decoded).
    guard !vendor.isEmpty, vendor.utf8.count <= 255 else { fail("--vendor must be 1–255 bytes") }
    // The demo vendor ID is public and never claims in the app; a real pack under it would be unenforceable.
    guard vendor != VendorKeys.demoVendorID else { fail("--vendor \(VendorKeys.demoVendorID) is reserved for the bundled demo target") }
    let system: MeasurementSystem = option("--system") == "metric" ? .metric : .imperial
    let out = option("--out") ?? "sightquick-pack.pdf"
    let key = loadPrivateKey()
    let packID = UUID().uuidString

    var specs: [TargetSpec] = []
    var tokens: [String] = []
    do {
        for _ in 0..<count {
            let spec = TargetSpec(serial: UUID().uuidString, paperSize: paper,
                                  origin: .vendor, vendorID: vendor, packID: packID, system: system)
            specs.append(spec)
            tokens.append(try TargetSerial.vendorEncode(spec, privateKey: key))
        }
        let pdf = try TargetGenerator.makePackPDF(specs: specs, tokens: tokens)
        try pdf.write(to: URL(fileURLWithPath: out))
        let manifest = URL(fileURLWithPath: out).deletingPathExtension().appendingPathExtension("serials.txt")
        try specs.map(\.serial).joined(separator: "\n").write(to: manifest, atomically: true, encoding: .utf8)
        print("✓ Minted \(count) target(s) for vendor '\(vendor)' (pack \(packID))")
        print("  PDF:     \(out)")
        print("  Serials: \(manifest.path)")
    } catch {
        fail("Mint failed: \(error.localizedDescription)")
    }

case "samplepng":
    // Render one vendor-signed target as a PNG (for the app's "Try a Sample").
    let out = option("--out") ?? "vendor-sample.png"
    let key = loadPrivateKey()
    let spec = TargetSpec(serial: UUID().uuidString, paperSize: .letter,
                          origin: .vendor, vendorID: VendorKeys.demoVendorID, packID: "SAMPLE")
    do {
        let token = try TargetSerial.vendorEncode(spec, privateKey: key)
        let image = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: 300, token: token)
        let url = URL(fileURLWithPath: out)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            fail("Couldn't create PNG destination")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { fail("Couldn't write PNG") }
        print("✓ wrote \(out)")
    } catch {
        fail("Sample render failed: \(error.localizedDescription)")
    }

case "laddersample":
    // Render a consumer ladder target as a PNG with synthetic bullet holes near
    // a few dots, so the app's "Try a Sample" exercises real detection.
    let out = option("--out") ?? "sample-ladder.png"
    let cols = Int(option("--cols") ?? "5") ?? 5
    let rows = Int(option("--rows") ?? "2") ?? 2
    let ppi = 200.0
    let spec = TargetSpec(serial: UUID().uuidString, paperSize: .letter, ladderRows: rows, ladderCols: cols)
    do {
        let token = try TargetSerial.encode(spec)
        let base = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: ppi, token: token)
        let w = base.width, h = base.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fail("Couldn't create bitmap context")
        }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 0.07, green: 0.07, blue: 0.07, alpha: 1))
        // Three-shot groups of varying tightness on a subset of dots.
        let dots = spec.dotsInches
        let spreads: [Int: Double] = [0: 0.30, 2: 0.16, 5: 0.36, 7: 0.24]
        let triad: [(Double, Double)] = [(-1, 0.4), (1, 0.2), (0, -0.6)]
        for (idx, spread) in spreads where idx < dots.count {
            let c = dots[idx]
            for (dx, dy) in triad {
                let px = c.x * ppi + dx * spread * ppi
                let py = c.y * ppi + dy * spread * ppi
                let r = 0.085 * ppi
                // Flip y: CGContext origin is bottom-left.
                ctx.fillEllipse(in: CGRect(x: px - r, y: Double(h) - py - r, width: 2 * r, height: 2 * r))
            }
        }
        guard let image = ctx.makeImage() else { fail("Couldn't render sample") }
        let url = URL(fileURLWithPath: out)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            fail("Couldn't create PNG destination")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { fail("Couldn't write PNG") }
        print("✓ wrote \(out) (\(rows)×\(cols) ladder, holes on dots \(spreads.keys.sorted()))")
    } catch {
        fail("Ladder sample render failed: \(error.localizedDescription)")
    }

case "targetsample":
    // Render a consumer ZEROING target as a PNG with a synthetic shot group
    // offset from the aim (so the app's "Try a Sample" produces a real
    // adjustment). New geometry: corner fiducials + compact QR.
    let out = option("--out") ?? "sample-target.png"
    let ppi = 300.0
    let spec = TargetSpec(serial: UUID().uuidString, paperSize: .letter)
    do {
        let token = try TargetSerial.encode(spec)
        let base = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: ppi, token: token)
        let w = base.width, h = base.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fail("Couldn't create bitmap context")
        }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 0.07, green: 0.07, blue: 0.07, alpha: 1))
        // A 4-shot group ~1.1" up and 0.8" right of the aim point.
        let aim = spec.aimPointInches
        let gx = Double(aim.x) + 0.8, gy = Double(aim.y) - 1.1   // up = smaller y
        let group: [(Double, Double)] = [(-0.25, 0.2), (0.3, 0.25), (0.15, -0.3), (-0.2, -0.15)]
        for (dx, dy) in group {
            let px = (gx + dx) * ppi, py = (gy + dy) * ppi
            let r = 0.085 * ppi
            ctx.fillEllipse(in: CGRect(x: px - r, y: Double(h) - py - r, width: 2 * r, height: 2 * r))
        }
        guard let image = ctx.makeImage() else { fail("Couldn't render sample") }
        let url = URL(fileURLWithPath: out)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            fail("Couldn't create PNG destination")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { fail("Couldn't write PNG") }
        print("✓ wrote \(out) (zeroing target, 4-shot group)")
    } catch {
        fail("Target sample render failed: \(error.localizedDescription)")
    }

case "help", "--help", "-h", .none:
    print(usage)

default:
    fail("Unknown command '\(command ?? "")'.\n\n\(usage)")
}
