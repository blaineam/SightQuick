import SwiftUI
import VisionKit
import PhotosUI
import SightKit

/// Capture flow for a multi-dot load-development ladder. Mirrors `ScanView` but
/// runs `ShotDetector.detectLadder` and hands off to `LadderReviewView`.
struct LadderScanView: View {
    let ladderID: UUID

    @Environment(\.dismiss) private var dismiss
    @Environment(LadderStore.self) private var ladders

    @State private var showCamera = false
    @State private var photoItem: PhotosPickerItem?
    @State private var isDetecting = false
    @State private var detection: LadderDetection?
    @State private var showReview = false

    var body: some View {
        NavigationStack {
            ZStack {
                ScrollView {
                    VStack(spacing: 18) {
                        instructions
                        captureButton(
                            "Scan with Camera", "camera.viewfinder",
                            "Best results — auto-crops the page.",
                            disabled: !VNDocumentCameraViewController.isSupported
                        ) { showCamera = true }
                        .accessibilityIdentifier("ladderScan.camera")

                        PhotosPicker(selection: $photoItem, matching: .images) {
                            CaptureRow(title: "Choose a Photo", icon: "photo.on.rectangle",
                                       subtitle: "Pick an existing photo of your ladder.")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ladderScan.photo")

                        captureButton("Try a Sample", "wand.and.stars",
                                      "See how detection works with a demo ladder.") {
                            loadSample()
                        }
                        .accessibilityIdentifier("ladderScan.sample")
                    }
                    .padding()
                }
                if isDetecting {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    ProgressView("Reading groups…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("ladderScan.progress")
                }
            }
            .navigationTitle("Scan Ladder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("ladderScan.cancel")
                }
            }
            .navigationDestination(isPresented: $showReview) {
                if let detection {
                    LadderReviewView(ladderID: ladderID, detection: detection) { dismiss() }
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            DocumentScanner { image in
                showCamera = false
                if let image { detect(image) }
            }
            .ignoresSafeArea()
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task { await loadPicked(item) }
        }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Photograph your ladder").font(.headline)
            Text("Fill the frame with the page and keep all four corners visible. SightQuick straightens it, finds every dot, and groups your shots automatically.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sqCard()
    }

    private func captureButton(_ title: String, _ icon: String, _ subtitle: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CaptureRow(title: title, icon: icon, subtitle: subtitle)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    // MARK: - Detection

    private func detect(_ image: UIImage) {
        guard let cg = image.cgImage else { return }
        let spec = ladders.ladder(id: ladderID)?.targetSpec
        isDetecting = true
        Task.detached(priority: .userInitiated) {
            let result = ShotDetector.detectLadder(in: cg, hint: spec)
            await MainActor.run {
                isDetecting = false
                detection = result
                showReview = true
            }
        }
    }

    private func loadPicked(_ item: PhotosPickerItem) async {
        if let data = try? await item.loadTransferable(type: Data.self),
           let image = UIImage(data: data) {
            detect(image)
        }
        photoItem = nil
    }

    private func loadSample() {
        if let url = Bundle.main.url(forResource: "sample-ladder", withExtension: "png"),
           let data = try? Data(contentsOf: url),
           let image = UIImage(data: data) {
            detect(image)
        }
    }
}

/// A tappable capture-option row (ladder flow).
private struct CaptureRow: View {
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
