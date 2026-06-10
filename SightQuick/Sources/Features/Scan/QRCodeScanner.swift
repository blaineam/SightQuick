import SwiftUI
import VisionKit

/// A live QR scanner for activating range targets. Unlike a single still photo,
/// `DataScannerViewController` locks onto the code across many video frames — far
/// more reliable for a small printed QR (or one shown on a screen) at a distance.
/// Calls `onCode` once with the first SightQuick vendor token it recognizes.
struct QRCodeScanner: UIViewControllerRepresentable {
    /// Called with the recognized QR string (already filtered to SightQuick tokens).
    let onCode: (String) -> Void
    /// Called when the user cancels without a scan.
    let onCancel: () -> Void

    /// Whether live scanning is usable on this device (camera + Neural Engine).
    static var isAvailable: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: true,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        context.coordinator.scanner = scanner
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {
        try? controller.startScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        weak var scanner: DataScannerViewController?
        private var fired = false
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        private func consider(_ items: [RecognizedItem]) {
            guard !fired else { return }
            for case let .barcode(code) in items {
                guard let s = code.payloadStringValue else { continue }
                // Only fire on a SightQuick vendor token — ignore stray QR codes
                // so the scanner keeps looking instead of bailing on the wrong one.
                if s.hasPrefix("SQV1.") || s.hasPrefix("SQV2.") {
                    fired = true
                    scanner?.stopScanning()
                    onCode(s)
                    return
                }
            }
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            consider(addedItems)
        }
        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            consider(updatedItems)
        }
    }
}
