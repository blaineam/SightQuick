import SwiftUI
import VisionKit
import PhotosUI
import SightKit

struct ScanView: View {
    let sessionID: UUID

    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var sessions

    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var captured: CapturedImage?
    @State private var isDetecting = false
    @State private var result: DetectionResult?
    @State private var showReview = false

    private var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        NavigationStack {
            ZStack {
                ScrollView {
                    VStack(spacing: 18) {
                        instructions
                        captureButton(
                            "Scan with Camera", "camera.viewfinder",
                            "Take one photo, then line up the corners.",
                            disabled: !cameraAvailable
                        ) { showCamera = true }

                        PhotosPicker(selection: $photoItem, matching: .images) {
                            CaptureLabel(title: "Choose a Photo", icon: "photo.on.rectangle",
                                         subtitle: "Pick an existing photo of your target.")
                        }
                        .buttonStyle(.plain)

                        captureButton("Try a Sample", "wand.and.stars",
                                      "See how detection works with a demo target.") {
                            loadSample()
                        }
                    }
                    .padding()
                }

                if isDetecting {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    ProgressView("Reading shots…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .navigationTitle("Scan Target")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $showReview) {
                if let result {
                    ReviewView(sessionID: sessionID, result: result) { dismiss() }
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                showCamera = false
                if let image { captured = CapturedImage(image: image) }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $captured) { item in
            PerspectiveCorrectView(image: item.image) { flat in
                captured = nil
                detect(flat, preFlattened: true)
            } onCancel: {
                captured = nil
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await loadPicked(item) }
        }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Photograph your target").font(.headline)
            Text("Snap one photo with all four corners in frame. Next you'll drag the corners onto the target's border so SightQuick can flatten it precisely.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sqCard()
    }

    private func captureButton(_ title: String, _ icon: String, _ subtitle: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CaptureLabel(title: title, icon: icon, subtitle: subtitle)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    // MARK: - Detection

    /// `preFlattened`: the image already came through the manual corner-correction
    /// stage; the sample (flat) goes through auto-rectification instead.
    private func detect(_ cg: CGImage, preFlattened: Bool) {
        let spec = sessions.session(id: sessionID)?.targetSpec
        isDetecting = true
        Task.detached(priority: .userInitiated) {
            let detection = ShotDetector.detect(in: cg, hint: spec, preFlattened: preFlattened)
            await MainActor.run {
                isDetecting = false
                result = detection
                showReview = true
            }
        }
    }

    private func loadPicked(_ item: PhotosPickerItem) async {
        if let data = try? await item.loadTransferable(type: Data.self),
           let image = UIImage(data: data) {
            captured = CapturedImage(image: image.uprightCGImageWrapped())
        }
        photoItem = nil
    }

    private func loadSample() {
        if let url = Bundle.main.url(forResource: "sample-target", withExtension: "png"),
           let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            // Route through the same corner-correction stage as a real capture so
            // it lands upright and correctly scaled (the auto-rectifier degrades
            // the QR on an already-flat image and can't recover orientation).
            captured = CapturedImage(image: image)
        }
    }
}

/// Identifiable wrapper so a captured frame can drive a `fullScreenCover(item:)`.
struct CapturedImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// A tappable capture-option row.
private struct CaptureLabel: View {
    let title: String
    let icon: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(.sqOrange).frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold()).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
        }
        .sqCard()
    }
}

/// Wraps VisionKit's document camera for a clean, auto-cropped page capture.
struct DocumentScanner: UIViewControllerRepresentable {
    let onScan: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: (UIImage?) -> Void
        init(onScan: @escaping (UIImage?) -> Void) { self.onScan = onScan }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onScan(scan.pageCount > 0 ? scan.imageOfPage(at: 0) : nil)
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onScan(nil)
        }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onScan(nil)
        }
    }
}
