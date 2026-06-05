import SwiftUI
import SightKit

/// The headline result: how many clicks to dial, in each axis.
struct AdjustmentCard: View {
    let session: ZeroingSession

    var body: some View {
        VStack(spacing: 16) {
            if let adj = session.currentAdjustment {
                if adj.isZeroed {
                    zeroed
                } else {
                    dials(adj)
                }
                Text(statusText(adj))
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

    private func dials(_ adj: Adjustment) -> some View {
        HStack(spacing: 12) {
            dial(title: "Windage",
                 clicks: adj.horizontalClicks,
                 label: adj.horizontalLabel,
                 icon: adj.clicks.x > 0 ? "arrow.left" : "arrow.right")
            Divider().frame(height: 70)
            dial(title: "Elevation",
                 clicks: adj.verticalClicks,
                 label: adj.verticalLabel,
                 icon: adj.clicks.y > 0 ? "arrow.down" : "arrow.up")
        }
    }

    private func dial(title: String, clicks: Int, label: String, icon: String) -> some View {
        VStack(spacing: 4) {
            Text(title.uppercased())
                .font(.caption2.bold()).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                if clicks > 0 {
                    Image(systemName: icon).font(.title2.bold()).foregroundStyle(.sqOrange)
                }
                Text("\(clicks)").font(.system(size: 44, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            Text(clicks == 0 ? "On target" : "\(label) · clicks")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var zeroed: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 44)).foregroundStyle(.green)
            Text("Dialed In").font(.title2.bold())
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "scope").font(.system(size: 40)).foregroundStyle(.sqOrange)
            Text("Ready to zero").font(.title3.bold())
            Text("Print the target below, fire a 3-shot group, then scan it.")
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func statusText(_ adj: Adjustment) -> String {
        if adj.isZeroed {
            return "Your last group centered on the aim point. You're zeroed."
        }
        if session.isCalibrated {
            return "Calibrated correction from two groups. Dial this and confirm with one more group."
        }
        return "Initial correction. Dial these clicks, fire another group, and scan again to fine-tune."
    }
}
