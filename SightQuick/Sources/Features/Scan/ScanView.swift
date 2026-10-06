import SwiftUI
import VisionKit
import PhotosUI
import SightKit

struct ScanView: View {
    let sessionID: UUID

    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var sessions

    @State private var showCamera = false        // auto-detect capture
    @State private var showManualCamera = false  // explicit manual-align capture
    @State private var photoItem: PhotosPickerItem?
    @State private var captured: CapturedImage?  // drives the manual corner stage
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
                            "One photo — corners detected automatically.",
                            disabled: !cameraAvailable
                        ) { showCamera = true }
                        .accessibilityIdentifier("scan.camera")

                        PhotosPicker(selection: $photoItem, matching: .images) {
                            CaptureLabel(title: "Choose a Photo", icon: "photo.on.rectangle",
                                         subtitle: "Pick an existing photo of your target.")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("scan.photo")

                        captureButton("Align Corners by Hand", "hand.draw",
                                      "Manual override if auto-detect struggles.",
                                      disabled: !cameraAvailable) { showManualCamera = true }
                            .accessibilityIdentifier("scan.manual")

                        captureButton("Try a Sample", "wand.and.stars",
                                      "See how detection works with a demo target.") {
                            loadSample()
                        }
                        .accessibilityIdentifier("scan.sample")
                    }
                    .padding()
                }

                if isDetecting {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    ProgressView("Reading shots…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("scan.progress")
                }
            }
            .navigationTitle("Scan Target")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("scan.cancel")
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
                if let image { autoDetect(image) }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showManualCamera) {
            CameraPicker { image in
                showManualCamera = false
                if let image { captured = CapturedImage(image: image) }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $captured) { item in
            PerspectiveCorrectView(image: item.image) { flat in
                captured = nil
                detectManual(flat)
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
            Text("Snap one photo with all four corner markers in frame — SightQuick flattens and scales it automatically. If a marker is missed, you'll line up the corners by hand.")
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

    /// Auto path: flatten + scale from the four corner markers. If they aren't all
    /// found, drop into the manual corner-correction stage with the same photo.
    private func autoDetect(_ image: UIImage) {
        let upright = image.uprightCGImageWrapped()
        guard let cg = upright.cgImage else { return }
        let spec = sessions.session(id: sessionID)?.targetSpec
        isDetecting = true
        Task.detached(priority: .userInitiated) {
            let detection = ShotDetector.detect(in: cg, hint: spec, preFlattened: false)
            await MainActor.run {
                isDetecting = false
                if detection.markersDetected {
                    result = detection
                    showReview = true
                } else {
                    captured = CapturedImage(image: upright) // fall back to manual
                }
            }
        }
    }

    /// Manual path: the user aligned the corners; the image is already flat.
    private func detectManual(_ cg: CGImage) {
        let spec = sessions.session(id: sessionID)?.targetSpec
        isDetecting = true
        Task.detached(priority: .userInitiated) {
            let detection = ShotDetector.detect(in: cg, hint: spec, preFlattened: true)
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
            autoDetect(image)
        }
        photoItem = nil
    }

    private func loadSample() {
        if let url = Bundle.main.url(forResource: "sample-target", withExtension: "png"),
           let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            #if DEBUG
            // UI tests: reach the manual corner stage, which otherwise needs a
            // real camera capture (or a failed auto-detect).
            if LaunchConfig.uiTestManualAlign { captured = CapturedImage(image: image); return }
            #endif
            autoDetect(image) // markers present → auto; demonstrates the real flow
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
