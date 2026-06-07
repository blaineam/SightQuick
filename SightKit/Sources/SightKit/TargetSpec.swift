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
    /// Caption describing the grid (e.g. "1 MOA grid · 100 yd"), printed on the
    /// target. The grid is a visual ruler only — detection measures inches.
    public var gridLabel: String
    /// Printable margin in inches.
    public var marginInches: Double
    /// Aim-point location measured from the page's top-left corner, in inches.
    public var aimPointInches: CGPoint
    /// Load-development ladder grid (0×0 = single-dot target).
    public var ladderRows: Int
    public var ladderCols: Int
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
        gridLabel: String? = nil,
        marginInches: Double = 0.5,
        aimPointInches: CGPoint? = nil,
        ladderRows: Int = 0,
        ladderCols: Int = 0,
        createdAt: Date = Date()
    ) {
        self.version = version
        self.serial = serial
        self.paperSize = paperSize
        self.origin = origin
        self.vendorID = vendorID
        self.packID = packID
        self.system = system
        // Printed targets are gridless by default — the grid is shown virtually
        // at scan time, sized to the shooter's profile. A positive spacing still
        // prints a physical grid for anyone who wants one.
        self.gridSpacingInches = gridSpacingInches ?? 0
        self.gridLabel = gridLabel ?? ""
        self.marginInches = marginInches
        let size = paperSize.sizeInches
        // Default aim point: dead center of the page.
        self.aimPointInches = aimPointInches ?? CGPoint(x: size.width / 2, y: size.height * 0.5)
        self.ladderRows = ladderRows
        self.ladderCols = ladderCols
        self.createdAt = createdAt
    }

    /// Tolerant decoding: only `serial` is required; every other field falls
    /// back to a default if absent. This lets already-printed targets keep
    /// decoding after app updates add new fields. (Encodable stays synthesized.)
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? TargetSpec.currentVersion
        serial = try c.decode(String.self, forKey: .serial)
        let paper = try c.decodeIfPresent(PaperSize.self, forKey: .paperSize) ?? .letter
        paperSize = paper
        origin = try c.decodeIfPresent(TargetOrigin.self, forKey: .origin) ?? .consumer
        vendorID = try c.decodeIfPresent(String.self, forKey: .vendorID)
        packID = try c.decodeIfPresent(String.self, forKey: .packID)
        let sys = try c.decodeIfPresent(MeasurementSystem.self, forKey: .system) ?? .imperial
        system = sys
        gridSpacingInches = try c.decodeIfPresent(Double.self, forKey: .gridSpacingInches) ?? 0
        gridLabel = try c.decodeIfPresent(String.self, forKey: .gridLabel) ?? ""
        marginInches = try c.decodeIfPresent(Double.self, forKey: .marginInches) ?? 0.5
        aimPointInches = try c.decodeIfPresent(CGPoint.self, forKey: .aimPointInches)
            ?? CGPoint(x: paper.sizeInches.width / 2, y: paper.sizeInches.height * 0.5)
        ladderRows = try c.decodeIfPresent(Int.self, forKey: .ladderRows) ?? 0
        ladderCols = try c.decodeIfPresent(Int.self, forKey: .ladderCols) ?? 0
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
    }

    /// Compact, deterministic encoding: omit any field at its default and round
    /// floats, so the signed QR payload (and thus the QR's module count) stays as
    /// small as possible — dense vendor tokens were failing to scan from a phone
    /// photo. Decoding is tolerant, so omitted fields round-trip to their defaults.
    public func encode(to encoder: Encoder) throws {
        func r2(_ v: Double) -> Double { (v * 100).rounded() / 100 }
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(serial, forKey: .serial)
        try c.encode(paperSize, forKey: .paperSize)
        if origin != .consumer { try c.encode(origin, forKey: .origin) }
        try c.encodeIfPresent(vendorID, forKey: .vendorID)
        try c.encodeIfPresent(packID, forKey: .packID)
        if system != .imperial { try c.encode(system, forKey: .system) }
        if gridSpacingInches != 0 { try c.encode(r2(gridSpacingInches), forKey: .gridSpacingInches) }
        if !gridLabel.isEmpty { try c.encode(gridLabel, forKey: .gridLabel) }
        if marginInches != 0.5 { try c.encode(r2(marginInches), forKey: .marginInches) }
        let dft = CGPoint(x: paperSize.sizeInches.width / 2, y: paperSize.sizeInches.height * 0.5)
        if abs(Double(aimPointInches.x) - Double(dft.x)) > 0.01
            || abs(Double(aimPointInches.y) - Double(dft.y)) > 0.01 {
            try c.encode(CGPoint(x: r2(Double(aimPointInches.x)), y: r2(Double(aimPointInches.y))),
                         forKey: .aimPointInches)
        }
        if ladderRows != 0 { try c.encode(ladderRows, forKey: .ladderRows) }
        if ladderCols != 0 { try c.encode(ladderCols, forKey: .ladderCols) }
        try c.encode(Int(createdAt.timeIntervalSince1970), forKey: .createdAt)
    }

    /// Mints a brand-new, uniquely-serialized target for a paper size.
    public static func mint(paperSize: PaperSize, system: MeasurementSystem = .imperial) -> TargetSpec {
        TargetSpec(serial: TargetSerial.mintSerial(), paperSize: paperSize, system: system)
    }

    /// A short, human-friendly serial for display (first block of the UUID).
    public var shortSerial: String {
        String(serial.prefix(8)).uppercased()
    }

    public var isLadder: Bool { ladderRows > 0 && ladderCols > 0 }

    /// Cosmetic scale — header/QR/fiducials grow on large sheets (matches the
    /// generator). The grid stays a true unit.
    public var cosmeticScale: Double { min(3.0, max(1.0, paperSize.sizeInches.width / 8.5)) }

    /// Side length (inches) of each corner fiducial marker square.
    public var fiducialSizeInches: Double { 0.55 * cosmeticScale }

    /// Centers (inches from the page's top-left) of the four corner fiducial
    /// markers — TL, TR, BR, BL. These span the page and act as the AR-style
    /// markers for perspective correction; they're inset from the border with a
    /// white gap so each detects as an isolated solid square.
    public var fiducialCentersInches: [CGPoint] {
        let sz = paperSize.sizeInches
        let s = cosmeticScale
        let inset = marginInches + 0.13 * s + fiducialSizeInches / 2
        return [
            CGPoint(x: inset, y: inset),
            CGPoint(x: sz.width - inset, y: inset),
            CGPoint(x: sz.width - inset, y: sz.height - inset),
            CGPoint(x: inset, y: sz.height - inset),
        ]
    }

    /// Horizontal / vertical inch span between opposite fiducial centers — the
    /// physical size the perspective-corrected (fiducial-to-fiducial) image spans.
    public var fiducialSpanInches: CGSize {
        let c = fiducialCentersInches
        return CGSize(width: c[1].x - c[0].x, height: c[3].y - c[0].y)
    }

    /// Side length of each corner marker (TL, TR, BR, BL) — all the same so a size
    /// filter rejects the QR's own (smaller) finder patterns. Orientation comes
    /// from the marker TYPE instead: TL/TR/BL are nested finder patterns and BR is
    /// a solid square — the odd-one-out key (proper AR fiducial practice).
    public var markerSizesInches: [Double] {
        let f = fiducialSizeInches
        return [f, f, f, f]
    }

    /// Aim-dot centers, in inches from the page's top-left. A single-dot target
    /// returns just the aim point; a ladder returns an evenly-spaced grid inside
    /// the printable area (with extra top room for the header).
    public var dotsInches: [CGPoint] {
        guard isLadder else { return [aimPointInches] }
        let size = paperSize.sizeInches
        // Cosmetic scale matches TargetGenerator (header/QR grow on large sheets).
        let s = min(3.0, max(1.0, size.width / 8.5))
        // Keep all dots (and their groups) well inside the corner-fiducial
        // rectangle so the fiducial-to-fiducial perspective crop never clips an
        // edge group. The left/right inset clears the fiducial centers + a group's
        // worth of spread.
        let topInset = marginInches + 1.7 * s    // header room (clear of title)
        let side = marginInches + 1.2 * s        // clear of side fiducials + groups
        let bottomInset = marginInches + 2.4 * s // QR + footer band
        let left = side, right = size.width - side
        let top = topInset, bottom = size.height - bottomInset
        var dots: [CGPoint] = []
        for r in 0..<ladderRows {
            for col in 0..<ladderCols {
                let fx = ladderCols == 1 ? 0.5 : Double(col) / Double(ladderCols - 1)
                let fy = ladderRows == 1 ? 0.5 : Double(r) / Double(ladderRows - 1)
                dots.append(CGPoint(x: left + (right - left) * fx,
                                    y: top + (bottom - top) * fy))
            }
        }
        return dots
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
        case gridLabel = "gl"
        case marginInches = "m"
        case aimPointInches = "a"
        case ladderRows = "lr"
        case ladderCols = "lc"
        case createdAt = "t"
    }
}
