import SwiftUI
import UIKit
import SightKit

/// PDF export, AirPrint, and share-sheet helpers for printable targets.
enum TargetExport {

    static func pdfURL(for spec: TargetSpec) -> URL? {
        guard let data = try? TargetGenerator.makePDF(spec: spec) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SightQuick-\(spec.shortSerial).pdf")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    @MainActor
    static func print(spec: TargetSpec) {
        guard let data = try? TargetGenerator.makePDF(spec: spec) else { return }
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = "SightQuick Target \(spec.shortSerial)"
        let controller = UIPrintInteractionController.shared
        controller.printInfo = info
        controller.printingItem = data
        controller.present(animated: true, completionHandler: nil)
    }
}

/// A UIKit share sheet wrapper.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension Image {
    init(cgImage: CGImage) {
        self.init(uiImage: UIImage(cgImage: cgImage))
    }
}
