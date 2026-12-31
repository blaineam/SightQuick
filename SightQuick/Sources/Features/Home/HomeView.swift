import SwiftUI
import MillerSuite
import SightKit

struct HomeView: View {
    @Environment(Router.self) private var router
    @Environment(SessionStore.self) private var sessions
    @Environment(LadderStore.self) private var ladders
    @Environment(CreditLedger.self) private var ledger
    @Environment(Membership.self) private var membership
    @Environment(ForgeryGuard.self) private var forgeryGuard

    var body: some View {
        GeometryReader { geo in
            Group {
                if WideLayout.isWide(geo.size) {
                    wideContent
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            hero
                            if forgeryGuard.isLocked { lockoutBanner }
                            newTargetButton
                            activateButton
                            recents
                        }
                        .padding()
                    }
                }
            }
        }
        .background(backdrop)
        .navigationTitle("SightQuick")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { creditChip }
            // A gem in the app's orange until something has been bought, then a small gray outline.
            // A Lifetime owner has nothing left to buy.
            if !membership.isLifetime {
                ToolbarItem(placement: .topBarTrailing) {
                    SuitePlansButton(owned: membership.isMember || ledger.hasBought,
                                     colors: [.sqOrange]) { router.push(.store) }
                }
                // Without the system's glass behind it: that washes the gem out and clips its tile.
                .sharedBackgroundVisibility(.hidden)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { router.push(.settings) } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("home.settings")
            }
        }
    }

    /// Recent targets (or the how-it-works primer) on the left; the hero and
    /// the New Target / Activate actions on the right.
    private var wideContent: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) { recents }
                    .padding()
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    hero
                    if forgeryGuard.isLocked { lockoutBanner }
                    newTargetButton
                    activateButton
                }
                .padding()
            }
        }
    }

    @ViewBuilder
    private var recents: some View {
        if sessions.sessions.isEmpty && ladders.ladders.isEmpty {
            howItWorks
        } else {
            if !sessions.sessions.isEmpty { sessionList }
            if !ladders.ladders.isEmpty { ladderList }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "scope")
                    .font(.largeTitle.bold())
                    .foregroundStyle(.sqOrange)
                Text("Zero your scope in minutes")
                    .font(.title2.bold())
            }
            Text("Print a target, shoot a group, snap a photo. SightQuick reads your shots and tells you exactly how many clicks to dial.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var newTargetButton: some View {
        Button {
            router.push(.generate)
        } label: {
            HStack {
                Image(systemName: "target")
                Text("New Target").bold()
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).opacity(0.7)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(forgeryGuard.isLocked ? Color.gray : Color.sqOrange, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(forgeryGuard.isLocked)
        .accessibilityIdentifier("home.newTarget")
    }

    private var activateButton: some View {
        Button {
            router.activateRequest = ActivateRequest()
        } label: {
            HStack {
                Image(systemName: "qrcode.viewfinder")
                Text("Activate a Range Target").bold()
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).opacity(0.6)
            }
            .padding()
            .frame(maxWidth: .infinity)
            .background(.sqOrange.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(.sqOrange)
        }
        .buttonStyle(.plain)
        .disabled(forgeryGuard.isLocked)
        .opacity(forgeryGuard.isLocked ? 0.5 : 1)
        .accessibilityIdentifier("home.activate")
    }

    private var lockoutBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.shield.fill").font(.title2).foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text("Locked for \(forgeryGuard.lockoutText)").font(.subheadline.bold())
                    .accessibilityIdentifier("home.lockoutBanner")
                Text("A forged or voided target was used. Scanning and new targets are paused.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var creditChip: some View {
        Button { router.push(.store) } label: {
            HStack(spacing: 5) {
                Image(systemName: "ticket.fill").font(.caption)
                Text(verbatim: membership.isMember ? "∞" : "\(ledger.balance)").font(.subheadline.bold())
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.sqOrange.opacity(0.15), in: Capsule())
            .foregroundStyle(.sqOrange)
        }
        .accessibilityLabel(membership.isMember ? Text("Unlimited targets") : Text("\(ledger.balance) credits"))
        .accessibilityIdentifier("home.creditChip")
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("How it works").font(.headline)
                .accessibilityIdentifier("home.howItWorks")
            step(1, "target", "Generate & print a target", "Each target is uniquely coded and good for one zeroing.")
            step(2, "camera.viewfinder", "Shoot 3+ shots, then scan", "Photograph the target — even at an angle.")
            step(3, "dial.medium", "Dial the clicks we calculate", "Fire another group to fine-tune to a perfect zero.")
        }
        .sqCard()
    }

    private func step(_ n: Int, _ icon: String, _ title: String, _ subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(.sqOrange)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var sessionList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recent targets").font(.headline)
                .accessibilityIdentifier("home.sessionList")
            ForEach(sessions.sessions) { session in
                Button { router.push(.session(session.id)) } label: {
                    SessionRow(session: session)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.session.\(session.serial)")
            }
        }
    }

    private var ladderList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Load ladders").font(.headline)
                .accessibilityIdentifier("home.ladderList")
            ForEach(ladders.ladders) { ladder in
                Button { router.push(.ladder(ladder.id)) } label: {
                    LadderRow(ladder: ladder)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.ladder.\(ladder.serial)")
            }
        }
    }

    private var backdrop: some View {
        LinearGradient(
            colors: [Color.sqOrange.opacity(0.06), .clear],
            startPoint: .top, endPoint: .center
        )
        .ignoresSafeArea()
    }
}

struct LadderRow: View {
    let ladder: LadderSession

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.sqOrange.opacity(0.15))
                Image(systemName: "list.number").foregroundStyle(.sqOrange)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(ladder.title).font(.subheadline.bold())
                Text("\(ladder.dots.count) dots · \(ladder.createdAt, format: .dateTime.month().day().year())")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let best = ladder.ranked.first {
                    Text("Node \(best.label)").font(.caption.bold()).foregroundStyle(.sqOrange)
                    Text("\(ladder.shotDotCount) groups").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("No groups yet").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 130, alignment: .trailing)
        }
        .sqCard()
    }
}

struct SessionRow: View {
    let session: ZeroingSession

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(session.isZeroed ? Color.green.opacity(0.15) : Color.sqOrange.opacity(0.15))
                Image(systemName: session.isZeroed ? "checkmark.circle.fill" : "scope")
                    .foregroundStyle(session.isZeroed ? .green : .sqOrange)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                Text(session.title).font(.subheadline.bold())
                Text(session.createdAt, format: .dateTime.month().day().year())
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if let adj = session.currentAdjustment {
                    Text(adj.isZeroed ? "Zeroed" : adj.summary)
                        .font(.caption.bold())
                        .foregroundStyle(adj.isZeroed ? .green : .primary)
                        .multilineTextAlignment(.trailing)
                } else {
                    Text("No shots yet").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 130, alignment: .trailing)
        }
        .sqCard()
    }
}
