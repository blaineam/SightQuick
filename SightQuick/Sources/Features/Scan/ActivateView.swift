import SwiftUI
import PhotosUI
import VisionKit
import SightKit

/// Activates a vendor/range target: read its QR, verify the Ed25519 signature
/// offline, optionally check CloudKit (void/duplicate), then create a free
/// session — or flag a forgery and escalate the lockout.
struct ActivateView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Router.self) private var router
    @Environment(SessionStore.self) private var sessions
    @Environment(ProfileStore.self) private var profiles
    @Environment(VendorLedger.self) private var vendorLedger
    @Environment(ForgeryGuard.self) private var forgeryGuard
    @Environment(CloudKitTrust.self) private var cloudTrust

    @State private var showCamera = false
    @State private var showLiveScanner = false
    @State private var photoItem: PhotosPickerItem?
    @State private var busy = false
    @State private var alert: ActivateAlert?

    var body: some View {
        NavigationStack {
            ZStack {
                ScrollView {
                    VStack(spacing: 18) {
                        intro
                        if QRCodeScanner.isAvailable {
                            row("Scan QR with Camera", "qrcode.viewfinder", "Point at the target's QR code to activate.") { showLiveScanner = true }
                                .accessibilityIdentifier("activate.camera")
                        } else {
                            row("Scan with Camera", "camera.viewfinder", "Photograph the coded range target.",
                                disabled: !VNDocumentCameraViewController.isSupported) { showCamera = true }
                                .accessibilityIdentifier("activate.camera")
                        }
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            OptionRow(title: "Choose a Photo", icon: "photo.on.rectangle", subtitle: "Pick a photo of the range target.")
                        }.buttonStyle(.plain)
                        .accessibilityIdentifier("activate.photo")
                        row("Try a Sample", "wand.and.stars", "Activate a demo range target.") { loadSample() }
                            .accessibilityIdentifier("activate.sample")
                    }
                    .padding()
                }
                if busy {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    ProgressView("Checking target…").padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("activate.progress")
                }
            }
            .navigationTitle("Activate Range Target")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("activate.cancel")
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                DocumentScanner { image in
                    showCamera = false
                    if let image { Task { await handle(image) } }
                }.ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $showLiveScanner) {
                ZStack {
                    QRCodeScanner(
                        onCode: { token in
                            showLiveScanner = false
                            Task { await handleToken(token) }
                        },
                        onCancel: { showLiveScanner = false }
                    )
                    .ignoresSafeArea()
                    VStack {
                        HStack {
                            Button("Cancel") { showLiveScanner = false }
                                .padding(12).background(.regularMaterial, in: Capsule())
                            Spacer()
                        }
                        Spacer()
                        Text("Point at the target's QR code")
                            .font(.subheadline).padding(10)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .padding()
                }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        await handle(image)
                    }
                    photoItem = nil
                }
            }
            .alert(item: $alert) { a in
                Alert(title: Text(a.title), message: Text(a.message), dismissButton: .default(Text("OK")) {
                    if a.dismissFlow { dismiss() }
                })
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Bought a SightQuick target at a range?").font(.headline)
            Text("Scan it to activate — no credit needed. It locks to this device and works fully offline.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sqCard()
    }

    private func row(_ t: String, _ i: String, _ s: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { OptionRow(title: t, icon: i, subtitle: s) }
            .buttonStyle(.plain).disabled(disabled).opacity(disabled ? 0.5 : 1)
    }

    /// The bundled demo range target. UI tests can swap in the plain zeroing
    /// sample (no vendor QR) to reach "Not a Range Target".
    private var sampleResource: String {
        #if DEBUG
        if LaunchConfig.uiTestActivateImage == "target" { return "sample-target" }
        #endif
        return "vendor-sample"
    }

    private func loadSample() {
        if let url = Bundle.main.url(forResource: sampleResource, withExtension: "png"),
           let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            Task { await handle(image, isSample: true) }
        }
    }

    // MARK: - Activation logic

    /// `isSample` is the bundled demo target — it must never claim, hit CloudKit,
    /// or record a forgery; it just shows the activation flow working.
    private func handle(_ image: UIImage, isSample: Bool = false) async {
        guard let cg = image.cgImage else { return }
        let token = Self.resolveToken(ShotDetector.readQRToken(in: cg), isSample: isSample)
        // Accept both the legacy (SQV1) and compact (SQV2) vendor token formats.
        let looksVendor = token.map { $0.hasPrefix("SQV1.") || $0.hasPrefix("SQV2.") } ?? false
        guard let token, looksVendor else {
            alert = ActivateAlert(title: "Not a Range Target",
                                  message: "No SightQuick range-target code found. Move closer so the QR fills more of the frame, or use “Choose a Photo”. Targets must be purchased from a SightQuick vendor.")
            return
        }
        await handleToken(token, isSample: isSample)
    }

    /// The token read from the photo. DEBUG UI tests only: Vision can't read
    /// barcodes in the iOS 27 simulator, so a test may supply the bundled
    /// sample's token (`-SQUITestVendorToken`); it still goes through the full
    /// offline signature check. Never applies to a real (non-sample) scan.
    private static func resolveToken(_ read: String?, isSample: Bool) -> String? {
        #if DEBUG
        if read == nil, isSample, let supplied = LaunchConfig.uiTestVendorToken { return supplied }
        #endif
        return read
    }

    /// Shared activation from a verified-format vendor token, whether it came from
    /// the live scanner or a still photo. The decision logic lives in
    /// `VendorActivation`; this maps its outcome to navigation / alerts.
    private func handleToken(_ token: String, isSample: Bool = false) async {
        busy = true
        defer { busy = false }

        let activation = VendorActivation(forgeryGuard: forgeryGuard, vendorLedger: vendorLedger, cloudTrust: cloudTrust)
        switch await activation.activate(token: token, isSample: isSample) {
        case .open(let spec):
            openOrCreateSession(from: spec)
        case .sampleUnavailable:
            alert = ActivateAlert(title: "Sample Unavailable",
                                  message: "Couldn't read the demo target on this build.")
        case .forgery(let reason, let count):
            alert = forgeryAlert(reason, count: count)
        }
    }

    private func openOrCreateSession(from spec: TargetSpec) {
        let session = VendorActivation.openOrCreateSession(for: spec, in: sessions, profile: profiles.selected)
        dismiss(); router.push(.session(session.id))
    }

    private func forgeryAlert(_ reason: ForgeryReason, count: Int) -> ActivateAlert {
        var msg = reason.message
        if forgeryGuard.isLocked {
            msg += "\n\nScanning and generating are locked for \(forgeryGuard.lockoutText)."
        }
        return ActivateAlert(title: reason.title, message: msg)
    }
}

struct ActivateAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var dismissFlow: Bool = false
}

private struct OptionRow: View {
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
