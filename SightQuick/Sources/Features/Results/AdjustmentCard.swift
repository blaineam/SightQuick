import SwiftUI
import SightKit

/// The headline result: clicks to dial (rifle/pistol) or how far to move the
/// sight (archery).
struct AdjustmentCard: View {
    let session: ZeroingSession

    var body: some View {
        VStack(spacing: 16) {
            if let adj = session.currentAdjustment {
                switch adj.kind {
                case .zeroed: zeroed
                case .clicks: dials(adj)
                case .sightMove: moves(adj)
                }
                Text(statusText(adj))
                    .accessibilityIdentifier("adjust.status")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                empty
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(colors: [.sqOrange.opacity(0.16), .sqOrange.opacity(0.04)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.sqOrange.opacity(0.25)))
    }

    // Rifle / pistol — turret clicks.
    private func dials(_ adj: Adjustment) -> some View {
        HStack(spacing: 12) {
            dial(title: "Windage", big: "\(adj.horizontalClicks)",
                 caption: adj.horizontalClicks == 0 ? "On target" : "\(adj.windageLabel) · clicks",
                 icon: adj.clicks.x > 0 ? "arrow.left" : "arrow.right", showIcon: adj.horizontalClicks > 0,
                 id: "adjust.windage")
            Divider().frame(height: 70)
            dial(title: "Elevation", big: "\(adj.verticalClicks)",
                 caption: adj.verticalClicks == 0 ? "On target" : "\(adj.elevationLabel) · clicks",
                 icon: adj.clicks.y > 0 ? "arrow.down" : "arrow.up", showIcon: adj.verticalClicks > 0,
                 id: "adjust.elevation")
        }
    }

    // Archery — move the sight toward the group ("chase the arrow").
    private func moves(_ adj: Adjustment) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                dial(title: "Windage", big: adj.horizontalMoveText,
                     caption: "move \(adj.moveHorizontalLabel)",
                     icon: adj.impact.x >= 0 ? "arrow.right" : "arrow.left",
                     showIcon: abs(adj.impact.x) >= 0.05, bigSize: 30, id: "adjust.windage")
                Divider().frame(height: 70)
                dial(title: "Elevation", big: adj.verticalMoveText,
                     caption: "move \(adj.moveVerticalLabel)",
                     icon: adj.impact.y >= 0 ? "arrow.up" : "arrow.down",
                     showIcon: abs(adj.impact.y) >= 0.05, bigSize: 30, id: "adjust.elevation")
            }
            Label("Chase the arrow — move the sight toward the group", systemImage: "scope")
                .font(.caption2).foregroundStyle(.sqOrange)
        }
    }

    private func dial(title: String, big: String, caption: String, icon: String, showIcon: Bool, bigSize: CGFloat = 44, id: String) -> some View {
        VStack(spacing: 4) {
            Text(title.uppercased()).font(.caption2.bold()).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                if showIcon { Image(systemName: icon).font(.title2.bold()).foregroundStyle(.sqOrange) }
                Text(big).font(.system(size: bigSize, weight: .bold, design: .rounded)).monospacedDigit()
                    .accessibilityIdentifier(id)
            }
            Text(caption).font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("\(id).caption")
        }
        .frame(maxWidth: .infinity)
    }

    private var zeroed: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 44)).foregroundStyle(.green)
            Text(session.profile.discipline == .archery ? "Sighted In" : "Dialed In").font(.title2.bold())
                .accessibilityIdentifier("adjust.zeroed")
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "scope").font(.system(size: 40)).foregroundStyle(.sqOrange)
            Text("Ready to zero").font(.title3.bold())
                .accessibilityIdentifier("adjust.empty")
            Text("Print the target below, fire a group, then scan it.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private func statusText(_ adj: Adjustment) -> String {
        switch adj.kind {
        case .zeroed:
            return session.profile.discipline == .archery
                ? "Your last group is centered. Your sight is dialed in."
                : "Your last group centered on the aim point. You're zeroed."
        case .sightMove:
            return "Move your sight toward the group, then shoot another group and scan again to converge."
        case .clicks:
            return session.isCalibrated
                ? "Calibrated correction from two groups. Dial this and confirm with one more group."
                : "Initial correction. Dial these clicks, fire another group, and scan again to fine-tune."
        }
    }
}
