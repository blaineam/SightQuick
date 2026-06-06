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

    public init(
        shots: [Shot] = [], aimDetected: Bool = false, spec: TargetSpec? = nil,
        warnings: [String] = [], rectifiedImage: CGImage? = nil,
        aimPixel: CGPoint = .zero, pixelsPerInch: Double = 1, imageSize: CGSize = .zero
    ) {
        self.shots = shots
        self.aimDetected = aimDetected
        self.spec = spec
        self.warnings = warnings
        self.rectifiedImage = rectifiedImage
        self.aimPixel = aimPixel
        self.pixelsPerInch = pixelsPerInch
        self.imageSize = imageSize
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

    public static func detect(in cgImage: CGImage, hint hintSpec: TargetSpec? = nil) -> DetectionResult {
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

        // 2. Rectify off the page border. Returns the image plus the physical
        // width (inches) that it spans.
        let (rect, physicalWidthInches) = rectify(cgImage, paper: paper, margin: margin)

        // 3. Pull a top-origin RGBA buffer at working resolution.
        guard let buf = Bitmap(cgImage: rect, maxWidth: workingWidth) else {
            return DetectionResult(aimDetected: false, spec: spec,
                                   warnings: warnings + ["Could not read the photo."])
        }
        let pxPerInch = Double(buf.width) / physicalWidthInches

        // 4. Locate the orange aim dot (origin).
        let dot = buf.orangeCentroid()
        let aimDetected = dot != nil
        let aim = dot ?? (Double(buf.width) / 2, Double(buf.height) / 2)
        if dot == nil {
            warnings.append("Couldn't find the orange aim dot — using the photo center.")
        }

        // 5. Build QR exclusion zones so the QR's dark modules aren't mistaken
        // for bullet holes. Two layers:
        //   • the QR's detected bounding box (precise, padded), and
        //   • the bottom-left corner where the QR is always printed — a safety
        //     net that still works if the QR is torn/shot through and Vision
        //     can't resolve its box. The aim point is centered, so a real
        //     grouping never lands in this corner.
        var exclusions: [CGRect] = []
        if let qr = detectQRBox(in: rect, bufWidth: buf.width, bufHeight: buf.height) {
            let padX = 0.04 * Double(buf.width), padY = 0.02 * Double(buf.height)
            exclusions.append(qr.insetBy(dx: -padX, dy: -padY))
        }
        exclusions.append(CGRect(
            x: 0, y: 0.80 * Double(buf.height),
            width: 0.25 * Double(buf.width), height: 0.20 * Double(buf.height)))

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
            imageSize: CGSize(width: buf.width, height: buf.height)
        )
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
        filter.setValue(ci, forKey: kCIInputImageKey)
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

    /// Dark connected components within the central region (header/footer/border
    /// bands and any `exclusions` rects — e.g. the QR — excluded), filtered by
    /// hole-sized bounding boxes.
    func darkBlobs(minDiameterPx: Double, maxDiameterPx: Double, exclusions: [CGRect] = []) -> [Blob] {
        let threshold = 0.38
        // Exclusion bands (fractions of the image).
        let topBand = Int(0.12 * Double(height))
        let bottomBand = Int(0.88 * Double(height))
        let borderX = Int(0.06 * Double(width))
        let borderY = Int(0.05 * Double(height))

        var visited = [Bool](repeating: false, count: width * height)
        var blobs: [Blob] = []
        let minArea = max(4.0, .pi / 4 * minDiameterPx * minDiameterPx * 0.4)
        let maxArea = .pi / 4 * maxDiameterPx * maxDiameterPx * 2.0

        @inline(__always) func dark(_ x: Int, _ y: Int) -> Bool {
            luma(x, y) < threshold && !isOrange(x, y)
        }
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
