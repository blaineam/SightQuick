import Foundation
import CoreGraphics
import CoreImage
import Vision

/// Output of a detection pass over a target photo. Carries the rectified image
/// and pixel geometry so a UI can overlay/edit shots in the same space.
/// `@unchecked Sendable`: the only non-Sendable member is the immutable,
/// thread-safe `CGImage`.
public struct DetectionResult: @unchecked Sendable {
    /// Detected shots, as offsets from the aim point in inches (x right+, y up+).
    public var shots: [Shot]
    /// Whether the orange aim dot was located (origin is reliable when true).
    public var aimDetected: Bool
    /// Spec decoded from the QR (if present/valid).
    public var spec: TargetSpec?
    /// Non-fatal issues worth surfacing to the user.
    public var warnings: [String]
    /// The rectified image the shots were measured against (for overlay/editing).
    public var rectifiedImage: CGImage?
    /// Aim-point location in `rectifiedImage` pixels (top-left origin).
    public var aimPixel: CGPoint
    /// Conversion scale for the rectified image.
    public var pixelsPerInch: Double
    /// Size of `rectifiedImage` in pixels.
    public var imageSize: CGSize
    /// True when all four corner markers were found and used to flatten + scale
    /// the page automatically (false ⇒ fell back to the border; manual
    /// correction is recommended for an accurate grid/scale).
    public var markersDetected: Bool

    public init(
        shots: [Shot] = [], aimDetected: Bool = false, spec: TargetSpec? = nil,
        warnings: [String] = [], rectifiedImage: CGImage? = nil,
        aimPixel: CGPoint = .zero, pixelsPerInch: Double = 1, imageSize: CGSize = .zero,
        markersDetected: Bool = false
    ) {
        self.shots = shots
        self.aimDetected = aimDetected
        self.spec = spec
        self.warnings = warnings
        self.rectifiedImage = rectifiedImage
        self.aimPixel = aimPixel
        self.pixelsPerInch = pixelsPerInch
        self.imageSize = imageSize
        self.markersDetected = markersDetected
    }

    /// Maps an offset-in-inches to a pixel point in `rectifiedImage`.
    public func pixel(for offsetInches: Vec2) -> CGPoint {
        CGPoint(x: aimPixel.x + offsetInches.x * pixelsPerInch,
                y: aimPixel.y - offsetInches.y * pixelsPerInch)
    }

    /// Maps a pixel point in `rectifiedImage` back to an offset-in-inches.
    public func offset(for pixel: CGPoint) -> Vec2 {
        Vec2((Double(pixel.x) - Double(aimPixel.x)) / pixelsPerInch,
             (Double(aimPixel.y) - Double(pixel.y)) / pixelsPerInch)
    }
}

/// Locates bullet holes in a photographed target using Apple Vision for QR +
/// rectification and a pure-Swift connected-components pass for the holes.
/// Entirely on-device and offline; no Core ML model required.
public enum ShotDetector {

    /// Working resolution for the rectified image (long edge stays ≥ this).
    private static let workingWidth = 1000

    /// `preFlattened`: the image has already been flattened to the target border
    /// by the manual perspective-correction stage, so skip auto-rectification and
    /// span the inner printable area directly.
    public static func detect(in cgImage: CGImage, hint hintSpec: TargetSpec? = nil,
                              preFlattened: Bool = false) -> DetectionResult {
        var warnings: [String] = []

        // 1. Decode the QR for the exact target geometry. The QR is only a
        // convenience/anti-copy marker — when a hint spec is supplied (scanning
        // a target generated in-app) we don't need it, so a torn or shot-through
        // QR still scans fine.
        let decoded = decodeSpec(in: cgImage)
        let spec = decoded ?? hintSpec
        if decoded == nil {
            warnings.append(hintSpec != nil
                ? "Couldn't read the QR code (it may be torn or shot through) — using this target's saved settings."
                : "No SightQuick QR code found — assuming a US Letter target.")
        }
        let paper = spec?.paperSize ?? .letter
        let margin = spec?.marginInches ?? 0.5

        // 2. Flatten the page. Either trust the manual corner correction (already
        // flat to the border → just normalize orientation) or auto-flatten from
        // the 4 corner fiducials (falling back to the page border).
        let rect: CGImage
        let physicalWidthInches: Double
        let markersDetected: Bool
        if preFlattened {
            let base = Bitmap(cgImage: cgImage, maxWidth: workingWidth)?.makeCGImage() ?? cgImage
            let upright = canonicalizeByQR(base)
            // Same border-line crop refinement as the auto path, so a hand-aligned
            // scan spans the identical inner-ink area (drag accuracy stops mattering).
            let s = min(3.0, max(1.0, paper.sizeInches.width / 8.5))
            if let b = Bitmap(cgImage: upright, maxWidth: workingWidth),
               let inner = borderInnerRect(b),
               let refined = b.cropped(inner).makeCGImage() {
                rect = refined
                physicalWidthInches = paper.sizeInches.width - 2 * margin - 0.06 * s
            } else {
                rect = upright
                physicalWidthInches = paper.sizeInches.width - 2 * margin
            }
            markersDetected = true // the user aligned the corners by hand
        } else {
            let r = correctedRectified(cgImage, spec: spec, paper: paper, margin: margin)
            (rect, physicalWidthInches, markersDetected) = (r.image, r.widthInches, r.markers)
            if !markersDetected {
                warnings.append("Couldn't find all four corner markers — align the corners by hand for an accurate grid.")
            }
        }

        // 3. Pull a top-origin RGBA buffer at working resolution.
        guard let buf = Bitmap(cgImage: rect, maxWidth: workingWidth) else {
            return DetectionResult(aimDetected: false, spec: spec,
                                   warnings: warnings + ["Could not read the photo."])
        }
        let pxPerInch = Double(buf.width) / physicalWidthInches
        // Clean re-render for reliable Vision QR detection (used by exclusions).
        let clean = buf.makeCGImage() ?? rect

        // 4. Locate the orange aim dot (origin) as the LARGEST orange blob — not
        // the centroid of all orange, which the orange subtitle text would bias
        // upward (throwing off the grid origin and the elevation clicks). Merge
        // the crosshair-split quadrants back into one disc first.
        let dotBlobs = mergeNearby(
            buf.orangeBlobs(minDiameterPx: 0.10 * pxPerInch, maxDiameterPx: 2.0 * pxPerInch),
            mergeDistPx: 0.7 * pxPerInch)
        let aimBlob = dotBlobs.max { $0.area < $1.area }
        let aimDetected = aimBlob != nil
        let aim: (x: Double, y: Double) = aimBlob.map { (x: $0.cx, y: $0.cy) }
            ?? (x: Double(buf.width) / 2, y: Double(buf.height) / 2)
        if !aimDetected {
            warnings.append("Couldn't find the orange aim dot — using the photo center.")
        }

        // 4b. True scale from a CONSENSUS of redundant printed anchors — border
        // span, corner markers, QR size, and the aim dot (see consensusScale).
        // No single shot-through anchor can skew the virtual MOA/MIL grid.
        let cosmetic = min(3.0, max(1.0, paper.sizeInches.width / 8.5))
        let aimDotInches = ((spec?.isLadder ?? false) ? 0.52 : 0.64) * cosmetic
        let scale = consensusScale(
            buf: buf, clean: clean, spec: spec, paper: paper, margin: margin,
            flattenedToBorder: markersDetected, aimBlob: aimBlob,
            aimDotDiameterInches: aimDotInches)

        // 5. Build exclusion zones: the QR plus the four corner fiducial markers
        // (so a marker near the page edge isn't mistaken for a bullet hole).
        var exclusions = qrExclusions(in: clean, bufWidth: buf.width, bufHeight: buf.height)
        let cw = 0.14 * Double(buf.width), ch = 0.12 * Double(buf.height)
        let fw = Double(buf.width), fh = Double(buf.height)
        exclusions += [
            CGRect(x: 0, y: 0, width: cw, height: ch),
            CGRect(x: fw - cw, y: 0, width: cw, height: ch),
            CGRect(x: 0, y: fh - ch, width: cw, height: ch),
            CGRect(x: fw - cw, y: fh - ch, width: cw, height: ch),
        ]

        // 6. Connected-components over the dark mask, excluding header/footer/
        // border bands and the QR zones.
        let minDiaPx = 0.05 * pxPerInch
        let maxDiaPx = 1.0 * pxPerInch // up to torn arrow holes
        let blobs = buf.darkBlobs(minDiameterPx: minDiaPx, maxDiameterPx: maxDiaPx, exclusions: exclusions)

        // 7. Merge ragged splits, convert to inch offsets from aim.
        let merged = mergeNearby(blobs, mergeDistPx: 0.14 * pxPerInch)
        var shots: [Shot] = merged.map { blob in
            let dx = (blob.cx - aim.x) / scale
            let dy = (aim.y - blob.cy) / scale // up positive
            return Shot(offsetInches: Vec2(dx, dy), confidence: blob.confidence)
        }
        // Stable ordering: nearest-to-aim first.
        shots.sort { $0.offsetInches.magnitude < $1.offsetInches.magnitude }

        if shots.isEmpty { warnings.append("No bullet holes detected — try better lighting or a flatter target.") }

        return DetectionResult(
            shots: shots, aimDetected: aimDetected, spec: spec, warnings: warnings,
            rectifiedImage: buf.makeCGImage(),
            aimPixel: CGPoint(x: aim.x, y: aim.y),
            pixelsPerInch: scale,
            imageSize: CGSize(width: buf.width, height: buf.height),
            markersDetected: markersDetected
        )
    }

    // MARK: - Ladder (multi-dot)

    /// Detects every aim dot and bullet hole on a load-development ladder, in the
    /// rectified image. Holes are returned as absolute pixels; the app clusters
    /// them to dots (and lets the user re-assign). Dots are ordered to match the
    /// printed numerals (reading order).
    public static func detectLadder(in cgImage: CGImage, hint: TargetSpec? = nil) -> LadderDetection {
        var warnings: [String] = []
        let spec = decodeSpec(in: cgImage) ?? hint
        let paper = spec?.paperSize ?? .letter
        let margin = spec?.marginInches ?? 0.5
        // Ladders flatten off the page border (the full crop keeps the bottom-left
        // dot clear of the QR, which the tighter fiducial crop does not). Still
        // gets the clean-image QR + orientation canonicalization. Pass spec: nil
        // to use the border path.
        let cr = correctedRectified(cgImage, spec: nil, paper: paper, margin: margin)
        let rect = cr.image
        guard let buf = Bitmap(cgImage: rect, maxWidth: workingWidth) else {
            return LadderDetection(spec: spec, warnings: warnings + ["Could not read the photo."])
        }
        let clean = buf.makeCGImage() ?? rect
        // Consensus scale (border span + corner markers + QR). The dot anchor is
        // skipped — ladder dots are small and partially shot out by design.
        let pxPerInch = consensusScale(buf: buf, clean: clean, spec: spec, paper: paper,
                                       margin: margin, flattenedToBorder: cr.markers,
                                       aimBlob: nil, aimDotDiameterInches: nil)

        let rows = spec?.ladderRows ?? 0, cols = spec?.ladderCols ?? 0
        // The white aim crosshair splits each orange dot into quadrant blobs, so
        // merge fragments within a dot's diameter back into one center (dots are
        // ≥1" apart, well beyond the merge radius).
        var dots = mergeNearby(
            buf.orangeBlobs(minDiameterPx: 0.08 * pxPerInch, maxDiameterPx: 1.6 * pxPerInch),
            mergeDistPx: 0.7 * pxPerInch
        )
            // The header's orange logo/subtitle live in the top band; ladder dot
            // rows start well below it (~20% down the page).
            .filter { $0.cy > 0.13 * Double(buf.height) }
            .sorted { $0.area > $1.area }
            .map { CGPoint(x: $0.cx, y: $0.cy) }
        if rows * cols > 0 && dots.count > rows * cols { dots = Array(dots.prefix(rows * cols)) }

        let exclusions = qrExclusions(in: clean, bufWidth: buf.width, bufHeight: buf.height)
        // Ladder dots sit near the page edges, so the header/footer bands used for
        // single targets would clip edge-row groups. Skip the bands (the QR is
        // precisely excluded) and instead keep only holes near a detected dot —
        // which drops the header/footer text, border, and corner fiducials.
        let maxHoleDistPx = 1.3 * pxPerInch
        // Grid bounding box (+ a small clearance) — drops header/footer text that
        // sits above/below the dot rows but happens to be within a dot's radius.
        // Work in Double throughout (Blob centers are Double; CGPoint is CGFloat)
        // so the type-checker doesn't choke on implicit CGFloat↔Double mixing.
        let clearPx = 1.0 * pxPerInch   // keep wide edge groups; header/footer are far in the fiducial crop
        let gx: [Double] = dots.map { Double($0.x) }
        let gy: [Double] = dots.map { Double($0.y) }
        let minX = (gx.min() ?? 0) - clearPx, maxX = (gx.max() ?? 0) + clearPx
        let minY = (gy.min() ?? 0) - clearPx, maxY = (gy.max() ?? 0) + clearPx
        let dotsD: [(x: Double, y: Double)] = dots.map { (Double($0.x), Double($0.y)) }
        let darkBlobs = buf.darkBlobs(minDiameterPx: 0.05 * pxPerInch, maxDiameterPx: 1.0 * pxPerInch,
                                      exclusions: exclusions, useBands: false)
        let holeBlobs: [Blob] = mergeNearby(darkBlobs, mergeDistPx: 0.14 * pxPerInch)
        let inBox: [Blob] = holeBlobs.filter { (b: Blob) -> Bool in
            b.cx >= minX && b.cx <= maxX && b.cy >= minY && b.cy <= maxY
        }
        let nearDot: [Blob] = inBox.filter { (b: Blob) -> Bool in
            dotsD.contains { hypot($0.x - b.cx, $0.y - b.cy) <= maxHoleDistPx }
        }
        let holes: [CGPoint] = nearDot.map { CGPoint(x: $0.cx, y: $0.cy) }

        // The image is already upright (orientedRectified), so dots are in printed
        // reading order after this sort.
        dots = orderDots(dots, rows: rows, cols: cols)
        if rows * cols > 0 && dots.count != rows * cols {
            warnings.append("Found \(dots.count) of \(rows * cols) aim dots — check lighting and that the whole sheet is in frame.")
        }
        if dots.isEmpty { warnings.append("No aim dots found.") }

        return LadderDetection(
            rectifiedImage: clean,
            imageSize: CGSize(width: buf.width, height: buf.height),
            pixelsPerInch: pxPerInch, dotPixels: dots, holePixels: holes,
            spec: spec, warnings: warnings
        )
    }

    /// Mirrors a CGImage horizontally and/or vertically (top-left origin).
    static func flippedImage(_ image: CGImage, flipX: Bool, flipY: Bool) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        // Plain draw into this context round-trips the image (identity), so apply
        // an explicit mirror for each requested axis.
        ctx.translateBy(x: flipX ? Double(w) : 0, y: flipY ? Double(h) : 0)
        ctx.scaleBy(x: flipX ? -1 : 1, y: flipY ? -1 : 1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Orders dots into reading order (rows top→bottom, columns left→right) so the
    /// indices match the printed numerals.
    static func orderDots(_ dots: [CGPoint], rows: Int, cols: Int) -> [CGPoint] {
        guard !dots.isEmpty else { return [] }
        if rows > 0, cols > 0, dots.count == rows * cols {
            let byRow = dots.sorted { $0.y < $1.y }
            var ordered: [CGPoint] = []
            for r in 0..<rows {
                ordered += byRow[(r * cols)..<((r + 1) * cols)].sorted { $0.x < $1.x }
            }
            return ordered
        }
        return dots.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    /// QR exclusion zone. Prefer the precisely-detected QR box (padded). Only
    /// fall back to the broad bottom-left safety net when the box isn't found —
    /// the net is otherwise too greedy (it would swallow a ladder's bottom-left
    /// dot and its group).
    static func qrExclusions(in cgImage: CGImage, bufWidth: Int, bufHeight: Int) -> [CGRect] {
        if let qr = detectQRBox(in: cgImage, bufWidth: bufWidth, bufHeight: bufHeight) {
            return [qr.insetBy(dx: -0.04 * Double(bufWidth), dy: -0.02 * Double(bufHeight))]
        }
        // Fallback when the QR can't be read: blank the bottom-left band where the
        // (upright) QR lives. Sized to cover the code even though it's inset right
        // of the corner marker.
        return [CGRect(x: 0, y: 0.78 * Double(bufHeight),
                       width: 0.34 * Double(bufWidth), height: 0.22 * Double(bufHeight))]
    }

    /// Warps an image flat from four user-dragged corners (normalized, top-left
    /// origin, in TL, TR, BR, BL order). Produces an UPRIGHT result so the page
    /// reads right-side-up regardless of whether the QR is legible. Used by the
    /// manual perspective-correction stage.
    public static func flattenToCorners(_ cgImage: CGImage, corners: [CGPoint]) -> CGImage? {
        guard corners.count == 4 else { return nil }
        let w = CGFloat(cgImage.width), h = CGFloat(cgImage.height)
        // CIPerspectiveCorrection uses a bottom-left origin and renders the result
        // vertically mirrored relative to the (top-left) input points, so map each
        // top-left corner to the OPPOSITE vertical CI corner to land upright.
        func ci(_ n: CGPoint) -> CIVector { CIVector(x: n.x * w, y: h - n.y * h) }
        guard let f = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        f.setValue(CIImage(cgImage: cgImage), forKey: kCIInputImageKey)
        f.setValue(ci(corners[0]), forKey: "inputTopLeft")     // TL
        f.setValue(ci(corners[1]), forKey: "inputTopRight")    // TR
        f.setValue(ci(corners[2]), forKey: "inputBottomRight") // BR
        f.setValue(ci(corners[3]), forKey: "inputBottomLeft")  // BL
        guard let out = f.outputImage,
              let result = CIContext(options: nil).createCGImage(out, from: out.extent) else { return nil }
        return result
    }

    /// Flattens + orients the page using the two things Vision detects reliably:
    /// the bold black BORDER rectangle (wide-baseline flatten + known inner-page
    /// scale) and the QR (which corner is bottom-left ⇒ orientation). Returns a
    /// clean, upright raster, the physical width it spans, and whether the border
    /// was found (false ⇒ the photo wasn't flattened; recommend manual correction).
    static func correctedRectified(_ cgImage: CGImage, spec: TargetSpec?, paper: PaperSize, margin: Double) -> (image: CGImage, widthInches: Double, markers: Bool) {
        let (rect, widthInches, found) = rectify(cgImage, paper: paper, margin: margin)
        guard let buf0 = Bitmap(cgImage: rect, maxWidth: workingWidth),
              var clean = buf0.makeCGImage() else { return (rect, widthInches, found) }
        // Targets are portrait; a landscape flatten means the page was sideways
        // in the frame. Rotate a quarter turn — direction chosen so the QR's home
        // corner heads to the bottom-left (QR on the right half ⇒ it sits at the
        // sideways bottom-right ⇒ clockwise brings it home; left half ⇒ counter-
        // clockwise). The 180° QR canonicalization after this absorbs a wrong
        // guess when no QR is readable.
        if clean.width > clean.height {
            let qr = detectQRBox(in: clean, bufWidth: clean.width, bufHeight: clean.height)
            let clockwise = qr.map { $0.midX > Double(clean.width) / 2 } ?? true
            clean = rotated90(clean, clockwise: clockwise) ?? clean
        }
        let upright = canonicalizeByQR(clean)
        // Refine the crop to the PRINTED BORDER by direct line-scan. The
        // rectangle detector often locks onto the paper sheet (or a monitor)
        // rather than the printed border — leaving margin inside the crop and
        // making the assumed physical width (and thus the grid) wrong. The
        // border is a near-full-span dark line on each side of a flattened
        // image, so scanning for it is deterministic; after this crop the image
        // spans exactly the inside of the border ink, the same known size on
        // every scan.
        let s = min(3.0, max(1.0, paper.sizeInches.width / 8.5))
        if let buf1 = Bitmap(cgImage: upright, maxWidth: workingWidth),
           let inner = borderInnerRect(buf1),
           let croppedImg = buf1.cropped(inner).makeCGImage() {
            let innerInkW = paper.sizeInches.width - 2 * margin - 0.06 * s
            return (croppedImg, innerInkW, true)
        }
        return (upright, widthInches, found)
    }

    /// Finds the printed border frame in a flattened, roughly-upright image by
    /// line-scan: each side's border is a dark line spanning most of the image,
    /// so walk the outer band and keep the INNERMOST row/column that is mostly
    /// dark. Returns the rect just inside the border ink, or nil if any side is
    /// missing (image probably isn't flattened or the border is out of frame).
    static func borderInnerRect(_ buf: Bitmap) -> CGRect? {
        let W = buf.width, H = buf.height
        let bandX = Int(0.20 * Double(W)), bandY = Int(0.20 * Double(H))
        let step = 3
        // A sample counts as dark if the line passes within ±1 px of this row/
        // column (perpendicular max-pool): an oblique photo blurs and tilts the
        // far border line so it straddles two pixel lines, each only partially
        // dark on its own.
        typealias LineStats = (frac: Double, span: Double, maxRun: Double)
        func colStats(_ x: Int) -> LineStats {
            var dark = 0, n = 0, first = -1, last = -1, run = 0, maxRun = 0, y = 0
            let x0 = max(0, x - 1), x1 = min(W - 1, x + 1)
            while y < H {
                if buf.luma(x, y) < 0.5 || buf.luma(x0, y) < 0.5 || buf.luma(x1, y) < 0.5 {
                    dark += 1; run += 1; maxRun = max(maxRun, run)
                    if first < 0 { first = y }; last = y
                } else { run = 0 }
                n += 1; y += step
            }
            let span = first < 0 ? 0 : Double(last - first) / Double(max(1, H - 1))
            return (Double(dark) / Double(max(1, n)), span, Double(maxRun) / Double(max(1, n)))
        }
        func rowStats(_ y: Int) -> LineStats {
            var dark = 0, n = 0, first = -1, last = -1, run = 0, maxRun = 0, x = 0
            let y0 = max(0, y - 1), y1 = min(H - 1, y + 1)
            while x < W {
                if buf.luma(x, y) < 0.5 || buf.luma(x, y0) < 0.5 || buf.luma(x, y1) < 0.5 {
                    dark += 1; run += 1; maxRun = max(maxRun, run)
                    if first < 0 { first = x }; last = x
                } else { run = 0 }
                n += 1; x += step
            }
            let span = first < 0 ? 0 : Double(last - first) / Double(max(1, W - 1))
            return (Double(dark) / Double(max(1, n)), span, Double(maxRun) / Double(max(1, n)))
        }
        // A border line spans nearly the whole image AND is either almost
        // entirely dark (frac) or one long CONTIGUOUS dark run (maxRun — a
        // slightly blurred line). Rows of scattered features (footer text + QR +
        // corner markers) can reach frac ~0.5 with pooling but fragment into
        // tiny runs; a line with bullet holes through it keeps frac high.
        func isLine(_ s: LineStats) -> Bool {
            s.span > 0.85 && (s.frac > 0.7 || (s.frac > 0.4 && s.maxRun > 0.5))
        }
        func findEdge(_ values: [Int], inwardStep: Int,
                      _ stats: (Int) -> LineStats) -> Int? {
            var found: Int?
            for v in values where isLine(stats(v)) && stats(v + inwardStep).frac < 0.25 {
                found = v // innermost qualifying line wins
            }
            return found
        }
        let inX = max(8, W / 110), inY = max(8, H / 110)
        guard let l = findEdge(Array(0..<bandX), inwardStep: inX, colStats),
              let r = findEdge(Array(((W - bandX)..<W).reversed()), inwardStep: -inX, colStats),
              let t = findEdge(Array(0..<bandY), inwardStep: inY, rowStats),
              let b = findEdge(Array(((H - bandY)..<H).reversed()), inwardStep: -inY, rowStats),
              r - l > W / 2, b - t > H / 2
        else { return nil }
        return CGRect(x: l + 2, y: t + 2, width: r - l - 3, height: b - t - 3)
    }

    // MARK: - Scale (consensus of anchors)

    /// Pixels-per-inch from a CONSENSUS of every printed feature with known
    /// physical geometry, so no single anchor can skew the virtual MOA/MIL grid:
    ///
    ///  • the page border — the flatten crop spans the known printable area, so
    ///    width AND height each give an estimate,
    ///  • the four corner markers — known center-to-center spans; any two that
    ///    share an edge yield an estimate (up to four more),
    ///  • the QR code — printed at a known size,
    ///  • the orange aim dot — known diameter (area-derived, crosshair-safe).
    ///
    /// The median of the sane estimates wins. Redundancy is the point: a bullet
    /// through any one anchor — even the aim dot, which is exactly where people
    /// shoot — leaves the rest of the consensus intact.
    static func consensusScale(
        buf: Bitmap, clean: CGImage, spec: TargetSpec?, paper: PaperSize, margin: Double,
        flattenedToBorder: Bool, aimBlob: Blob?, aimDotDiameterInches: Double?
    ) -> Double {
        let geom = spec ?? TargetSpec(serial: "", paperSize: paper, marginInches: margin)
        let s = geom.cosmeticScale
        // The refined crop sits just INSIDE the border ink (stroke straddles the
        // margin line by ±0.03·s), so the image spans the inner-ink area.
        let innerW = paper.sizeInches.width - 2 * margin - 0.06 * s
        let innerH = paper.sizeInches.height - 2 * margin - 0.06 * s
        let bootstrap = Double(buf.width) / (flattenedToBorder ? innerW : paper.sizeInches.width)

        var estimates: [Double] = []

        if flattenedToBorder {
            // Border crop spans the inner-ink area on both axes.
            estimates.append(Double(buf.width) / innerW)
            estimates.append(Double(buf.height) / innerH)

            // Corner markers: search a small window at each inner corner of the
            // flattened image (the QR starts further in than the window reaches,
            // so it can never be mistaken for the bottom-left marker).
            let fid = geom.fiducialSizeInches
            // Marker center from the inner-INK edge (0.08·s gap from the margin
            // line, minus the half-stroke the crop already trimmed).
            let insetIn = 0.05 * s + fid / 2
            let spanH = innerW - 2 * insetIn
            let spanV = innerH - 2 * insetIn
            let winPx = 0.58 * s * bootstrap
            let W = Double(buf.width), H = Double(buf.height)
            let cands = buf.markerCandidateBlobs(
                minDiameterPx: 0.55 * fid * bootstrap, maxDiameterPx: 1.45 * fid * bootstrap)
            func corner(_ xr: ClosedRange<Double>, _ yr: ClosedRange<Double>) -> Blob? {
                cands.filter { xr.contains($0.cx) && yr.contains($0.cy) }
                    .max { $0.area < $1.area }
            }
            let tl = corner(0...winPx, 0...winPx)
            let tr = corner((W - winPx)...W, 0...winPx)
            let bl = corner(0...winPx, (H - winPx)...H)
            let br = corner((W - winPx)...W, (H - winPx)...H)
            func span(_ a: Blob?, _ b: Blob?, _ inches: Double) {
                guard let a, let b, inches > 1 else { return }
                estimates.append(hypot(b.cx - a.cx, b.cy - a.cy) / inches)
            }
            span(tl, tr, spanH); span(bl, br, spanH)
            span(tl, bl, spanV); span(tr, br, spanV)
        }

        // The QR prints at a known size (0.9·cosmetic-scale inches; the CI
        // generator adds no quiet zone, so Vision's box matches the printed size).
        if let qr = detectQRBox(in: clean, bufWidth: buf.width, bufHeight: buf.height) {
            estimates.append((qr.width + qr.height) / 2 / (0.9 * s))
        }

        // Aim dot diameter from AREA: the white crosshair splits the dot into
        // quarters, so the merged blob's bounding box lies — its summed area ≈ πr².
        if let a = aimBlob, let dotIn = aimDotDiameterInches, dotIn > 0.1 {
            estimates.append(2 * (a.area / Double.pi).squareRoot() / dotIn)
        }

        // Median of the sane candidates (each within a sane factor of the
        // bootstrap, guarding against a mis-locked blob or stray rectangle).
        let sane = estimates.filter { $0 > bootstrap * 0.6 && $0 < bootstrap * 1.6 }.sorted()
        guard !sane.isEmpty else { return bootstrap }
        let mid = sane.count / 2
        return sane.count % 2 == 1 ? sane[mid] : (sane[mid - 1] + sane[mid]) / 2
    }

    /// Flips a (already-flattened) image until the QR sits bottom-left, so the
    /// result is upright regardless of how the sheet was photographed.
    static func canonicalizeByQR(_ clean: CGImage) -> CGImage {
        let w = Double(clean.width), h = Double(clean.height)
        guard let qr = detectQRBox(in: clean, bufWidth: clean.width, bufHeight: clean.height) else {
            return clean
        }
        // A flattened photo of a printed page can never be MIRRORED (perspective
        // preserves handedness), so the only legal correction here is a 180° turn
        // — QR diagonally opposite its home corner (top-right instead of bottom-
        // left). A single-axis flip would mirror the page; sideways cases are
        // handled by the 90° rotation step before this.
        guard qr.midX > w / 2, qr.midY < h / 2 else { return clean }
        return flippedImage(clean, flipX: true, flipY: true) ?? clean
    }

    /// Rotates a quarter turn. Pin-tested: clockwise sends a visual top-left
    /// corner to the top-right.
    static func rotated90(_ image: CGImage, clockwise: Bool) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(
            data: nil, width: h, height: w, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.translateBy(x: Double(h) / 2, y: Double(w) / 2)
        ctx.rotate(by: clockwise ? -.pi / 2 : .pi / 2)
        ctx.draw(image, in: CGRect(x: -Double(w) / 2, y: -Double(h) / 2, width: Double(w), height: Double(h)))
        return ctx.makeImage()
    }

    /// A detected finder pattern: its center and outer side length (pixels).
    struct Finder { var center: CGPoint; var size: Double }

    /// Detects the four corner FINDER patterns (nested concentric squares) and
    /// warps the page flat from their centers (homography). Orientation comes from
    /// the markers themselves — the smaller bottom-right marker is the key — so the
    /// QR is never needed to orient. Returns the upright image + its inch width, or
    /// nil if four finders weren't found.
    static func fiducialRectify(_ cgImage: CGImage, spec: TargetSpec) -> (CGImage, Double)? {
        guard let buf = Bitmap(cgImage: cgImage, maxWidth: workingWidth),
              let src = buf.makeCGImage() else { return nil }
        let w = Double(buf.width), h = Double(buf.height)
        let diag = hypot(w, h)

        // Collect the four corner markers: three LARGE finder patterns + one LARGE
        // solid square (the size filter rejects the QR's own smaller finders and
        // text). We only need their four corner positions for the homography —
        // orientation is fixed afterward by the QR (caller). The markers give the
        // crop AND the exact scale (their physical span is known).
        let minSz = 0.018 * diag, maxSz = 0.16 * diag
        var markers = detectFinders(buf, minSizePx: minSz, maxSizePx: maxSz).map(\.center)
        markers += buf.solidSquareBlobs(minDiameterPx: minSz, maxDiameterPx: maxSz).map { CGPoint(x: $0.cx, y: $0.cy) }
        // Drop anything inside the QR (its own finder patterns look like markers).
        if let qr = detectQRBox(in: src, bufWidth: buf.width, bufHeight: buf.height) {
            let box = qr.insetBy(dx: -0.03 * w, dy: -0.03 * h)
            markers = markers.filter { !box.contains($0) }
        }
        markers = spread(markers, minGap: 0.12 * diag)
        guard markers.count >= 4 else { return nil }

        // The four most corner-ward markers, ordered TL, TR, BR, BL by image
        // position (good enough to flatten; the QR step then sets true orientation).
        let imgCorners = [CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0),
                          CGPoint(x: w, y: h), CGPoint(x: 0, y: h)]
        var pts: [CGPoint] = []
        for corner in imgCorners {
            guard let best = markers.filter({ p in !pts.contains(where: { $0 == p }) })
                .min(by: { hypot($0.x - corner.x, $0.y - corner.y) < hypot($1.x - corner.x, $1.y - corner.y) })
            else { return nil }
            pts.append(best)
        }
        for i in 0..<4 {
            for j in (i + 1)..<4 where hypot(pts[i].x - pts[j].x, pts[i].y - pts[j].y) < 0.2 * diag {
                return nil
            }
        }

        let norm = pts.map { CGPoint(x: $0.x / w, y: $0.y / h) }
        guard let clean = flattenToCorners(src, corners: norm) else { return nil }
        return (clean, Double(spec.fiducialSpanInches.width))
    }

    /// De-duplicates near-coincident points (keeps the first of each cluster).
    private static func spread(_ pts: [CGPoint], minGap: Double) -> [CGPoint] {
        var out: [CGPoint] = []
        for p in pts where !out.contains(where: { hypot($0.x - p.x, $0.y - p.y) < minGap }) {
            out.append(p)
        }
        return out
    }

    /// Finds finder patterns: a square dark RING (annulus) with a solid dark
    /// CENTER inside it — the concentric nested-square structure. `minSizePx`/
    /// `maxSizePx` bound the ring's outer side; the center is ~3/7 of that.
    static func detectFinders(_ buf: Bitmap, minSizePx: Double, maxSizePx: Double) -> [Finder] {
        let diag = hypot(Double(buf.width), Double(buf.height))
        // Candidate range starts small so the (3/7-size) solid centers are caught.
        let blobs = buf.markerCandidateBlobs(minDiameterPx: 0.004 * diag, maxDiameterPx: maxSizePx)
        func fill(_ b: Blob) -> Double { b.area / max(1, b.width * b.height) }
        let rings = blobs.filter { b in
            let r = max(b.width, b.height)
            let f = fill(b)
            return f >= 0.25 && f <= 0.72 && r >= minSizePx && r <= maxSizePx
        }
        let centers = blobs.filter { fill($0) >= 0.6 }
        var finders: [Finder] = []
        for ring in rings {
            let r = max(ring.width, ring.height)
            // A solid center blob near the ring's centroid, clearly smaller than it.
            if centers.contains(where: { c in
                hypot(c.cx - ring.cx, c.cy - ring.cy) < 0.25 * r && max(c.width, c.height) < 0.6 * r
            }) {
                finders.append(Finder(center: CGPoint(x: ring.cx, y: ring.cy), size: r))
            }
        }
        return finders
    }

    // MARK: - QR

    /// The raw QR string on a target, if any — lets the app tell a counterfeit
    /// (a `SQV1.` token that fails verification) from "no SightQuick code".
    public static func readQRToken(in cgImage: CGImage) -> String? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])
        return (request.results ?? []).compactMap { $0.payloadStringValue }.first
    }

    static func decodeSpec(in cgImage: CGImage) -> TargetSpec? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])
        for obs in request.results ?? [] {
            if let payload = obs.payloadStringValue, let spec = try? TargetSerial.decode(payload) {
                return spec
            }
        }
        return nil
    }

    /// The QR's bounding box in working-buffer (top-left origin) pixels, or nil
    /// if no QR is found. Run on the rectified image so it lines up with blobs.
    static func detectQRBox(in cgImage: CGImage, bufWidth: Int, bufHeight: Int) -> CGRect? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])
        guard let obs = (request.results ?? []).first else { return nil }
        let b = obs.boundingBox // normalized, bottom-left origin
        return CGRect(
            x: b.minX * Double(bufWidth),
            y: (1 - b.maxY) * Double(bufHeight), // flip to top-left origin
            width: b.width * Double(bufWidth),
            height: b.height * Double(bufHeight)
        )
    }

    // MARK: - Rectification

    /// Returns the perspective-corrected image and the physical width (inches)
    /// it represents. Falls back to the original image (full page) when no
    /// border rectangle is found.
    /// Flattens off the page border. Returns the corrected image, the physical
    /// width (inches) it spans, and whether the border rectangle was actually
    /// found (false ⇒ the original image is returned as-is, scale unreliable).
    static func rectify(_ cgImage: CGImage, paper: PaperSize, margin: Double) -> (image: CGImage, widthInches: Double, found: Bool) {
        let ci = CIImage(cgImage: cgImage)
        let aspect = paper.sizeInches.width / paper.sizeInches.height

        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = Float(min(aspect, 1 / aspect) * 0.7)
        request.maximumAspectRatio = Float(max(aspect, 1 / aspect) * 1.3)
        request.minimumSize = 0.4
        request.maximumObservations = 8
        request.quadratureTolerance = 25

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])

        let candidates = request.results ?? []
        guard !candidates.isEmpty else {
            return (cgImage, paper.sizeInches.width, false)
        }
        // Pick the BOLD BLACK printed border, not the largest rectangle. On real
        // paper the largest rectangle is usually the sheet's edge (or, in a photo
        // of a screen, the monitor/window) — flattening to that leaves the printed
        // border inset and the scale wrong. Score each candidate by how dark its
        // perimeter is (the printed border is black ink on white) and prefer a
        // clearly-dark one; fall back to the largest if none stands out.
        let obs: VNRectangleObservation = {
            guard let probe = Bitmap(cgImage: cgImage, maxWidth: 700) else {
                return candidates.max(by: { area($0) < area($1) })!
            }
            func perimeterLuma(_ o: VNRectangleObservation) -> Double {
                let corners = [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft]
                var sum = 0.0, n = 0.0
                for i in 0..<4 {
                    let a = corners[i], b = corners[(i + 1) % 4]
                    for t in stride(from: 0.0, through: 1.0, by: 0.05) {
                        let nx = a.x + (b.x - a.x) * t
                        let ny = a.y + (b.y - a.y) * t
                        let px = Int((nx * Double(probe.width)).rounded())
                        let py = Int(((1 - ny) * Double(probe.height)).rounded()) // bottom-left → top-origin
                        guard px >= 0, px < probe.width, py >= 0, py < probe.height else { continue }
                        sum += probe.luma(px, py); n += 1
                    }
                }
                return n > 0 ? sum / n : 1.0
            }
            let scored = candidates.map { (o: $0, dark: perimeterLuma($0), area: area($0)) }
            // Among clearly dark-bordered rectangles, take the largest; else largest overall.
            let darkOnes = scored.filter { $0.dark < 0.5 }
            if let best = darkOnes.max(by: { $0.area < $1.area }) { return best.o }
            return scored.max(by: { $0.area < $1.area })!.o
        }()

        let e = ci.extent
        func denorm(_ p: CGPoint) -> CGPoint { CGPoint(x: e.minX + p.x * e.width, y: e.minY + p.y * e.height) }
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else {
            return (cgImage, paper.sizeInches.width, false)
        }
        filter.setValue(ci, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgPoint: denorm(obs.topLeft)), forKey: "inputTopLeft")
        filter.setValue(CIVector(cgPoint: denorm(obs.topRight)), forKey: "inputTopRight")
        filter.setValue(CIVector(cgPoint: denorm(obs.bottomRight)), forKey: "inputBottomRight")
        filter.setValue(CIVector(cgPoint: denorm(obs.bottomLeft)), forKey: "inputBottomLeft")

        guard let output = filter.outputImage,
              let corrected = CIContext(options: nil).createCGImage(output, from: output.extent)
        else {
            return (cgImage, paper.sizeInches.width, false)
        }
        // The detected rectangle is the bold border ⇒ the corrected image spans
        // the printable (inner) area, a known physical size.
        let innerWidth = paper.sizeInches.width - 2 * margin
        return (corrected, innerWidth, true)
    }

    private static func area(_ o: VNRectangleObservation) -> CGFloat {
        let w = hypot(o.topRight.x - o.topLeft.x, o.topRight.y - o.topLeft.y)
        let h = hypot(o.topLeft.x - o.bottomLeft.x, o.topLeft.y - o.bottomLeft.y)
        return w * h
    }

    // MARK: - Blob merging

    static func mergeNearby(_ blobs: [Blob], mergeDistPx: Double) -> [Blob] {
        var result: [Blob] = []
        for blob in blobs.sorted(by: { $0.area > $1.area }) {
            if let i = result.firstIndex(where: {
                hypot($0.cx - blob.cx, $0.cy - blob.cy) < mergeDistPx
            }) {
                result[i] = result[i].combined(with: blob)
            } else {
                result.append(blob)
            }
        }
        return result
    }
}

/// A connected dark region — a candidate bullet hole.
struct Blob {
    var cx: Double
    var cy: Double
    var area: Double
    var width: Double
    var height: Double

    /// Roundness-based confidence (1 = perfectly round, scaled by fill).
    var confidence: Double {
        let aspect = width > 0 && height > 0 ? min(width, height) / max(width, height) : 0
        let fill = (width * height) > 0 ? min(1, area / (width * height * (.pi / 4))) : 0
        return max(0.3, min(1, 0.5 * aspect + 0.5 * fill))
    }

    func combined(with other: Blob) -> Blob {
        let total = area + other.area
        let nx = (cx * area + other.cx * other.area) / total
        let ny = (cy * area + other.cy * other.area) / total
        return Blob(
            cx: nx, cy: ny, area: total,
            width: max(width, other.width), height: max(height, other.height)
        )
    }
}

/// Top-origin RGBA pixel buffer with the image-analysis primitives the detector
/// needs. (Row 0 = top of the image.)
struct Bitmap {
    let width: Int
    let height: Int
    var pixels: [UInt8] // RGBA8, row-major, top origin

    init(width: Int, height: Int, pixels: [UInt8]) {
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// A copy of the given (top-origin) pixel rect, clamped to bounds.
    func cropped(_ rect: CGRect) -> Bitmap {
        let x0 = max(0, Int(rect.minX)), y0 = max(0, Int(rect.minY))
        let x1 = min(width, Int(rect.maxX)), y1 = min(height, Int(rect.maxY))
        let w = max(1, x1 - x0), h = max(1, y1 - y0)
        var out = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            let src = ((y + y0) * width + x0) * 4
            out.replaceSubrange(y * w * 4 ..< y * w * 4 + w * 4, with: pixels[src ..< src + w * 4])
        }
        return Bitmap(width: w, height: h, pixels: out)
    }

    /// Upper bound on a working buffer's height (≈ 4× the usual page height).
    static let maxHeight = 6000

    init?(cgImage: CGImage, maxWidth: Int) {
        // Bound the height too: a freakishly tall image would otherwise allocate
        // width × height × 4 bytes at full height (maxWidth only limits the width).
        let scale = min(1.0, Double(maxWidth) / Double(cgImage.width),
                        Double(Bitmap.maxHeight) / Double(max(1, cgImage.height)))
        let w = max(1, Int((Double(cgImage.width) * scale).rounded()))
        let h = max(1, Int((Double(cgImage.height) * scale).rounded()))
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let ok = data.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(
                data: raw.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            // A CGBitmapContext stores row 0 at the top of the raster in memory,
            // matching CGImage's own layout — drawing without a coordinate flip
            // gives a true top-origin buffer (row 0 = visual top). This makes
            // Bitmap(cgImage:) → makeCGImage() an identity round-trip, so the
            // detector's "up = +y" convention and the displayed/overlaid image
            // stay in agreement (no accidental vertical flips downstream).
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        self.width = w
        self.height = h
        self.pixels = data
    }

    /// A CGImage of this (top-origin) buffer, suitable for SwiftUI display.
    func makeCGImage() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height,
            bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }

    @inline(__always) func rgb(_ x: Int, _ y: Int) -> (r: Double, g: Double, b: Double) {
        let i = (y * width + x) * 4
        return (Double(pixels[i]) / 255, Double(pixels[i + 1]) / 255, Double(pixels[i + 2]) / 255)
    }

    @inline(__always) func luma(_ x: Int, _ y: Int) -> Double {
        let c = rgb(x, y)
        return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
    }

    @inline(__always) func isOrange(_ x: Int, _ y: Int) -> Bool {
        let c = rgb(x, y)
        return c.r > 0.55 && c.g > 0.18 && c.g < 0.62 && c.b < 0.40 && (c.r - c.g) > 0.15 && (c.r - c.b) > 0.30
    }

    /// Centroid of the orange aim dot, or nil if too few orange pixels.
    func orangeCentroid() -> (x: Double, y: Double)? {
        var sx = 0.0, sy = 0.0, n = 0.0
        let step = max(1, width / 600) // subsample for speed
        for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) where isOrange(x, y) {
                sx += Double(x); sy += Double(y); n += 1
            }
        }
        guard n > 20 else { return nil }
        return (sx / n, sy / n)
    }

    /// Dark connected components — bullet holes. Header/footer/border bands and
    /// `exclusions` (e.g. the QR) are skipped.
    func darkBlobs(minDiameterPx: Double, maxDiameterPx: Double, exclusions: [CGRect] = [],
                   useBands: Bool = true) -> [Blob] {
        connectedBlobs(minDiameterPx: minDiameterPx, maxDiameterPx: maxDiameterPx,
                       exclusions: exclusions, useBands: useBands) { [self] x, y in
            luma(x, y) < 0.38 && !isOrange(x, y)
        }
    }

    /// Orange connected components — the printed aim dot(s). Used to locate every
    /// dot on a ladder target.
    func orangeBlobs(minDiameterPx: Double, maxDiameterPx: Double) -> [Blob] {
        connectedBlobs(minDiameterPx: minDiameterPx, maxDiameterPx: maxDiameterPx,
                       exclusions: [], useBands: false) { [self] x, y in
            isOrange(x, y)
        }
    }

    /// Solid, roughly-square dark blobs — the corner fiducial markers. Scans the
    /// whole frame (no border/band insets) since markers can sit near the photo's
    /// edge, then keeps only compact, well-filled squares.
    /// All square-ish dark blobs (any fill) across the whole frame — candidates
    /// for finder-pattern rings and their solid centers.
    func markerCandidateBlobs(minDiameterPx: Double, maxDiameterPx: Double) -> [Blob] {
        connectedBlobs(minDiameterPx: minDiameterPx, maxDiameterPx: maxDiameterPx,
                       exclusions: [], useBands: false, inset: false) { [self] x, y in
            luma(x, y) < 0.52
        }
        .filter { min($0.width, $0.height) / max($0.width, $0.height) >= 0.55 }
    }

    func solidSquareBlobs(minDiameterPx: Double, maxDiameterPx: Double) -> [Blob] {
        // A higher dark threshold than bullet-hole detection so the markers are
        // still found on dim / low-contrast (e.g. greenish indoor) photos where
        // "black" reads as mid-gray.
        connectedBlobs(minDiameterPx: minDiameterPx, maxDiameterPx: maxDiameterPx,
                       exclusions: [], useBands: false, inset: false) { [self] x, y in
            luma(x, y) < 0.52
        }
        .filter { b in
            let aspect = min(b.width, b.height) / max(b.width, b.height)
            let fill = b.area / (b.width * b.height)
            return aspect >= 0.55 && fill >= 0.5
        }
    }

    private func connectedBlobs(minDiameterPx: Double, maxDiameterPx: Double,
                                exclusions: [CGRect], useBands: Bool, inset: Bool = true,
                                match: (Int, Int) -> Bool) -> [Blob] {
        let topBand = useBands ? Int(0.12 * Double(height)) : 0
        let bottomBand = useBands ? Int(0.88 * Double(height)) : height
        let borderX = inset ? Int(0.04 * Double(width)) : 0
        let borderY = inset ? Int(0.03 * Double(height)) : 0

        var visited = [Bool](repeating: false, count: width * height)
        var blobs: [Blob] = []
        let minArea = max(4.0, .pi / 4 * minDiameterPx * minDiameterPx * 0.4)
        let maxArea = .pi / 4 * maxDiameterPx * maxDiameterPx * 2.0

        @inline(__always) func dark(_ x: Int, _ y: Int) -> Bool { match(x, y) }
        @inline(__always) func allowed(_ x: Int, _ y: Int) -> Bool {
            guard x >= borderX, x < width - borderX,
                  y >= max(topBand, borderY), y < min(bottomBand, height - borderY)
            else { return false }
            let p = CGPoint(x: Double(x), y: Double(y))
            for e in exclusions where e.contains(p) { return false }
            return true
        }

        var stack: [Int] = []
        stack.reserveCapacity(2048)
        for sy in 0..<height {
            for sx in 0..<width {
                let start = sy * width + sx
                if visited[start] || !allowed(sx, sy) || !dark(sx, sy) { continue }
                // Flood fill this component.
                var area = 0.0, cx = 0.0, cy = 0.0
                var minX = sx, maxX = sx, minY = sy, maxY = sy
                stack.removeAll(keepingCapacity: true)
                stack.append(start)
                visited[start] = true
                while let idx = stack.popLast() {
                    let x = idx % width, y = idx / width
                    area += 1; cx += Double(x); cy += Double(y)
                    if x < minX { minX = x }; if x > maxX { maxX = x }
                    if y < minY { minY = y }; if y > maxY { maxY = y }
                    let neighbors = [idx - 1, idx + 1, idx - width, idx + width]
                    let xs = [x - 1, x + 1, x, x]
                    let ys = [y, y, y - 1, y + 1]
                    for k in 0..<4 {
                        let nx = xs[k], ny = ys[k]
                        if nx < 0 || nx >= width || ny < 0 || ny >= height { continue }
                        let n = neighbors[k]
                        if visited[n] || !allowed(nx, ny) || !dark(nx, ny) { continue }
                        visited[n] = true
                        stack.append(n)
                    }
                }
                let bw = Double(maxX - minX + 1), bh = Double(maxY - minY + 1)
                let dia = max(bw, bh)
                guard area >= minArea, area <= maxArea,
                      dia >= minDiameterPx, dia <= maxDiameterPx else { continue }
                blobs.append(Blob(cx: cx / area, cy: cy / area, area: area, width: bw, height: bh))
            }
        }
        return blobs
    }
}
