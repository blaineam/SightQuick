import SwiftUI
import SightKit

/// Confirm/edit shot-to-dot assignment for a load-development ladder. Holes are
/// clustered to the nearest dot; the user can add, drag (auto-reassigns), or
/// delete. Confirm writes one `ShotGroup` per dot back to the `LadderSession`.
struct LadderReviewView: View {
    let ladderID: UUID
    let detection: LadderDetection
    let onDone: () -> Void

    @Environment(LadderStore.self) private var ladders

    @State private var holes: [HoleMark]
    @State private var selectedID: UUID?

    private let canvasSpace = "ladderCanvas"
    private let maxAssignInches = 3.0

    init(ladderID: UUID, detection: LadderDetection, onDone: @escaping () -> Void) {
        self.ladderID = ladderID
        self.detection = detection
        self.onDone = onDone
        let dots = detection.dotPixels
        let ppi = detection.pixelsPerInch
        let assigned = detection.holePixels.map { hole -> HoleMark in
            HoleMark(pixel: hole, dot: Self.nearestDot(to: hole, dots: dots, maxDist: 3.0 * ppi))
        }
        _holes = State(initialValue: assigned)
    }

    private var dotCount: Int { detection.dotPixels.count }
    private var firedDots: Int { Set(holes.compactMap(\.dot)).count }

    var body: some View {
        VStack(spacing: 0) {
            header
            canvas
            footer
        }
        .navigationTitle("Confirm Groups")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if selectedID != nil {
                    Button(role: .destructive) { deleteSelected() } label: { Image(systemName: "trash") }
                        .accessibilityIdentifier("ladderReview.delete")
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("\(holes.count) shots · \(firedDots) of \(dotCount) dots")
                .font(.headline)
                .accessibilityIdentifier("ladderReview.header")
            Text("Tap to add • drag onto a dot to reassign • select then delete")
                .font(.caption).foregroundStyle(.secondary)
            if let warning = detection.warnings.first {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2).foregroundStyle(.orange)
                    .multilineTextAlignment(.center).padding(.top, 2)
            }
        }
        .padding(.vertical, 8)
    }

    private var canvas: some View {
        GeometryReader { geo in
            let fit = LadderFit(imageSize: detection.imageSize, container: geo.size)
            ZStack(alignment: .topLeading) {
                if let cg = detection.rectifiedImage {
                    Image(cgImage: cg)
                        .resizable()
                        .frame(width: fit.drawn.width, height: fit.drawn.height)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                ForEach(Array(detection.dotPixels.enumerated()), id: \.offset) { i, dot in
                    dotMarker(index: i, at: fit.view(dot))
                }
                ForEach(holes) { hole in
                    holeMarker(hole, fit: fit)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture(coordinateSpace: .named(canvasSpace))
                    .onEnded { value in addHole(at: value.location, fit: fit) }
            )
        }
        .coordinateSpace(name: canvasSpace)
        .background(Color(white: 0.12))
        .clipped()
        .accessibilityIdentifier("ladderReview.canvas")
    }

    private func dotMarker(index: Int, at point: CGPoint) -> some View {
        ZStack {
            Circle().fill(dotColor(index).opacity(0.25)).frame(width: 30, height: 30)
            Circle().strokeBorder(dotColor(index), lineWidth: 1.5).frame(width: 30, height: 30)
            Text("\(index + 1)").font(.caption2.bold()).foregroundStyle(.white)
        }
        .position(point)
        .allowsHitTesting(false)
    }

    private func holeMarker(_ hole: HoleMark, fit: LadderFit) -> some View {
        let point = fit.view(hole.pixel)
        let color = hole.dot.map(dotColor) ?? .gray
        let isSelected = hole.id == selectedID
        return Circle()
            .stroke(isSelected ? Color.yellow : color, lineWidth: 2.5)
            .background(Circle().fill(color.opacity(0.3)))
            .frame(width: 22, height: 22)
            .position(point)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(canvasSpace))
                    .onChanged { value in
                        selectedID = hole.id
                        moveHole(hole.id, to: value.location, fit: fit)
                    }
            )
    }

    private var footer: some View {
        Button { confirm() } label: {
            Text(firedDots == 0 ? "No groups detected" : "Save \(firedDots) Group\(firedDots == 1 ? "" : "s")")
                .bold().frame(maxWidth: .infinity).padding()
                .background(firedDots == 0 ? Color.gray : Color.sqOrange,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(firedDots == 0)
        .accessibilityIdentifier("ladderReview.save")
        .padding()
    }

    // MARK: - Editing

    private func addHole(at viewPoint: CGPoint, fit: LadderFit) {
        guard let pixel = fit.pixel(viewPoint) else { return }
        let dot = Self.nearestDot(to: pixel, dots: detection.dotPixels, maxDist: maxAssignInches * detection.pixelsPerInch)
        let mark = HoleMark(pixel: pixel, dot: dot)
        holes.append(mark)
        selectedID = mark.id
    }

    private func moveHole(_ id: UUID, to viewPoint: CGPoint, fit: LadderFit) {
        guard let pixel = fit.pixel(viewPoint),
              let i = holes.firstIndex(where: { $0.id == id }) else { return }
        holes[i].pixel = pixel
        holes[i].dot = Self.nearestDot(to: pixel, dots: detection.dotPixels, maxDist: maxAssignInches * detection.pixelsPerInch)
    }

    private func deleteSelected() {
        guard let id = selectedID else { return }
        holes.removeAll { $0.id == id }
        selectedID = nil
    }

    private func confirm() {
        guard var ladder = ladders.ladder(id: ladderID) else { onDone(); return }
        for i in ladder.dots.indices {
            guard i < detection.dotPixels.count else { continue }
            let dotPixel = detection.dotPixels[i]
            let shots = holes.filter { $0.dot == i }.map {
                Shot(offsetInches: detection.offsetInches(hole: $0.pixel, dot: dotPixel), confidence: 1)
            }
            ladder.dots[i].shots = shots
        }
        ladders.upsert(ladder)
        onDone()
    }

    // MARK: - Helpers

    private func dotColor(_ index: Int) -> Color {
        Color(hue: Double(index) / Double(max(dotCount, 1)), saturation: 0.75, brightness: 0.95)
    }

    static func nearestDot(to pixel: CGPoint, dots: [CGPoint], maxDist: Double) -> Int? {
        var best: Int?
        var bestDist = maxDist
        for (i, dot) in dots.enumerated() {
            let d = hypot(Double(pixel.x - dot.x), Double(pixel.y - dot.y))
            if d <= bestDist { bestDist = d; best = i }
        }
        return best
    }
}

/// A detected/added hole with its current pixel and nearest-dot assignment.
private struct HoleMark: Identifiable {
    let id = UUID()
    var pixel: CGPoint
    var dot: Int?
}

/// Aspect-fit transform between image pixels and view points.
private struct LadderFit {
    let scale: CGFloat
    let origin: CGPoint
    let drawn: CGSize

    init(imageSize: CGSize, container: CGSize) {
        let s = imageSize.width > 0 && imageSize.height > 0
            ? min(container.width / imageSize.width, container.height / imageSize.height)
            : 1
        scale = s
        drawn = CGSize(width: imageSize.width * s, height: imageSize.height * s)
        origin = CGPoint(x: (container.width - drawn.width) / 2,
                         y: (container.height - drawn.height) / 2)
    }

    func view(_ pixel: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + pixel.x * scale, y: origin.y + pixel.y * scale)
    }

    func pixel(_ view: CGPoint) -> CGPoint? {
        guard scale > 0 else { return nil }
        return CGPoint(x: (view.x - origin.x) / scale, y: (view.y - origin.y) / scale)
    }
}
