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
                        } else {
                            row("Scan with Camera", "camera.viewfinder", "Photograph the coded range target.",
                                disabled: !VNDocumentCameraViewController.isSupported) { showCamera = true }
                        }
                        PhotosPicker(selection: $photoItem, matching: .images) {
                            OptionRow(title: "Choose a Photo", icon: "photo.on.rectangle", subtitle: "Pick a photo of the range target.")
                        }.buttonStyle(.plain)
                        row("Try a Sample", "wand.and.stars", "Activate a demo range target.") { loadSample() }
                    }
                    .padding()
                }
                if busy {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    ProgressView("Checking target…").padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .navigationTitle("Activate Range Target")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } } }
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

    private func loadSample() {
        if let url = Bundle.main.url(forResource: "vendor-sample", withExtension: "png"),
           let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            Task { await handle(image, isSample: true) }
        }
    }

    // MARK: - Activation logic

    /// `isSample` is the bundled demo target — it must never claim, hit CloudKit,
    /// or record a forgery; it just shows the activation flow working.
    private func handle(_ image: UIImage, isSample: Bool = false) async {
        guard let cg = image.cgImage else { return }
        let token = ShotDetector.readQRToken(in: cg)
        // Accept both the legacy (SQV1) and compact (SQV2) vendor token formats.
        let looksVendor = token.map { $0.hasPrefix("SQV1.") || $0.hasPrefix("SQV2.") } ?? false
        guard let token, looksVendor else {
            alert = ActivateAlert(title: "Not a Range Target",
                                  message: "No SightQuick range-target code found. Move closer so the QR fills more of the frame, or use “Choose a Photo”. Targets must be purchased from a SightQuick vendor.")
            return
        }
        await handleToken(token, isSample: isSample)
    }

    /// Shared activation from a verified-format vendor token, whether it came from
    /// the live scanner or a still photo.
    private func handleToken(_ token: String, isSample: Bool = false) async {
        busy = true
        defer { busy = false }

        // Verify the signature offline.
        let spec: TargetSpec
        do {
            spec = try TargetSerial.decode(token)
        } catch {
            // A SightQuick vendor token that fails verification. The bundled demo
            // should never be a forgery — only real scans are penalized.
            if isSample {
                alert = ActivateAlert(title: "Sample Unavailable",
                                      message: "Couldn't read the demo target on this build.")
            } else {
                let n = forgeryGuard.recordForgery()
                alert = forgeryAlert(.counterfeit, count: n)
            }
            return
        }

        // The demo sample: show it works, but don't claim or hit CloudKit.
        if isSample {
            openOrCreateSession(from: spec)
            return
        }

        // Already activated on this device → just open its session.
        if vendorLedger.isClaimed(spec.serial) {
            openOrCreateSession(from: spec)
            return
        }

        // Optional online void/duplicate check.
        let verdict = await cloudTrust.verifyAndClaim(serial: spec.serial, vendorID: spec.vendorID)
        switch verdict {
        case .voided:
            let n = forgeryGuard.recordForgery()
            await cloudTrust.recordAbuse(serial: spec.serial, vendorID: spec.vendorID, reason: ForgeryReason.voided.rawValue)
            alert = forgeryAlert(.voided, count: n)
        case .duplicate:
            let n = forgeryGuard.recordForgery()
            await cloudTrust.recordAbuse(serial: spec.serial, vendorID: spec.vendorID, reason: ForgeryReason.duplicate.rawValue)
            alert = forgeryAlert(.duplicate, count: n)
        case .ok:
            vendorLedger.claim(spec.serial)
            openOrCreateSession(from: spec)
        case .unknown:
            // Offline (or CloudKit not yet deployed): activate now, verify later.
            vendorLedger.claim(spec.serial)
            cloudTrust.enqueue(serial: spec.serial, vendorID: spec.vendorID)
            openOrCreateSession(from: spec)
        }
    }

    private func openOrCreateSession(from spec: TargetSpec) {
        if let existing = sessions.sessions.first(where: { $0.serial == spec.serial }) {
            dismiss(); router.push(.session(existing.id)); return
        }
        let vendorName = spec.vendorID.map { "Range target · \($0)" } ?? "Range target"
        let session = ZeroingSession(
            serial: spec.serial, paperSize: spec.paperSize, system: spec.system,
            createdAt: Date(), profile: profiles.selected, title: vendorName,
            origin: .vendor, vendorID: spec.vendorID)
        sessions.upsert(session)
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
