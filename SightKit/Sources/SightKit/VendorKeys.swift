import Foundation
import CryptoKit

/// The SightQuick vendor-signing **public** key. Vendor targets are Ed25519-signed
/// by the offline `sqvendor` tool (which holds the private key); the app embeds
/// only this public half so it can verify a vendor target offline but can never
/// forge one.
///
/// Replace `publicKeyBase64` with the value printed by `sqvendor genkey`.
public enum VendorKeys {
    /// Base64 of the 32-byte Curve25519 signing public key. Empty = vendor
    /// targets disabled (verification always fails).
    public static let publicKeyBase64 = "uqroY+3XIcQnVX1qPPwdPykhBSPpnStkB2WcnlREG5c="

    public static var publicKey: Curve25519.Signing.PublicKey? {
        guard let data = Data(base64Encoded: publicKeyBase64), !data.isEmpty else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: data)
    }
}
