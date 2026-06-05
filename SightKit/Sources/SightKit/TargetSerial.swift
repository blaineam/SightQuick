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

    /// Encodes + signs a spec into the QR payload string.
    public static func encode(_ spec: TargetSpec) throws -> String {
        let json = try JSONEncoder.sortedKeys.encode(spec)
        let payload = base64url(json)
        let mac = HMAC<SHA256>.authenticationCode(for: Data(payload.utf8), using: key)
        return payload + "." + base64url(Data(mac))
    }

    /// Verifies the signature and decodes a spec from a QR payload string.
    public static func decode(_ token: String) throws -> TargetSpec {
        let parts = token.split(separator: ".", maxSplits: 1)
        guard parts.count == 2,
              let payloadData = base64urlDecode(String(parts[0])),
              let signature = base64urlDecode(String(parts[1]))
        else { throw SerialError.malformed }

        let expected = HMAC<SHA256>.authenticationCode(for: Data(parts[0].utf8), using: key)
        guard Data(expected) == signature else { throw SerialError.badSignature }

        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970
            return try decoder.decode(TargetSpec.self, from: payloadData)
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
