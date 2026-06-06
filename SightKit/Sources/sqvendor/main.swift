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
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".sightquick/vendor_key")
}

func loadPrivateKey() -> Curve25519.Signing.PrivateKey {
    if let b64 = ProcessInfo.processInfo.environment["SIGHTQUICK_VENDOR_KEY"],
       let data = Data(base64Encoded: b64.trimmingCharacters(in: .whitespacesAndNewlines)),
       let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: data) {
        return key
    }
    let url = keyFileURL()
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
    do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try key.rawRepresentation.base64EncodedString().write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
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
                          origin: .vendor, vendorID: "DemoRange", packID: "SAMPLE")
    do {
        let token = try TargetSerial.vendorEncode(spec, privateKey: key)
        let image = try TargetGenerator.makePreviewImage(spec: spec, pixelsPerInch: 200, token: token)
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

case "help", "--help", "-h", .none:
    print(usage)

default:
    fail("Unknown command '\(command ?? "")'.\n\n\(usage)")
}
