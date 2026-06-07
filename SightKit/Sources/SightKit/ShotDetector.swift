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
            rect = canonicalizeByQR(base)
            physicalWidthInches = paper.sizeInches.width - 2 * margin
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
            let dx = (blob.cx - aim.x) / pxPerInch
            let dy = (aim.y - blob.cy) / pxPerInch // up positive
            return Shot(offsetInches: Vec2(dx, dy), confidence: blob.confidence)
        }
        // Stable ordering: nearest-to-aim first.
        shots.sort { $0.offsetInches.magnitude < $1.offsetInches.magnitude }

        if shots.isEmpty { warnings.append("No bullet holes detected — try better lighting or a flatter target.") }

        return DetectionResult(
            shots: shots, aimDetected: aimDetected, spec: spec, warnings: warnings,
            rectifiedImage: buf.makeCGImage(),
            aimPixel: CGPoint(x: aim.x, y: aim.y),
            pixelsPerInch: pxPerInch,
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
        let (rect, physicalWidthInches) = (cr.image, cr.widthInches)
        guard let buf = Bitmap(cgImage: rect, maxWidth: workingWidth) else {
            return LadderDetection(spec: spec, warnings: warnings + ["Could not read the photo."])
        }
        let pxPerInch = Double(buf.width) / physicalWidthInches
        let clean = buf.makeCGImage() ?? rect

        let rows = spec?.ladderRows ?? 0, cols = spec?.ladderCols ?? 0
        // The white aim crosshair splits each orange dot into quadrant blobs, so
        // merge fragments within a dot's diameter back into one center (dots are
        // ≥1" apart, well beyond the merge radius).
        var dots = mergeNearby(
            buf.orangeBlobs(minDiameterPx: 0.08 * pxPerInch, maxDiameterPx: 1.6 * pxPerInch),
            mergeDistPx: 0.7 * pxPerInch
        )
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

    /// Best-available rectification: prefer the AR-style 4-corner-fiducial
    /// homography (most accurate — wide baseline markers), falling back to the
    /// page-border rectangle. Both are then oriented upright via the QR corner.
    /// Returns a clean, upright raster plus the physical width (inches) it spans.
    static func correctedRectified(_ cgImage: CGImage, spec: TargetSpec?, paper: PaperSize, margin: Double) -> (image: CGImage, widthInches: Double, markers: Bool) {
        // Primary: the four corner markers give an upright flatten AND an exact
        // scale (their physical spacing is known) — crop-invariant, no manual step.
        if let spec, let (img, widthInches) = fiducialRectify(cgImage, spec: spec) {
            return (canonicalizeByQR(img), widthInches, true)
        }
        // Fallback: flatten off the page border, oriented by the QR.
        let (rect, widthInches) = rectify(cgImage, paper: paper, margin: margin)
        guard let buf0 = Bitmap(cgImage: rect, maxWidth: workingWidth),
              let clean = buf0.makeCGImage() else { return (rect, widthInches, false) }
        return (canonicalizeByQR(clean), widthInches, false)
    }

    /// Flips a (already-flattened) image until the QR sits bottom-left, so the
    /// result is upright regardless of how the sheet was photographed.
    static func canonicalizeByQR(_ clean: CGImage) -> CGImage {
        let w = Double(clean.width), h = Double(clean.height)
        guard let qr = detectQRBox(in: clean, bufWidth: clean.width, bufHeight: clean.height) else {
            return clean
        }
        let flipX = qr.midX > w / 2          // QR should be on the left
        let flipY = qr.midY < h / 2          // QR should be at the bottom (large y)
        guard flipX || flipY else { return clean }
        return flippedImage(clean, flipX: flipX, flipY: flipY) ?? clean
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
    static func rectify(_ cgImage: CGImage, paper: PaperSize, margin: Double) -> (CGImage, Double) {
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

        guard let obs = (request.results ?? [])
            .max(by: { area($0) < area($1) })
        else {
            return (cgImage, paper.sizeInches.width)
        }

        let e = ci.extent
        func denorm(_ p: CGPoint) -> CGPoint { CGPoint(x: e.minX + p.x * e.width, y: e.minY + p.y * e.height) }
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else {
            return (cgImage, paper.sizeInches.width)
        }
        filter.setValue(CIVector(cgPoint: denorm(obs.topLeft)), forKey: "inputTopLeft")
        filter.setValue(CIVector(cgPoint: denorm(obs.topRight)), forKey: "inputTopRight")
        filter.setValue(CIVector(cgPoint: denorm(obs.bottomRight)), forKey: "inputBottomRight")
        filter.setValue(CIVector(cgPoint: denorm(obs.bottomLeft)), forKey: "inputBottomLeft")

        guard let output = filter.outputImage,
              let corrected = CIContext(options: nil).createCGImage(output, from: output.extent)
        else {
            return (cgImage, paper.sizeInches.width)
        }
        // The detected rectangle is the bold border ⇒ the corrected image spans
        // the printable (inner) area.
        let innerWidth = paper.sizeInches.width - 2 * margin
        return (corrected, innerWidth)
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

    init?(cgImage: CGImage, maxWidth: Int) {
        let scale = min(1.0, Double(maxWidth) / Double(cgImage.width))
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
            // Flip so buffer row 0 is the top of the image.
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: 1, y: -1)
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
