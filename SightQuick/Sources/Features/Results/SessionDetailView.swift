import SwiftUI
import SightKit
import MillerKit

struct SessionDetailView: View {
    let sessionID: UUID

    @Environment(Router.self) private var router
    @Environment(SessionStore.self) private var sessions
    @Environment(ForgeryGuard.self) private var forgeryGuard
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var rating: RatingManager
    @State private var didShowAdjustment = false

    @State private var share: SharePayload?
    @State private var confirmDelete = false

    private var session: ZeroingSession? { sessions.session(id: sessionID) }

    var body: some View {
        Group {
            if let session {
                content(session)
            } else {
                ContentUnavailableView("Session not found", systemImage: "questionmark.folder")
            }
        }
        .onAppear {
            // A session with a solved adjustment is the completed, valuable
            // outcome — the shooter now knows how to move their turrets.
            guard session != nil, !didShowAdjustment else { return }
            didShowAdjustment = true
            rating.recordSignificantAction()
            PlansOffer.center.finishedSomething()
        }
        // Must start false: `session != nil` is already true on first render, and
        // onChange only fires on a TRANSITION — so gating on it directly meant the
        // ask could never fire at all.
        .requestReviewAfterSuccess(rating, when: didShowAdjustment && PlansOffer.center.mayAskForReview)
        .navigationTitle(session?.title ?? "Target")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Image(systemName: "trash")
                }
                .accessibilityLabel("Delete")
                .accessibilityIdentifier("session.delete")
            }
        }
        .sheet(item: $share) { payload in
            ShareSheet(items: [payload.url])
        }
        .confirmationDialog("Delete this target?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let session { sessions.delete(session); dismiss() }
            }
        }
    }

    private func content(_ session: ZeroingSession) -> some View {
        GeometryReader { geo in
            if WideLayout.isWide(geo.size) {
                wideContent(session, size: geo.size)
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        adjustmentCard(session)
                        latestGroupCard(session)
                        scanButton(session)
                        targetCard(session)
                        if !session.groups.isEmpty {
                            groupsSection(session)
                        }
                    }
                    .padding()
                }
            }
        }
    }

    /// Two columns: the answer (clicks, group stats, group history) on the
    /// left; the target and the Scan Next Group action on the right.
    private func wideContent(_ session: ZeroingSession, size: CGSize) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    adjustmentCard(session)
                    latestGroupCard(session)
                    if !session.groups.isEmpty {
                        groupsSection(session)
                    }
                }
                .padding()
            }
            ScrollView {
                VStack(spacing: 18) {
                    targetCard(session, imageMaxHeight: max(220, size.height - 300))
                    scanButton(session)
                }
                .padding()
            }
        }
    }

    private func adjustmentCard(_ session: ZeroingSession) -> some View {
        AdjustmentCard(session: session)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("session.adjustmentCard")
    }

    @ViewBuilder
    private func latestGroupCard(_ session: ZeroingSession) -> some View {
        if let latest = session.groups.last {
            GroupStatCard(group: latest, profile: session.profile, system: session.system)
        }
    }

    private func scanButton(_ session: ZeroingSession) -> some View {
        Button {
            router.scanRequest = ScanRequest(sessionID: sessionID)
        } label: {
            Label(forgeryGuard.isLocked ? "Locked \(forgeryGuard.lockoutText)" : (session.groups.isEmpty ? "Scan Your First Group" : "Scan Next Group"),
                  systemImage: forgeryGuard.isLocked ? "lock.fill" : "camera.viewfinder")
                .bold()
                .frame(maxWidth: .infinity)
                .padding()
                .background(forgeryGuard.isLocked ? Color.gray : Color.sqOrange, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(forgeryGuard.isLocked)
        .accessibilityIdentifier("session.scanButton")
    }

    private func targetCard(_ session: ZeroingSession, imageMaxHeight: CGFloat = 220) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Your target", systemImage: "doc.text")
                    .font(.subheadline.bold())
                Spacer()
                Text("SN \(session.shortSerial)")
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                    .accessibilityIdentifier("session.serial")
            }
            if session.isRangeTarget {
                // A range target belongs to a vendor and is single-use on this
                // device — the user can't reprint it or share its PDF.
                Label("Range target — activated to this device. Reprinting and sharing are disabled.",
                      systemImage: "lock.fill")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("session.rangeNote")
            } else {
                if let image = try? TargetGenerator.makePreviewImage(spec: session.targetSpec, pixelsPerInch: 80) {
                    Image(cgImage: image)
                        .resizable().aspectRatio(contentMode: .fit)
                        .frame(maxHeight: imageMaxHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                }
                HStack(spacing: 12) {
                    Button {
                        TargetExport.print(spec: session.targetSpec)
                    } label: {
                        Label("Print", systemImage: "printer")
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(.sqOrange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(.sqOrange)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("session.print")
                    Button {
                        if let url = TargetExport.pdfURL(for: session.targetSpec) {
                            share = SharePayload(url: url)
                        }
                    } label: {
                        Label("Share PDF", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(.sqOrange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                            .foregroundStyle(.sqOrange)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("session.sharePDF")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sqCard()
    }

    private func groupsSection(_ session: ZeroingSession) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Groups").font(.headline)
                .accessibilityIdentifier("session.groupsList")
            ForEach(Array(session.groups.enumerated()), id: \.offset) { index, group in
                let c = group.centroidInches()
                HStack {
                    ZStack {
                        Circle().fill(.sqOrange.opacity(0.15))
                        Text("\(index + 1)").font(.subheadline.bold()).foregroundStyle(.sqOrange)
                    }.frame(width: 36, height: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(group.shots.count) shots").font(.subheadline.bold())
                            .accessibilityIdentifier("session.group.\(index + 1)")
                        Text("Center \(session.system.length(c.x)), \(session.system.length(c.y)) · spread \(session.system.length(group.extremeSpreadInches))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .sqCard()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SharePayload: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
