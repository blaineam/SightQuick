import Testing
import Foundation
import CryptoKit
@testable import SightKit

/// Gaps in the QR token codec not covered by `SerialTests`/`VendorTests`:
/// legacy (v1) vendor tokens that are already printed on paper, malformed
/// binary payloads, and the flags/strings the compact v2 layout carries.
@Suite("Serial codec edge cases")
struct SerialCodecTests {

    /// Builds a legacy v1 vendor token exactly as old `sqvendor` builds did:
    /// `SQV1.` + base64url(JSON) + `.` + base64url(Ed25519(base64url(JSON))).
    private func legacyVendorToken(_ spec: TargetSpec, key: Curve25519.Signing.PrivateKey) throws -> String {
        let json = try JSONEncoder.sortedKeys.encode(spec)
        let payload = TargetSerial.base64url(json)
        let sig = try key.signature(for: Data(payload.utf8))
        return "SQV1." + payload + "." + TargetSerial.base64url(sig)
    }

    private func legacyConsumerToken(_ spec: TargetSpec) throws -> String {
        let json = try JSONEncoder.sortedKeys.encode(spec)
        let payload = TargetSerial.base64url(json)
        let key = SymmetricKey(data: Data("SightQuick/v1/turret-key/9f3c1a".utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(payload.utf8), using: key)
        return payload + "." + TargetSerial.base64url(Data(mac))
    }

    @Test("Legacy v1 vendor token (already printed) still verifies and decodes")
    func legacyVendor() throws {
        let key = Curve25519.Signing.PrivateKey()
        let spec = TargetSpec(serial: "LEGACY-SERIAL-1", paperSize: .a4, origin: .vendor,
                              vendorID: "OldRange", packID: "PK9", system: .metric)
        let token = try legacyVendorToken(spec, key: key)
        let decoded = try TargetSerial.decode(token, vendorPublicKey: key.publicKey)
        #expect(decoded.serial == "LEGACY-SERIAL-1")
        #expect(decoded.paperSize == .a4)
        #expect(decoded.origin == .vendor)
        #expect(decoded.vendorID == "OldRange")
        #expect(decoded.packID == "PK9")
        #expect(decoded.system == .metric)
    }

    @Test("Legacy v1 vendor token signed by another key is a bad signature")
    func legacyVendorWrongKey() throws {
        let token = try legacyVendorToken(
            TargetSpec(serial: "x", paperSize: .letter, origin: .vendor),
            key: Curve25519.Signing.PrivateKey())
        #expect(throws: SerialError.badSignature) {
            try TargetSerial.decode(token, vendorPublicKey: Curve25519.Signing.PrivateKey().publicKey)
        }
    }

    @Test("Legacy v1 consumer (HMAC over JSON) token still decodes")
    func legacyConsumer() throws {
        let spec = TargetSpec(serial: "OLD-CONSUMER", paperSize: .tabloid, ladderRows: 2, ladderCols: 5)
        let decoded = try TargetSerial.decode(try legacyConsumerToken(spec))
        #expect(decoded.serial == "OLD-CONSUMER")
        #expect(decoded.paperSize == .tabloid)
        #expect(decoded.isLadder)
        #expect(decoded.origin == .consumer)
    }

    @Test("Legacy v1 token with a valid signature over non-JSON is decodeFailed")
    func legacyGarbagePayload() throws {
        let payload = TargetSerial.base64url(Data("not json".utf8))
        let key = SymmetricKey(data: Data("SightQuick/v1/turret-key/9f3c1a".utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(payload.utf8), using: key)
        let token = payload + "." + TargetSerial.base64url(Data(mac))
        #expect(throws: SerialError.decodeFailed) { try TargetSerial.decode(token) }
    }

    @Test("v2 prefix without a signature part is malformed")
    func v2Malformed() {
        #expect(throws: SerialError.malformed) { try TargetSerial.decode("SQC2.onlyonepart") }
        #expect(throws: SerialError.malformed) { try TargetSerial.decode("SQV2.@@@.###") }
    }

    @Test("Truncated binary payloads are malformed, never a crash")
    func binTruncation() throws {
        let full = TargetSerial.binEncode(TargetSpec(serial: UUID().uuidString, paperSize: .letter,
                                                     origin: .vendor, vendorID: "RangeCo"))
        // Every strict prefix must throw .malformed (header < 5, short UUID,
        // missing/short vendor string).
        for n in 0..<full.count {
            #expect(throws: SerialError.malformed, "prefix \(n)") {
                try TargetSerial.binDecode(full.prefix(n))
            }
        }
        #expect(try TargetSerial.binDecode(full).vendorID == "RangeCo")
    }

    @Test("Out-of-range paper index falls back to US Letter")
    func paperFallback() throws {
        var bytes = [UInt8](TargetSerial.binEncode(TargetSpec(serial: "s", paperSize: .a2)))
        #expect(bytes[2] == UInt8(PaperSize.allCases.firstIndex(of: .a2)!))
        bytes[2] = 200
        #expect(try TargetSerial.binDecode(Data(bytes)).paperSize == .letter)
    }

    @Test("Every paper size round-trips through the compact codec")
    func allPapers() throws {
        for paper in PaperSize.allCases {
            let spec = TargetSpec(serial: UUID().uuidString, paperSize: paper)
            #expect(try TargetSerial.decode(TargetSerial.encode(spec)).paperSize == paper)
        }
    }

    @Test("Non-UUID serials and vendor IDs (incl. Unicode) round-trip")
    func stringFields() throws {
        let key = Curve25519.Signing.PrivateKey()
        let spec = TargetSpec(serial: "RANGE-0042-ß", paperSize: .letter, origin: .vendor, vendorID: "Café Range ✓")
        let decoded = try TargetSerial.decode(try TargetSerial.vendorEncode(spec, privateKey: key),
                                              vendorPublicKey: key.publicKey)
        #expect(decoded.serial == "RANGE-0042-ß")
        #expect(decoded.vendorID == "Café Range ✓")
    }

    @Test("UUID serials pack into 16 bytes and decode to the same uppercase string")
    func uuidSerialCompact() throws {
        let serial = UUID().uuidString
        let bin = TargetSerial.binEncode(TargetSpec(serial: serial, paperSize: .letter))
        #expect(bin.count == 5 + 16)
        #expect(try TargetSerial.binDecode(bin).serial == serial)
    }

    @Test("Metric, vendor and ladder flags round-trip; consumer/imperial stay default")
    func flags() throws {
        let metricLadder = TargetSpec(serial: UUID().uuidString, paperSize: .a3, system: .metric,
                                      ladderRows: 2, ladderCols: 3)
        let a = try TargetSerial.decode(TargetSerial.encode(metricLadder))
        #expect(a.system == .metric)
        #expect(a.ladderRows == 2 && a.ladderCols == 3)
        #expect(a.origin == .consumer)
        #expect(a.vendorID == nil)

        let plain = try TargetSerial.decode(TargetSerial.encode(TargetSpec(serial: UUID().uuidString, paperSize: .letter)))
        #expect(plain.system == .imperial)
        #expect(!plain.isLadder)
    }

    @Test("A consumer token can't be promoted to a vendor token by editing the prefix")
    func prefixSwap() throws {
        let token = try TargetSerial.encode(TargetSpec.mint(paperSize: .letter))
        #expect(token.hasPrefix("SQC2."))
        let swapped = "SQV2." + token.dropFirst(5)
        #expect(throws: SerialError.badSignature) { try TargetSerial.decode(swapped) }
    }

    @Test("Vendor encode always marks the origin vendor, even from a consumer spec")
    func vendorEncodeForcesOrigin() throws {
        let key = Curve25519.Signing.PrivateKey()
        let token = try TargetSerial.vendorEncode(TargetSpec(serial: "s", paperSize: .letter), privateKey: key)
        #expect(try TargetSerial.decode(token, vendorPublicKey: key.publicKey).origin == .vendor)
    }

    @Test("mintSerial is a fresh UUID every time")
    func mint() {
        let serials = (0..<200).map { _ in TargetSerial.mintSerial() }
        #expect(Set(serials).count == 200)
        #expect(serials.allSatisfy { UUID(uuidString: $0) != nil })
    }

    @Test("base64url is URL-safe, unpadded, and inverts for every length")
    func base64url() {
        for n in 0..<40 {
            let data = Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &* 37 &+ 251) })
            let s = TargetSerial.base64url(data)
            #expect(!s.contains("+") && !s.contains("/") && !s.contains("="))
            #expect(TargetSerial.base64urlDecode(s) == data)
        }
    }

    @Test("Tolerant spec JSON: only serial is required; unknown/missing fields default")
    func tolerantSpecJSON() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let minimal = try decoder.decode(TargetSpec.self, from: Data(#"{"s":"abc"}"#.utf8))
        #expect(minimal.serial == "abc")
        #expect(minimal.paperSize == .letter)
        #expect(minimal.origin == .consumer)
        #expect(minimal.marginInches == 0.5)
        #expect(minimal.aimPointInches == CGPoint(x: 4.25, y: 5.5))
        #expect(throws: (any Error).self) {
            try decoder.decode(TargetSpec.self, from: Data(#"{"p":"letter"}"#.utf8))
        }
    }

    @Test("Compact JSON omits defaults but round-trips non-default geometry")
    func compactJSONRoundTrip() throws {
        let spec = TargetSpec(serial: "s", paperSize: .letter, marginInches: 0.75,
                              aimPointInches: CGPoint(x: 3.0, y: 4.0),
                              createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let data = try JSONEncoder.sortedKeys.encode(spec)
        let json = String(decoding: data, as: UTF8.self)
        #expect(!json.contains("\"o\""))   // consumer origin omitted
        #expect(!json.contains("\"u\""))   // imperial omitted
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let back = try decoder.decode(TargetSpec.self, from: data)
        #expect(back.marginInches == 0.75)
        #expect(back.aimPointInches == CGPoint(x: 3.0, y: 4.0))
        #expect(back.createdAt == spec.createdAt)
    }

    @Test("Forged consumer token with an absurd ladder grid is rejected, not looped over")
    func rejectsHugeLadder() throws {
        for (r, c) in [(2_000_000_000, 5), (-3, 4), (2, 65)] {
            var spec = TargetSpec(serial: UUID().uuidString, paperSize: .letter)
            spec.ladderRows = r; spec.ladderCols = c
            let tok = try legacyConsumerToken(spec)
            #expect(throws: SerialError.self) { _ = try TargetSerial.decode(tok) }
        }
        let ok = TargetSpec(serial: UUID().uuidString, paperSize: .letter, ladderRows: 2, ladderCols: 5)
        #expect(try TargetSerial.decode(try TargetSerial.encode(ok)).ladderCols == 5)
    }

    @Test("Forged legacy consumer token with hostile geometry is rejected")
    func rejectsHostileGeometry() throws {
        // Built through the real v1 wire path (custom encode, short keys, HMAC over base64url JSON).
        let cases: [(String, (inout TargetSpec) -> Void)] = [
            ("margin too big", { $0.marginInches = 50 }),
            ("margin negative", { $0.marginInches = -3 }),
            ("margin half the page", { $0.marginInches = 4.25 }),
            ("margin huge", { $0.marginInches = 1e300 }),
            ("grid huge", { $0.gridSpacingInches = 1e9 }),
            ("grid negative", { $0.gridSpacingInches = -1 }),
            ("aim off page", { $0.aimPointInches = CGPoint(x: 1e9, y: 4) }),
            ("aim negative", { $0.aimPointInches = CGPoint(x: -5, y: 4) }),
            ("label too long", { $0.gridLabel = String(repeating: "x", count: 300) }),
            ("packID too long", { $0.packID = String(repeating: "p", count: 300) }),
        ]
        for (name, mutate) in cases {
            var spec = TargetSpec(serial: UUID().uuidString, paperSize: .letter)
            mutate(&spec)
            let tok = try legacyConsumerToken(spec)
            #expect(throws: SerialError.self, Comment(rawValue: name)) { _ = try TargetSerial.decode(tok) }
        }
        // Control: the same wire path with sane values still decodes (so the cases above
        // are rejected for their field, not because the fixture is malformed).
        var ok = TargetSpec(serial: UUID().uuidString, paperSize: .a4)
        ok.marginInches = 0.75; ok.gridSpacingInches = 0.25; ok.gridLabel = "1 MOA grid · 100 yd"
        ok.aimPointInches = CGPoint(x: 3, y: 4)
        let back = try TargetSerial.decode(try legacyConsumerToken(ok))
        #expect(back.marginInches == 0.75 && back.gridSpacingInches == 0.25)
        #expect(back.aimPointInches == CGPoint(x: 3, y: 4))
    }

    @Test("An HMAC-only (consumer) token can never claim vendor origin")
    func consumerTokenCannotClaimVendor() throws {
        // v2: build a consumer-prefixed token whose binary payload has the vendor flag set.
        let spec = TargetSpec(serial: UUID().uuidString, paperSize: .letter, origin: .vendor, vendorID: "Fake")
        let bin = TargetSerial.binEncode(spec)
        #expect(bin[1] & 1 == 1)   // the vendor flag really is in the payload
        let key = SymmetricKey(data: Data("SightQuick/v1/turret-key/9f3c1a".utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: bin, using: key)
        let v2 = "SQC2." + TargetSerial.base64url(bin) + "." + TargetSerial.base64url(Data(mac))
        #expect(try TargetSerial.decode(v2).origin == .consumer)
        // v1: consumer HMAC over JSON that says origin "vendor".
        let v1 = try legacyConsumerToken(spec)
        #expect(try TargetSerial.decode(v1).origin == .consumer)
    }
}
