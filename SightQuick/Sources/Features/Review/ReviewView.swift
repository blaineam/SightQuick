import SwiftUI
import SightKit

struct ReviewView: View {
    let sessionID: UUID
    let result: DetectionResult
    let onDone: () -> Void

    @Environment(SessionStore.self) private var sessions

    @State private var shots: [Shot]
    @State private var selectedID: UUID?
    @State private var gridUnit: GridUnit = .none

    private let canvasSpace = "reviewCanvas"

    init(sessionID: UUID, result: DetectionResult, onDone: @escaping () -> Void) {
        self.sessionID = sessionID
        self.result = result
        self.onDone = onDone
        _shots = State(initialValue: result.shots)
    }

    private var profile: Profile { sessions.session(id: sessionID)?.profile ?? .default }
    private var system: MeasurementSystem { sessions.session(id: sessionID)?.system ?? .imperial }

    /// Virtual grid choices, sized to the profile at scan time. The profile's own
    /// click value (e.g. ½ MOA) leads so one square = one click.
    private var gridOptions: [GridUnit] {
        let length: GridUnit = system == .metric ? .centimeters : .inches
        if profile.discipline == .archery { return [.none, length] }
        let cv = profile.clickValue
        // Lead with the profile's own unit + click value, but offer BOTH MOA and
        // MIL so either can be overlaid regardless of the scope's turret unit.
        var opts: [GridUnit] = [.none]
        opts.append(profile.clickUnit == .mil ? .mil(cv) : .moa(cv))
        opts += [.moa(1), .moa(0.5), .moa(0.25), .mil(1), .mil(0.5), .mil(0.1)]
        opts.append(length)
        var seen = Set<GridUnit>()
        return opts.filter { seen.insert($0).inserted }
    }
    /// Default grid = one square per click, matching the rifle profile.
    private var defaultGridUnit: GridUnit {
        switch profile.discipline {
        case .archery: return system == .metric ? .centimeters : .inches
        case .rifle, .pistol: return profile.clickUnit == .mil ? .mil(profile.clickValue) : .moa(profile.clickValue)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            canvas
            footer
        }
        .navigationTitle("Confirm Shots")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if selectedID != nil {
                    Button(role: .destructive) { deleteSelected() } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityIdentifier("review.delete")
                } else {
                    gridMenu
                }
            }
        }
        .onAppear { if gridUnit == .none { gridUnit = defaultGridUnit } }
    }

    private var gridMenu: some View {
        Menu {
            ForEach(gridOptions, id: \.self) { unit in
                Button {
                    gridUnit = unit
                } label: {
                    if unit == gridUnit {
                        Label(unit.menuName, systemImage: "checkmark")
                    } else {
                        Text(unit.menuName)
                    }
                }
            }
        } label: {
            Image(systemName: "grid")
        }
        .accessibilityLabel("Grid")
        .accessibilityIdentifier("review.gridMenu")
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("\(shots.count) shot\(shots.count == 1 ? "" : "s") detected")
                .font(.headline)
                .accessibilityIdentifier("review.header")
            Text("Tap to add • drag to move • select then delete")
                .font(.caption).foregroundStyle(.secondary)
            if gridUnit != .none {
                Text(gridUnit.label(distanceText: profile.distanceText) + " · virtual grid")
                    .font(.caption2).foregroundStyle(.sqOrange)
                    .accessibilityIdentifier("review.gridLabel")
            }
            if let warning = result.warnings.first {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
            }
        }
        .padding(.vertical, 8)
    }

    private var canvas: some View {
        GeometryReader { geo in
            let fit = Fit(imageSize: result.imageSize, container: geo.size)
            ZStack(alignment: .topLeading) {
                if let cg = result.rectifiedImage {
                    Image(cgImage: cg)
                        .resizable()
                        .frame(width: fit.drawn.width, height: fit.drawn.height)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
                // Virtual grid (sized to the profile; drawn on the already
                // rectified/flattened target so it sits square on the page).
                gridPath(fit: fit)
                    .stroke(Color.sqOrange.opacity(0.22), lineWidth: 1)
                    .allowsHitTesting(false)
                // Bold center axes through the aim — the measurement origin. Makes
                // it unmistakable that the grid is centered on the target center.
                centerAxesPath(fit: fit)
                    .stroke(Color.sqOrange.opacity(0.85), lineWidth: 1.6)
                    .allowsHitTesting(false)
                // Aim crosshair.
                crosshair(at: fit.view(result.aimPixel))
                // Shot markers.
                ForEach(shots) { shot in
                    marker(for: shot, fit: fit)
                }
                if shots.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "hand.tap.fill").font(.title)
                        Text("Tap each hole to mark it").font(.subheadline.bold())
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(14)
                    .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture(coordinateSpace: .named(canvasSpace))
                    .onEnded { value in addShot(at: value.location, fit: fit) }
            )
        }
        .coordinateSpace(name: canvasSpace)
        .background(Color(white: 0.12))
        .clipped()
        .accessibilityIdentifier("review.canvas")
    }

    /// Grid lines in view space, anchored at the aim point and spaced per the
    /// chosen unit at the profile's distance. The image is already rectified, so
    /// straight lines land square on the target.
    private func gridPath(fit: Fit) -> Path {
        var path = Path()
        guard gridUnit != .none else { return path }
        let spacing = gridUnit.spacingInches(distanceInches: profile.distanceInches) * result.pixelsPerInch
        guard spacing > 2 else { return path }
        let w = result.imageSize.width, h = result.imageSize.height
        let aim = result.aimPixel

        var x = aim.x - (aim.x / spacing).rounded(.down) * spacing
        while x <= w {
            path.move(to: fit.view(CGPoint(x: x, y: 0)))
            path.addLine(to: fit.view(CGPoint(x: x, y: h)))
            x += spacing
        }
        var y = aim.y - (aim.y / spacing).rounded(.down) * spacing
        while y <= h {
            path.move(to: fit.view(CGPoint(x: 0, y: y)))
            path.addLine(to: fit.view(CGPoint(x: w, y: y)))
            y += spacing
        }
        return path
    }

    /// The two grid axes that pass exactly through the aim point (origin).
    private func centerAxesPath(fit: Fit) -> Path {
        var path = Path()
        guard gridUnit != .none else { return path }
        let aim = result.aimPixel
        let w = result.imageSize.width, h = result.imageSize.height
        path.move(to: fit.view(CGPoint(x: aim.x, y: 0)))
        path.addLine(to: fit.view(CGPoint(x: aim.x, y: h)))
        path.move(to: fit.view(CGPoint(x: 0, y: aim.y)))
        path.addLine(to: fit.view(CGPoint(x: w, y: aim.y)))
        return path
    }

    private func crosshair(at point: CGPoint) -> some View {
        Image(systemName: "plus")
            .font(.title3.bold())
            .foregroundStyle(.sqOrange)
            .position(point)
            .allowsHitTesting(false)
    }

    private func marker(for shot: Shot, fit: Fit) -> some View {
        let point = fit.view(result.pixel(for: shot.offsetInches))
        let isSelected = shot.id == selectedID
        return Circle()
            .stroke(isSelected ? Color.yellow : Color.green, lineWidth: 2.5)
            .background(Circle().fill(Color.green.opacity(0.25)))
            .frame(width: 26, height: 26)
            .position(point)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(canvasSpace))
                    .onChanged { value in
                        selectedID = shot.id
                        moveShot(shot.id, to: value.location, fit: fit)
                    }
            )
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Button {
                addShotAtCenter()
            } label: {
                Label("Add shot", systemImage: "plus.circle.fill")
                    .font(.subheadline.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(.sqOrange.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(.sqOrange)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("review.addShot")

            Button {
                confirm()
            } label: {
                Text("Confirm \(shots.count) Shot\(shots.count == 1 ? "" : "s")")
                    .bold()
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(shots.isEmpty ? Color.gray : Color.sqOrange,
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .disabled(shots.isEmpty)
            .accessibilityIdentifier("review.confirm")
        }
        .padding()
    }

    // MARK: - Editing

    private func addShot(at viewPoint: CGPoint, fit: Fit) {
        guard let pixel = fit.pixel(viewPoint) else { return }
        let offset = result.offset(for: pixel)
        let shot = Shot(offsetInches: offset, confidence: 1)
        shots.append(shot)
        selectedID = shot.id
    }

    /// Adds a shot at the aim point for the user to drag onto a hole.
    private func addShotAtCenter() {
        let shot = Shot(offsetInches: .zero, confidence: 1)
        shots.append(shot)
        selectedID = shot.id
    }

    private func moveShot(_ id: UUID, to viewPoint: CGPoint, fit: Fit) {
        guard let pixel = fit.pixel(viewPoint),
              let i = shots.firstIndex(where: { $0.id == id }) else { return }
        shots[i].offsetInches = result.offset(for: pixel)
    }

    private func deleteSelected() {
        guard let id = selectedID else { return }
        shots.removeAll { $0.id == id }
        selectedID = nil
    }

    private func confirm() {
        guard var session = sessions.session(id: sessionID) else { onDone(); return }
        session.groups.append(ShotGroup(shots: shots))
        sessions.upsert(session)
        onDone()
    }
}

/// Aspect-fit transform between image pixels and view points.
private struct Fit {
    let scale: CGFloat
    let origin: CGPoint
    let drawn: CGSize
    let imageSize: CGSize
    let container: CGSize

    init(imageSize: CGSize, container: CGSize) {
        self.imageSize = imageSize
        self.container = container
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
