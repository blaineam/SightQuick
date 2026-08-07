import Foundation
import CoreGraphics
import CoreText
import CoreImage

public enum TargetGeneratorError: Error {
    case pdfContextFailed
    case bitmapContextFailed
}

/// Renders a printable SightQuick target — bold black border (the scanner's
/// rectification fiducial), a light-gray ¼" grid, an orange aim dot (the
/// origin), four corner registration squares, a signed QR code, and human
/// instructions. Pure CoreGraphics so it renders identically to PDF and raster.
public enum TargetGenerator {

    private static let accent = CGColor(red: 0.93, green: 0.42, blue: 0.10, alpha: 1) // SightQuick orange
    private static let gridColor = CGColor(red: 0.80, green: 0.80, blue: 0.82, alpha: 1)
    private static let ink = CGColor(red: 0, green: 0, blue: 0, alpha: 1)
    // Mid-gray for ladder dot numerals — above the detector's dark threshold so
    // the printed numeral is never miscounted as a bullet hole.
    private static let numeral = CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)

    // MARK: - PDF

    /// A print-ready, vector PDF of the target.
    public static func makePDF(spec: TargetSpec) throws -> Data {
        let pageSize = spec.paperSize.sizePoints
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else {
            throw TargetGeneratorError.pdfContextFailed
        }
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw TargetGeneratorError.pdfContextFailed
        }
        ctx.beginPDFPage(nil)
        draw(spec: spec, in: ctx, pageSize: pageSize)
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }

    /// A multi-page, print-ready PDF — one target per page. Used by the vendor
    /// pack generator: pass each vendor spec with its precomputed (Ed25519)
    /// QR token so the printed code is the verifiable vendor token.
    public static func makePackPDF(specs: [TargetSpec], tokens: [String]) throws -> Data {
        guard let first = specs.first, specs.count == tokens.count else {
            throw TargetGeneratorError.pdfContextFailed
        }
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else {
            throw TargetGeneratorError.pdfContextFailed
        }
        var mediaBox = CGRect(origin: .zero, size: first.paperSize.sizePoints)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw TargetGeneratorError.pdfContextFailed
        }
        for (spec, token) in zip(specs, tokens) {
            let size = spec.paperSize.sizePoints
            var box = CGRect(origin: .zero, size: size)
            let pageInfo = [
                kCGPDFContextMediaBox as String: NSData(bytes: &box, length: MemoryLayout<CGRect>.size)
            ] as CFDictionary
            ctx.beginPDFPage(pageInfo)
            draw(spec: spec, in: ctx, pageSize: size, token: token)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    // MARK: - Raster preview

    /// A raster render for on-screen preview / screenshots. `token` overrides the
    /// embedded QR (used to render a vendor-signed sample).
    public static func makePreviewImage(spec: TargetSpec, pixelsPerInch: CGFloat = 144, token: String? = nil) throws -> CGImage {
        let pageSize = spec.paperSize.sizePoints
        let scale = pixelsPerInch / 72.0
        let pxW = Int((pageSize.width * scale).rounded())
        let pxH = Int((pageSize.height * scale).rounded())
        guard let ctx = CGContext(
            data: nil, width: pxW, height: pxH,
            bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw TargetGeneratorError.bitmapContextFailed
        }
        ctx.scaleBy(x: scale, y: scale)
        draw(spec: spec, in: ctx, pageSize: pageSize, token: token)
        guard let image = ctx.makeImage() else { throw TargetGeneratorError.bitmapContextFailed }
        return image
    }

    // MARK: - Drawing

    /// Draws the full target. `ctx` origin is bottom-left (PDF/CG convention);
    /// `pageSize` is in points.
    static func draw(spec: TargetSpec, in ctx: CGContext, pageSize: CGSize, token: String? = nil) {
        let pt: (Double) -> CGFloat = { CGFloat($0 * 72.0) } // inches → points
        let h = pageSize.height
        // Convert an inches-from-top-left point to CG (bottom-left) points.
        let cg: (CGFloat, CGFloat) -> CGPoint = { xIn, yIn in
            CGPoint(x: pt(xIn), y: h - pt(yIn))
        }

        // White background.
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: pageSize))

        let margin = CGFloat(spec.marginInches)
        let pageW = spec.paperSize.sizeInches.width
        let pageH = spec.paperSize.sizeInches.height
        // Scale cosmetic elements (header, aim dot, fiducials, QR) up on large
        // sheets so they stay proportional. The grid stays a true ¼" / 1 cm.
        let s = min(3.0, max(1.0, pageW / 8.5))
        let inner = CGRect(
            x: pt(margin), y: pt(margin),
            width: pt(pageW - 2 * margin), height: pt(pageH - 2 * margin)
        )

        // Optional light-gray grid, anchored to the aim point. Printed targets
        // are gridless by default (grid is virtual at scan); a positive spacing
        // still prints a physical grid.
        let step = spec.gridSpacingInches
        if step > 0 {
            ctx.saveGState()
            ctx.clip(to: inner)
            ctx.setStrokeColor(gridColor)
            ctx.setLineWidth(0.4)
            let aimX = CGFloat(spec.aimPointInches.x)
            let aimY = CGFloat(spec.aimPointInches.y)
            var x = aimX - (((aimX - margin) / step).rounded(.down)) * step
            while x <= pageW - margin + 0.001 {
                ctx.move(to: cg(x, margin))
                ctx.addLine(to: cg(x, pageH - margin))
                x += step
            }
            var y = aimY - (((aimY - margin) / step).rounded(.down)) * step
            while y <= pageH - margin + 0.001 {
                ctx.move(to: cg(margin, y))
                ctx.addLine(to: cg(pageW - margin, y))
                y += step
            }
            ctx.strokePath()
            ctx.restoreGState()
        }

        // Bold black border — the scanner's primary rectification fiducial.
        ctx.setStrokeColor(ink)
        ctx.setLineWidth(pt(0.06 * s))
        ctx.stroke(inner)

        // Four corner FINDER patterns (QR-style nested squares: black / white /
        // black, 7:5:3). The distinctive concentric structure detects robustly
        // across lighting + angle, and the smaller bottom-right marker is the
        // orientation key — the scanner derives which corner is which from the
        // markers alone (proper AR fiducial practice).
        let centers = spec.fiducialCentersInches
        let sizes = spec.markerSizesInches
        let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        for i in 0..<min(centers.count, sizes.count) {
            let center = cg(CGFloat(centers[i].x), CGFloat(centers[i].y))
            let outer = pt(sizes[i])
            func box(_ side: CGFloat) -> CGRect {
                CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
            }
            if i == 2 {
                // Bottom-right: a SOLID square — the orientation key.
                ctx.setFillColor(ink); ctx.fill(box(outer))
            } else {
                // Nested finder pattern (black / white / black, 7:5:3).
                ctx.setFillColor(ink); ctx.fill(box(outer))
                ctx.setFillColor(white); ctx.fill(box(outer * 5 / 7))
                ctx.setFillColor(ink); ctx.fill(box(outer * 3 / 7))
            }
        }

        // Orange aim dot(s) — one for a zeroing target, a numbered grid for a
        // load-development ladder.
        let dots = spec.dotsInches
        let aimR = pt((spec.isLadder ? 0.26 : 0.32) * s)
        for (i, dotInches) in dots.enumerated() {
            let aim = cg(CGFloat(dotInches.x), CGFloat(dotInches.y))
            ctx.setFillColor(accent)
            ctx.fillEllipse(in: CGRect(x: aim.x - aimR, y: aim.y - aimR, width: aimR * 2, height: aimR * 2))
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.9))
            ctx.setLineWidth(0.8)
            ctx.move(to: CGPoint(x: aim.x - aimR, y: aim.y)); ctx.addLine(to: CGPoint(x: aim.x + aimR, y: aim.y))
            ctx.move(to: CGPoint(x: aim.x, y: aim.y - aimR)); ctx.addLine(to: CGPoint(x: aim.x, y: aim.y + aimR))
            ctx.strokePath()
            if spec.isLadder {
                // Index numeral above each dot for reference. Mid-gray (not black)
                // so the detector never mistakes a numeral for a bullet hole.
                drawText("\(i + 1)", at: CGPoint(x: aim.x, y: aim.y + aimR + pt(0.22 * s)), in: ctx,
                         fontSize: pt(0.16 * s), color: numeral, align: .center, weight: .bold)
            }
        }

        // Header — the SightQuick mark (the app icon's Q-bullseye) + wordmark,
        // centered together as a group.
        let titleSize = pt(0.34 * s)
        let titleBase = cg(pageW / 2, margin + 0.5 * s)
        let titleW = textWidth("SightQuick", fontSize: titleSize, weight: .bold)
        let logoR = 0.46 * titleSize
        let logoW = 2.0 * logoR              // the tail bar ends at the right tangent
        let logoGap = 0.38 * titleSize
        let groupLeft = titleBase.x - (logoW + logoGap + titleW) / 2
        let capHalf = 0.36 * titleSize       // half the cap height — centers the mark on the wordmark
        drawLogo(in: ctx, centerX: groupLeft + logoR, centerY: titleBase.y + capHalf, radius: logoR)
        drawText("SightQuick", at: CGPoint(x: groupLeft + logoW + logoGap, y: titleBase.y), in: ctx,
                 fontSize: titleSize, color: ink, align: .left, weight: .bold)
        drawText(String(localized: "The Faster, Smarter Target", bundle: .module), at: cg(pageW / 2, margin + 0.92 * s), in: ctx,
                 fontSize: pt(0.16 * s), color: accent, align: .center, weight: .medium)
        if !spec.gridLabel.isEmpty {
            drawText(spec.gridLabel, at: cg(pageW / 2, margin + 1.18 * s), in: ctx,
                     fontSize: pt(0.12 * s), color: CGColor(red: 0.45, green: 0.45, blue: 0.47, alpha: 1),
                     align: .center, weight: .regular)
        }

        // QR code (signed spec) along the bottom, shifted right of the bottom-left
        // corner fiducial so the marker stays an isolated, detectable square.
        // Vendor packs pass a precomputed Ed25519 token; consumers fall back to HMAC.
        let qrToken = token ?? (try? TargetSerial.encode(spec))
        if let qrToken, let qr = qrImage(from: qrToken) {
            let qrSize = pt(0.9 * s)   // compact binary payload keeps it small & out of the way
            let qrLeft = pt(margin + 0.08 * s + spec.fiducialSizeInches + 0.15 * s)
            let qrBottom = inner.minY + pt(0.12 * s)
            ctx.interpolationQuality = .none
            ctx.draw(qr, in: CGRect(x: qrLeft, y: qrBottom, width: qrSize, height: qrSize))
            ctx.interpolationQuality = .default
            // Serial just above the QR (clear of the footer and the corner marker).
            drawText("SN \(spec.shortSerial)",
                     at: CGPoint(x: qrLeft, y: qrBottom + qrSize + pt(0.05 * s)),
                     in: ctx, fontSize: pt(0.09 * s), color: numeral, align: .left, weight: .regular)
        }

        // Footer instructions bottom-center.
        drawText(String(localized: "Shoot 3+ shots at the orange dot, then scan with SightQuick.", bundle: .module),
                 at: cg(pageW / 2, pageH - margin - 0.22 * s), in: ctx,
                 fontSize: pt(0.13 * s), color: ink, align: .center, weight: .regular)
    }

    // MARK: - Text

    private enum TextAlign { case left, center, right }
    private enum Weight { case regular, medium, bold }

    /// The SightQuick mark, as on the app icon — proportions MEASURED from
    /// icon_1024.png (pixel-scanned): two concentric rings + a solid center
    /// disc, with a tail bar along the bottom, right-aligned to the circle's
    /// right tangent. Drawn in context (bottom-origin) points; spans 2R wide.
    private static func drawLogo(in ctx: CGContext, centerX cx: CGFloat, centerY cy: CGFloat, radius R: CGFloat) {
        func circle(_ r: CGFloat) -> CGRect { CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r) }
        ctx.saveGState()
        ctx.setStrokeColor(accent)
        ctx.setFillColor(accent)
        ctx.setLineWidth(0.234 * R)
        ctx.strokeEllipse(in: circle(0.883 * R))   // outer ring
        ctx.setLineWidth(0.239 * R)
        ctx.strokeEllipse(in: circle(0.524 * R))   // inner ring
        ctx.fillEllipse(in: circle(0.270 * R))     // center disc
        // Tail: bottom bar, bottom edge on the circle's bottom tangent, ending
        // at the right tangent (merges into the rings — same ink).
        ctx.fill(CGRect(x: cx - 0.32 * R, y: cy - R, width: 1.32 * R, height: 0.215 * R))
        ctx.restoreGState()
    }

    /// Typographic width of a string at the given size/weight (mirrors drawText's
    /// font selection) — used to center the logo + wordmark as one group.
    private static func textWidth(_ string: String, fontSize: CGFloat, weight: Weight) -> CGFloat {
        let fontName: CFString = weight == .regular ? "Helvetica" as CFString : "Helvetica-Bold" as CFString
        let font = CTFontCreateWithName(fontName, fontSize, nil)
        let attrs: [CFString: Any] = [kCTFontAttributeName: font]
        let attr = CFAttributedStringCreate(nil, string as CFString, attrs as CFDictionary)!
        return CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(attr), .useOpticalBounds).width
    }

    private static func drawText(
        _ string: String, at point: CGPoint, in ctx: CGContext,
        fontSize: CGFloat, color: CGColor, align: TextAlign, weight: Weight
    ) {
        let fontName: CFString
        switch weight {
        case .regular: fontName = "Helvetica" as CFString
        case .medium: fontName = "Helvetica-Bold" as CFString
        case .bold: fontName = "Helvetica-Bold" as CFString
        }
        let font = CTFontCreateWithName(fontName, fontSize, nil)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color,
        ]
        let attr = CFAttributedStringCreate(nil, string as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attr)
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        var tx = point.x
        switch align {
        case .left: break
        case .center: tx -= bounds.width / 2
        case .right: tx -= bounds.width
        }
        ctx.saveGState()
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: tx, y: point.y)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: - QR

    static func qrImage(from string: String) -> CGImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(string.utf8), forKey: "inputMessage")
        filter.setValue("L", forKey: "inputCorrectionLevel") // clean print → low EC, fewer modules
        guard let output = filter.outputImage else { return nil }
        let context = CIContext(options: nil)
        return context.createCGImage(output, from: output.extent)
    }
}
