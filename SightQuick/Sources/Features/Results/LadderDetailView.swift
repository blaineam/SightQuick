import SwiftUI
import SightKit

struct LadderDetailView: View {
    let ladderID: UUID

    @Environment(Router.self) private var router
    @Environment(LadderStore.self) private var store
    @Environment(ForgeryGuard.self) private var forgeryGuard
    @Environment(\.dismiss) private var dismiss

    @State private var share: SharePayload?
    @State private var editingLabels = false
    @State private var confirmDelete = false

    private var ladder: LadderSession? { store.ladder(id: ladderID) }

    var body: some View {
        Group {
            if let ladder {
                content(ladder)
            } else {
                ContentUnavailableView("Ladder not found", systemImage: "questionmark.folder")
            }
        }
        .navigationTitle(ladder?.title ?? "Load Ladder")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                    .accessibilityLabel("Delete")
                    .accessibilityIdentifier("ladder.delete")
            }
        }
        .sheet(item: $share) { ShareSheet(items: [$0.url]) }
        .sheet(isPresented: $editingLabels) {
            if let ladder { LabelEditor(ladder: ladder) { store.upsert($0) } }
        }
        .confirmationDialog("Delete this ladder?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let ladder { store.delete(ladder); dismiss() } }
        }
    }

    private func content(_ ladder: LadderSession) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                if let best = ladder.ranked.first {
                    nodeCard(best, ladder: ladder)
                }
                scanButton(ladder)
                if !ladder.ranked.isEmpty { rankedSection(ladder) }
                let unfired = ladder.dots.filter { !$0.hasShots }
                if !unfired.isEmpty { unfiredSection(unfired) }
                targetCard(ladder)
            }
            .padding()
        }
    }

    private func nodeCard(_ best: LadderDot, ladder: LadderSession) -> some View {
        VStack(spacing: 6) {
            Text("ACCURACY NODE").font(.caption2.bold()).foregroundStyle(.secondary)
            Text(best.label).font(.system(size: 34, weight: .bold, design: .rounded))
                .accessibilityIdentifier("ladder.nodeLabel")
            Text(sizeText(best, ladder)).font(.subheadline.bold()).foregroundStyle(.sqOrange)
            Text("Tightest of \(ladder.shotDotCount) groups fired").font(.caption).foregroundStyle(.secondary)
        }
        .padding(20).frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [.sqOrange.opacity(0.16), .sqOrange.opacity(0.04)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.sqOrange.opacity(0.25)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ladder.nodeCard")
    }

    private func scanButton(_ ladder: LadderSession) -> some View {
        Button {
            router.ladderScanRequest = LadderScanRequest(ladderID: ladder.id)
        } label: {
            Label(forgeryGuard.isLocked ? "Locked \(forgeryGuard.lockoutText)" :
                    (ladder.shotDotCount == 0 ? "Scan Ladder" : "Re-scan Ladder"),
                  systemImage: forgeryGuard.isLocked ? "lock.fill" : "camera.viewfinder")
                .bold().frame(maxWidth: .infinity).padding()
                .background(forgeryGuard.isLocked ? Color.gray : Color.sqOrange,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain).disabled(forgeryGuard.isLocked)
        .accessibilityIdentifier("ladder.scanButton")
    }

    private func rankedSection(_ ladder: LadderSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ranked groups").font(.headline)
                    .accessibilityIdentifier("ladder.ranked")
                Spacer()
                Button("Edit labels") { editingLabels = true }.font(.caption.bold()).foregroundStyle(.sqOrange)
                    .accessibilityIdentifier("ladder.editLabels")
            }
            ForEach(Array(ladder.ranked.enumerated()), id: \.element.index) { rank, dot in
                HStack(spacing: 12) {
                    Text(medal(rank)).font(.title3).frame(width: 30)
                        .accessibilityIdentifier("ladder.rank.\(rank + 1).medal")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(dot.label).font(.subheadline.bold())
                            .accessibilityIdentifier("ladder.rank.\(rank + 1)")
                        Text("\(dot.shots.count) shots · MR \(ladder.system.length(dot.group.meanRadiusInches))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(sizeText(dot, ladder)).font(.subheadline.bold().monospacedDigit())
                        .accessibilityIdentifier("ladder.rank.\(rank + 1).size")
                        .foregroundStyle(rank == 0 ? .sqOrange : .primary)
                }
                .sqCard()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func unfiredSection(_ dots: [LadderDot]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Not yet fired").font(.subheadline.bold()).foregroundStyle(.secondary)
            Text(dots.map(\.label).joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("ladder.unfired")
        }
        .frame(maxWidth: .infinity, alignment: .leading).sqCard()
    }

    private func targetCard(_ ladder: LadderSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Your ladder target", systemImage: "list.number").font(.subheadline.bold())
                Spacer()
                Text("SN \(ladder.shortSerial)").font(.caption.monospaced()).foregroundStyle(.secondary)
                    .accessibilityIdentifier("ladder.serial")
            }
            if let image = try? TargetGenerator.makePreviewImage(spec: ladder.targetSpec, pixelsPerInch: 80) {
                Image(cgImage: image).resizable().aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 220).clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
            }
            HStack(spacing: 12) {
                Button { TargetExport.print(spec: ladder.targetSpec) } label: {
                    Label("Print", systemImage: "printer").frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(.sqOrange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.sqOrange)
                }.buttonStyle(.plain)
                .accessibilityIdentifier("ladder.print")
                Button {
                    if let url = TargetExport.pdfURL(for: ladder.targetSpec) { share = SharePayload(url: url) }
                } label: {
                    Label("Share PDF", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(.sqOrange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.sqOrange)
                }.buttonStyle(.plain)
                .accessibilityIdentifier("ladder.sharePDF")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).sqCard()
    }

    private func medal(_ rank: Int) -> String {
        switch rank { case 0: "🥇"; case 1: "🥈"; case 2: "🥉"; default: "\(rank + 1)." }
    }

    private func sizeText(_ dot: LadderDot, _ ladder: LadderSession) -> String {
        let inches = dot.group.extremeSpreadInches
        if ladder.profile.discipline != .archery, ladder.profile.inchesPerAngularUnit > 0 {
            return String(format: "%.2g %@ · %@", ladder.profile.angularSize(inches: inches),
                          ladder.profile.angularUnitName, ladder.system.length(inches))
        }
        return ladder.system.length(inches)
    }
}

private struct SharePayload: Identifiable { let url: URL; var id: String { url.absoluteString } }

/// Sheet to edit each dot's label (charge / load name).
private struct LabelEditor: View {
    @State var ladder: LadderSession
    let onSave: (LadderSession) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                ForEach($ladder.dots) { $dot in
                    HStack {
                        Text("Dot \(dot.index + 1)").foregroundStyle(.secondary)
                        TextField("Label", text: $dot.label)
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("labelEditor.field.\(dot.index)")
                    }
                }
            }
            .navigationTitle("Edit Labels")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("labelEditor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(ladder); dismiss() }.accessibilityIdentifier("labelEditor.save")
                }
            }
        }
    }
}
