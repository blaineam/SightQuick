import SwiftUI
import Vision
import CoreImage
import UIKit

/// Manual perspective-correction stage shown after capturing a single target
/// frame. Four draggable corner handles (auto-seeded from the detected page
/// rectangle) let the shooter snap the grid flat to the target's border, then
/// the frame is warped flat for detection.
struct PerspectiveCorrectView: View {
    let image: UIImage
    let onConfirm: (CGImage) -> Void
    let onCancel: () -> Void

    // Corners in normalized image coordinates (top-left origin): TL, TR, BR, BL.
    @State private var corners: [CGPoint] = [
        CGPoint(x: 0.12, y: 0.12), CGPoint(x: 0.88, y: 0.12),
        CGPoint(x: 0.88, y: 0.88), CGPoint(x: 0.12, y: 0.88),
    ]
    @State private var seeded = false

    private let space = "perspCanvas"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                canvas
                footer
            }
            .background(Color.black)
            .navigationTitle("Line Up the Target")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { onCancel() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { autoDetect() } label: { Label("Auto", systemImage: "wand.and.stars") }
                }
            }
            .onAppear { if !seeded { autoDetect(); seeded = true } }
        }
    }

    private var header: some View {
        Text("Drag the four corners onto the target's black border.")
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.85))
            .multilineTextAlignment(.center)
            .padding(.vertical, 10)
    }

    private var canvas: some View {
        GeometryReader { geo in
            let fit = ImageFit(imageSize: image.size, container: geo.size)
            ZStack(alignment: .topLeading) {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: fit.drawn.width, height: fit.drawn.height)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                // Quad outline.
                Path { p in
                    let pts = corners.map { fit.view($0) }
                    p.move(to: pts[0])
                    for i in 1..<4 { p.addLine(to: pts[i]) }
                    p.closeSubpath()
                }
                .stroke(Color.sqOrange, lineWidth: 2)
                .allowsHitTesting(false)
                // Draggable corner handles.
                ForEach(0..<4, id: \.self) { i in
                    handle(at: fit.view(corners[i]))
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
                                .onChanged { v in corners[i] = fit.normalized(v.location) }
                        )
                }
            }
            .coordinateSpace(name: space)
        }
        .clipped()
    }

    private func handle(at point: CGPoint) -> some View {
        ZStack {
            Circle().fill(Color.sqOrange.opacity(0.25)).frame(width: 44, height: 44)
            Circle().stroke(Color.sqOrange, lineWidth: 2).frame(width: 44, height: 44)
            Circle().fill(Color.sqOrange).frame(width: 8, height: 8)
        }
        .position(point)
    }

    private var footer: some View {
        Button { confirm() } label: {
            Text("Use This Frame").bold()
                .frame(maxWidth: .infinity).padding()
                .background(Color.sqOrange, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .padding()
    }

    // MARK: - Auto-detect & warp

    private func autoDetect() {
        guard let cg = image.cgImage else { return }
        let req = VNDetectRectanglesRequest()
        req.minimumSize = 0.3
        req.maximumObservations = 8
        req.quadratureTolerance = 30
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        guard let o = (req.results ?? []).max(by: {
            $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height
        }) else { return }
        // Vision is normalized with a bottom-left origin → flip y to top-left.
        func tl(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: 1 - p.y) }
        corners = [tl(o.topLeft), tl(o.topRight), tl(o.bottomRight), tl(o.bottomLeft)]
    }

    private func confirm() {
        guard let cg = image.cgImage else { onCancel(); return }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        func ci(_ n: CGPoint) -> CIVector { CIVector(x: n.x * w, y: h - n.y * h) } // top-left → CI bottom-left
        guard let f = CIFilter(name: "CIPerspectiveCorrection") else { onConfirm(cg); return }
        f.setValue(CIImage(cgImage: cg), forKey: kCIInputImageKey)
        f.setValue(ci(corners[0]), forKey: "inputTopLeft")
        f.setValue(ci(corners[1]), forKey: "inputTopRight")
        f.setValue(ci(corners[2]), forKey: "inputBottomRight")
        f.setValue(ci(corners[3]), forKey: "inputBottomLeft")
        guard let out = f.outputImage,
              let result = CIContext(options: nil).createCGImage(out, from: out.extent) else {
            onConfirm(cg); return
        }
        // CIPerspectiveCorrection yields a vertically-mirrored result; the user
        // dragged the corners in upright (TL/TR/BR/BL) order, so flipping it
        // vertically lands the page upright (QR back to bottom-left).
        onConfirm(flippedVertically(result) ?? result)
    }

    private func flippedVertically(_ image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}

/// Aspect-fit transform between normalized image coords and view points.
private struct ImageFit {
    let drawn: CGSize
    let origin: CGPoint

    init(imageSize: CGSize, container: CGSize) {
        let s = imageSize.width > 0 && imageSize.height > 0
            ? min(container.width / imageSize.width, container.height / imageSize.height) : 1
        drawn = CGSize(width: imageSize.width * s, height: imageSize.height * s)
        origin = CGPoint(x: (container.width - drawn.width) / 2, y: (container.height - drawn.height) / 2)
    }

    func view(_ n: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + n.x * drawn.width, y: origin.y + n.y * drawn.height)
    }

    func normalized(_ p: CGPoint) -> CGPoint {
        guard drawn.width > 0, drawn.height > 0 else { return .zero }
        return CGPoint(x: min(max((p.x - origin.x) / drawn.width, 0), 1),
                       y: min(max((p.y - origin.y) / drawn.height, 0), 1))
    }
}

/// Single-shot camera (one frame, no multi-page document flow).
struct CameraPicker: UIViewControllerRepresentable {
    let onCapture: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onCapture: onCapture) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCapture: (UIImage?) -> Void
        init(onCapture: @escaping (UIImage?) -> Void) { self.onCapture = onCapture }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onCapture((info[.originalImage] as? UIImage)?.uprightCGImageWrapped())
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onCapture(nil) }
    }
}

extension UIImage {
    /// Redraws into an upright (.up orientation) image so `cgImage`/`size` agree.
    func uprightCGImageWrapped() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
