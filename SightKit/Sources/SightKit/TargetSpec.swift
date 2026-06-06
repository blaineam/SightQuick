import Foundation
import CoreGraphics

/// Everything needed to draw — and later recognize — a printable target.
/// A compact, signed encoding of this lives in the QR code on the page, so the
/// scanner knows the exact geometry it is looking at.
public struct TargetSpec: Sendable, Codable, Equatable, Hashable {
    public static let currentVersion = 1

    public var version: Int
    /// Unique per generated target — the consumable "credit" token.
    public var serial: String
    public var paperSize: PaperSize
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
        system: MeasurementSystem = .imperial,
        gridSpacingInches: Double? = nil,
        marginInches: Double = 0.5,
        aimPointInches: CGPoint? = nil,
        createdAt: Date = Date()
    ) {
        self.version = version
        self.serial = serial
        self.paperSize = paperSize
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
}
