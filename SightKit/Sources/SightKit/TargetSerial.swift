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

    /// Vendor tokens are prefixed so `decode` can tell them from consumer tokens.
    private static let vendorPrefix = "SQV1."

    /// Encodes + HMAC-signs a **consumer** spec into the QR payload string.
    public static func encode(_ spec: TargetSpec) throws -> String {
        let json = try JSONEncoder.sortedKeys.encode(spec)
        let payload = base64url(json)
        let mac = HMAC<SHA256>.authenticationCode(for: Data(payload.utf8), using: key)
        return payload + "." + base64url(Data(mac))
    }

    /// Encodes + Ed25519-signs a **vendor** spec. Only the offline `sqvendor`
    /// tool (which holds the private key) can produce these.
    public static func vendorEncode(_ spec: TargetSpec, privateKey: Curve25519.Signing.PrivateKey) throws -> String {
        var s = spec
        s.origin = .vendor
        let json = try JSONEncoder.sortedKeys.encode(s)
        let payload = base64url(json)
        let sig = try privateKey.signature(for: Data(payload.utf8))
        return vendorPrefix + payload + "." + base64url(sig)
    }

    /// Verifies the signature and decodes a spec from a QR payload string.
    /// Dispatches on the token format: vendor (Ed25519) vs consumer (HMAC).
    /// `vendorPublicKey` overrides the embedded key (used by tests).
    public static func decode(_ token: String, vendorPublicKey: Curve25519.Signing.PublicKey? = nil) throws -> TargetSpec {
        if token.hasPrefix(vendorPrefix) {
            return try decodeVendor(String(token.dropFirst(vendorPrefix.count)), publicKey: vendorPublicKey)
        }
        let parts = token.split(separator: ".", maxSplits: 1)
        guard parts.count == 2,
              let payloadData = base64urlDecode(String(parts[0])),
              let signature = base64urlDecode(String(parts[1]))
        else { throw SerialError.malformed }

        let expected = HMAC<SHA256>.authenticationCode(for: Data(parts[0].utf8), using: key)
        guard Data(expected) == signature else { throw SerialError.badSignature }
        return try decodeSpec(payloadData)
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
        return try decodeSpec(payloadData)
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
