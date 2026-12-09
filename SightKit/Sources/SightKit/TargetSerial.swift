import Foundation
import CryptoKit

public enum SerialError: Error, Equatable {
    case malformed
    case badSignature
    case decodeFailed
}

/// Mints, signs, and verifies the token embedded in each target's QR code.
///
/// The token is `base64url(payloadJSON).base64url(HMAC-SHA256)`. This is not
/// meant to defeat a determined attacker — it stops casual copying/reprinting
/// and lets the app trust that a scanned target's geometry is genuine.
public enum TargetSerial {

    // Obfuscated app key. v1 anti-casual-copy only.
    private static let key = SymmetricKey(
        data: Data("SightQuick/v1/turret-key/9f3c1a".utf8)
    )

    public static func mintSerial() -> String {
        UUID().uuidString
    }

    // v1 (legacy) prefix: Ed25519 over base64url(JSON). v2 prefixes: signature
    // over a compact BINARY payload (≈half the bytes → a much smaller QR).
    private static let vendorPrefix = "SQV1."
    private static let vendorPrefixV2 = "SQV2."
    private static let consumerPrefixV2 = "SQC2."

    /// Encodes + HMAC-signs a **consumer** spec — compact binary payload (v2).
    public static func encode(_ spec: TargetSpec) throws -> String {
        let bin = binEncode(spec)
        let mac = HMAC<SHA256>.authenticationCode(for: bin, using: key)
        return consumerPrefixV2 + base64url(bin) + "." + base64url(Data(mac))
    }

    /// Encodes + Ed25519-signs a **vendor** spec (compact binary payload, v2).
    /// Only the offline `sqvendor` tool (which holds the private key) makes these.
    public static func vendorEncode(_ spec: TargetSpec, privateKey: Curve25519.Signing.PrivateKey) throws -> String {
        var s = spec
        s.origin = .vendor
        let bin = binEncode(s)
        let sig = try privateKey.signature(for: bin)
        return vendorPrefixV2 + base64url(bin) + "." + base64url(sig)
    }

    /// Verifies the signature and decodes a spec from a QR payload string.
    /// Dispatches on the token format (v2 binary / v1 JSON; vendor / consumer).
    /// `vendorPublicKey` overrides the embedded key (used by tests).
    public static func decode(_ token: String, vendorPublicKey: Curve25519.Signing.PublicKey? = nil) throws -> TargetSpec {
        // v2 vendor — Ed25519 over binary payload.
        if token.hasPrefix(vendorPrefixV2) {
            let (payload, sig) = try splitParts(String(token.dropFirst(vendorPrefixV2.count)))
            guard let pub = vendorPublicKey ?? VendorKeys.publicKey,
                  pub.isValidSignature(sig, for: payload) else { throw SerialError.badSignature }
            return try validated(binDecode(payload))
        }
        // v2 consumer — HMAC over binary payload.
        if token.hasPrefix(consumerPrefixV2) {
            let (payload, mac) = try splitParts(String(token.dropFirst(consumerPrefixV2.count)))
            let expected = HMAC<SHA256>.authenticationCode(for: payload, using: key)
            guard Data(expected) == mac else { throw SerialError.badSignature }
            return try consumerOnly(validated(binDecode(payload)))
        }
        // v1 vendor (legacy) — Ed25519 over base64url(JSON).
        if token.hasPrefix(vendorPrefix) {
            return try decodeVendor(String(token.dropFirst(vendorPrefix.count)), publicKey: vendorPublicKey)
        }
        // v1 consumer (legacy) — HMAC over base64url(JSON).
        let parts = token.split(separator: ".", maxSplits: 1)
        guard parts.count == 2,
              let payloadData = base64urlDecode(String(parts[0])),
              let signature = base64urlDecode(String(parts[1]))
        else { throw SerialError.malformed }
        let expected = HMAC<SHA256>.authenticationCode(for: Data(parts[0].utf8), using: key)
        guard Data(expected) == signature else { throw SerialError.badSignature }
        return try consumerOnly(validated(decodeSpec(payloadData)))
    }

    /// A token authenticated only by the shipped HMAC key is forgeable by anyone,
    /// so it must never be able to *claim* vendor origin (that is proven only by
    /// an Ed25519 signature). Whatever origin flag the payload carries is dropped.
    private static func consumerOnly(_ spec: TargetSpec) -> TargetSpec {
        var s = spec
        s.origin = .consumer
        return s
    }

    /// Sanity bounds on decoded specs. The consumer HMAC key ships in the app, so
    /// a consumer token is forgeable by design; its fields must never be able to
    /// drive unbounded work (a huge ladder grid would loop/allocate without limit,
    /// a negative one would trap on `0..<n`) or oversized strings.
    static let maxLadderAxis = 64
    static func validated(_ spec: TargetSpec) throws -> TargetSpec {
        let page = spec.paperSize.sizeInches
        let aim = (x: Double(spec.aimPointInches.x), y: Double(spec.aimPointInches.y))
        // The legacy v1 JSON payload also carries geometry (margin, aim point,
        // grid): a forged one would feed the detector a negative / zero / infinite
        // physical width (divide-by-zero, Int(non-finite) traps). Bound them to
        // anything a real sheet can have.
        guard (0...maxLadderAxis).contains(spec.ladderRows),
              (0...maxLadderAxis).contains(spec.ladderCols),
              spec.serial.utf8.count <= 255,
              (spec.vendorID?.utf8.count ?? 0) <= 255,
              (spec.packID?.utf8.count ?? 0) <= 255,
              spec.gridLabel.utf8.count <= 255,
              spec.marginInches.isFinite, (0...2).contains(spec.marginInches),
              spec.gridSpacingInches.isFinite, (0...12).contains(spec.gridSpacingInches),
              aim.x.isFinite, aim.y.isFinite,
              (0...Double(page.width)).contains(aim.x), (0...Double(page.height)).contains(aim.y)
        else { throw SerialError.malformed }
        return spec
    }

    /// Splits a `payload.signature` v2 body into raw bytes.
    private static func splitParts(_ body: String) throws -> (payload: Data, sig: Data) {
        let parts = body.split(separator: ".", maxSplits: 1)
        guard parts.count == 2,
              let payload = base64urlDecode(String(parts[0])),
              let sig = base64urlDecode(String(parts[1])) else { throw SerialError.malformed }
        return (payload, sig)
    }

    // MARK: - Compact binary payload (v2)

    /// Packs the QR-relevant spec fields into a minimal byte layout. Fields not
    /// carried (margin, aim point, grid, packID, timestamp) fall back to defaults
    /// on decode — they aren't needed to scan or trust a target.
    static func binEncode(_ spec: TargetSpec) -> Data {
        var d = Data()
        d.append(UInt8(truncatingIfNeeded: spec.version))
        let serialUUID = UUID(uuidString: spec.serial)
        var flags: UInt8 = 0
        if spec.origin == .vendor { flags |= 1 }
        if spec.system == .metric { flags |= 2 }
        if serialUUID != nil { flags |= 4 }
        if spec.vendorID != nil { flags |= 8 }
        d.append(flags)
        d.append(UInt8(PaperSize.allCases.firstIndex(of: spec.paperSize) ?? 0))
        d.append(UInt8(truncatingIfNeeded: spec.ladderRows))
        d.append(UInt8(truncatingIfNeeded: spec.ladderCols))
        if let u = serialUUID {
            withUnsafeBytes(of: u.uuid) { d.append(contentsOf: $0) }   // 16 bytes
        } else {
            appendString(spec.serial, to: &d)
        }
        if let v = spec.vendorID { appendString(v, to: &d) }
        return d
    }

    static func binDecode(_ data: Data) throws -> TargetSpec {
        let b = [UInt8](data)
        guard b.count >= 5 else { throw SerialError.malformed }
        let version = Int(b[0]), flags = b[1]
        let origin: TargetOrigin = (flags & 1 != 0) ? .vendor : .consumer
        let system: MeasurementSystem = (flags & 2 != 0) ? .metric : .imperial
        let paper = Int(b[2]) < PaperSize.allCases.count ? PaperSize.allCases[Int(b[2])] : .letter
        let rows = Int(b[3]), cols = Int(b[4])
        var i = 5
        let serial: String
        if flags & 4 != 0 {
            guard b.count >= i + 16 else { throw SerialError.malformed }
            let s = Array(b[i..<i + 16])
            let u: uuid_t = (s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7],
                             s[8], s[9], s[10], s[11], s[12], s[13], s[14], s[15])
            serial = UUID(uuid: u).uuidString
            i += 16
        } else {
            serial = try readString(b, &i)
        }
        var vendorID: String?
        if flags & 8 != 0 { vendorID = try readString(b, &i) }
        return TargetSpec(version: version, serial: serial, paperSize: paper,
                          origin: origin, vendorID: vendorID, system: system,
                          ladderRows: rows, ladderCols: cols)
    }

    private static func appendString(_ s: String, to d: inout Data) {
        let bytes = Data(s.utf8).prefix(255)
        d.append(UInt8(bytes.count)); d.append(bytes)
    }

    private static func readString(_ b: [UInt8], _ i: inout Int) throws -> String {
        guard i < b.count else { throw SerialError.malformed }
        let len = Int(b[i]); i += 1
        guard i + len <= b.count else { throw SerialError.malformed }
        let s = String(bytes: b[i..<i + len], encoding: .utf8) ?? ""
        i += len
        return s
    }

    private static func decodeVendor(_ body: String, publicKey override: Curve25519.Signing.PublicKey?) throws -> TargetSpec {
        let parts = body.split(separator: ".", maxSplits: 1)
        guard parts.count == 2,
              let payloadData = base64urlDecode(String(parts[0])),
              let signature = base64urlDecode(String(parts[1]))
        else { throw SerialError.malformed }
        guard let pub = override ?? VendorKeys.publicKey,
              pub.isValidSignature(signature, for: Data(parts[0].utf8))
        else { throw SerialError.badSignature }
        return try validated(decodeSpec(payloadData))
    }

    private static func decodeSpec(_ data: Data) throws -> TargetSpec {
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970
            return try decoder.decode(TargetSpec.self, from: data)
        } catch {
            throw SerialError.decodeFailed
        }
    }

    // MARK: - base64url

    static func base64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func base64urlDecode(_ string: String) -> Data? {
        var s = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let pad = s.count % 4
        if pad != 0 { s += String(repeating: "=", count: 4 - pad) }
        return Data(base64Encoded: s)
    }
}

extension JSONEncoder {
    /// Deterministic encoding so the signed payload is stable.
    static var sortedKeys: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .secondsSince1970
        return e
    }
}
