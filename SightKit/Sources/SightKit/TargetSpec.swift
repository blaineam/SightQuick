import Foundation
import CoreGraphics

/// Who minted a target. Consumer targets are self-made in-app (HMAC-signed);
/// vendor targets are sold by ranges/retailers and Ed25519-signed by the
/// generator tool so the app can verify them offline but never forge them.
public enum TargetOrigin: String, Sendable, Codable, Hashable {
    case consumer
    case vendor
}

/// Everything needed to draw — and later recognize — a printable target.
/// A compact, signed encoding of this lives in the QR code on the page, so the
/// scanner knows the exact geometry it is looking at.
public struct TargetSpec: Sendable, Codable, Equatable, Hashable {
    public static let currentVersion = 1

    public var version: Int
    /// Unique per generated target — the consumable "credit" token.
    public var serial: String
    public var paperSize: PaperSize
    /// Consumer (self-made) or vendor (sold by a range/retailer).
    public var origin: TargetOrigin
    /// Vendor identifier + pack identifier (vendor targets only).
    public var vendorID: String?
    public var packID: String?
    /// Imperial (¼" grid) or metric (1 cm grid).
    public var system: MeasurementSystem
    /// Grid spacing in inches.
    public var gridSpacingInches: Double
    /// Printable margin in inches.
    public var marginInches: Double
    /// Aim-point location measured from the page's top-left corner, in inches.
    public var aimPointInches: CGPoint
    /// When the target was minted (for the user's history).
    public var createdAt: Date

    public init(
        version: Int = TargetSpec.currentVersion,
        serial: String,
        paperSize: PaperSize,
        origin: TargetOrigin = .consumer,
        vendorID: String? = nil,
        packID: String? = nil,
        system: MeasurementSystem = .imperial,
        gridSpacingInches: Double? = nil,
        marginInches: Double = 0.5,
        aimPointInches: CGPoint? = nil,
        createdAt: Date = Date()
    ) {
        self.version = version
        self.serial = serial
        self.paperSize = paperSize
        self.origin = origin
        self.vendorID = vendorID
        self.packID = packID
        self.system = system
        self.gridSpacingInches = gridSpacingInches ?? system.gridSpacingInches
        self.marginInches = marginInches
        let size = paperSize.sizeInches
        // Default aim point: horizontally centered, vertically a touch above
        // center to leave room for the header.
        self.aimPointInches = aimPointInches ?? CGPoint(x: size.width / 2, y: size.height * 0.52)
        self.createdAt = createdAt
    }

    /// Mints a brand-new, uniquely-serialized target for a paper size.
    public static func mint(paperSize: PaperSize, system: MeasurementSystem = .imperial) -> TargetSpec {
        TargetSpec(serial: TargetSerial.mintSerial(), paperSize: paperSize, system: system)
    }

    /// A short, human-friendly serial for display (first block of the UUID).
    public var shortSerial: String {
        String(serial.prefix(8)).uppercased()
    }

    /// Short keys keep the signed QR payload compact (vendor tokens also carry a
    /// 64-byte signature, so density matters for scannability).
    enum CodingKeys: String, CodingKey {
        case version = "v"
        case serial = "s"
        case paperSize = "p"
        case origin = "o"
        case vendorID = "vd"
        case packID = "pk"
        case system = "u"
        case gridSpacingInches = "g"
        case marginInches = "m"
        case aimPointInches = "a"
        case createdAt = "t"
    }
}
