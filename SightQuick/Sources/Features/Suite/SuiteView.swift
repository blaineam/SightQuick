import SwiftUI
import MillerSuite

/// The Miller Suite screen: what membership gives, its five plans at the App
/// Store's prices, restore, offer codes and the legal links. The shared
/// package's model does the buying; the view is SightQuick's own so every line
/// of it is translated.
struct SuiteView: View {
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacyURL = URL(string: "https://wemiller.com/privacy/")!

    @Environment(Membership.self) private var membership
    @State private var model = SuitePaywallModel(bundleID: Membership.bundleID, family: .utility)

    /// A lifetime owner has nothing left to buy. A subscriber is only offered
    /// the one-time Lifetime, so nobody is charged twice for the same months.
    private var plans: [SuitePaywallModel.Plan] {
        if membership.isLifetime { return [] }
        return membership.isMember ? model.plans.filter { $0.kind == .lifetime } : model.plans
    }

    private var selected: SuitePaywallModel.Plan? {
        plans.first { $0.id == model.selected } ?? plans.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if membership.isMember { ownedCard }
                VStack(spacing: 8) {
                    ForEach(plans) { planRow($0) }
                }
                if let message = model.message {
                    Text(LocalizedStringKey(message))
                        .font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("suite.message")
                }
                point("infinity", "Unlimited targets",
                      "No print credits needed while your membership is active. Credits you already bought stay yours.")
                point("square.grid.2x2.fill", "The whole Miller Suite",
                      "The paid features of every utility app in the Miller Suite. Ultimate adds the Player Won games.")
                notes
            }
            .padding()
        }
        .cappedWhenWide(background: Color(.systemBackground))
        .navigationTitle("Miller Suite")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { purchaseBar }
        .task {
            model.onPurchased = { [membership] in await membership.refresh() }
            await membership.refresh()
            await model.load()
        }
    }

    private var header: some View {
        Text("Unlimited targets, plus the paid features of my other utility apps.")
            .font(.headline)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("suite.headline")
    }

    private var ownedCard: some View {
        Label("Your membership is active. Thank you.", systemImage: "checkmark.circle.fill")
            .font(.headline)
            .foregroundStyle(.green)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sqCard()
            .accessibilityIdentifier("suite.owned")
    }

    private func planRow(_ plan: SuitePaywallModel.Plan) -> some View {
        let isSelected = selected?.id == plan.id
        return Button {
            model.selected = plan.id
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(plan)).font(.subheadline.bold())
                    Text(subtitle(plan)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(plan.displayPrice).font(.headline)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.sqOrange : Color.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? Color.sqOrange : Color.primary.opacity(0.10), lineWidth: isSelected ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        // "suite.plan.<tier>.<period>"
        .accessibilityIdentifier("suite.plan." + plan.id.split(separator: ".").suffix(2).joined(separator: "."))
    }

    private func title(_ plan: SuitePaywallModel.Plan) -> LocalizedStringKey {
        let ultimate = plan.tier == .ultimate
        switch plan.kind {
        case .monthly: return ultimate ? "Ultimate Monthly" : "Suite Monthly"
        case .yearly: return ultimate ? "Ultimate Yearly" : "Suite Yearly"
        case .lifetime: return "Ultimate Lifetime"
        }
    }

    private func subtitle(_ plan: SuitePaywallModel.Plan) -> LocalizedStringKey {
        switch plan.kind {
        case .monthly:
            if let days = plan.trialDays { return "\(days)-day free trial, then monthly" }
            return "Billed monthly"
        case .yearly:
            if let days = plan.trialDays { return "\(days)-day free trial, then yearly" }
            return "Billed yearly"
        case .lifetime:
            return "One payment. Every app and game, for good."
        }
    }

    private func point(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.title3).foregroundStyle(.sqOrange).frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 12) {
            if membership.isMember && !membership.isLifetime {
                Text("A subscription you already have keeps renewing until you cancel it in your Apple Account settings.")
            }
            Button("Restore Purchases") { Task { await model.restore() } }
                .disabled(model.busy)
                .accessibilityIdentifier("suite.restore")
            // Apple's own sheet: how a gifted code is used.
            Button {
                Task {
                    await SuiteOfferCode.present()
                    await membership.refresh()
                }
            } label: { Label("Redeem offer code", systemImage: "gift") }
                .accessibilityIdentifier("suite.redeem")
            Text("Paid features are completely optional. This is one of more than 24 apps that one person makes as a hobby project, not as a full-time job. Your support funds new features and the fixes each new device and software update requires. If you find it useful, it is appreciated, and the free app stays free either way.")
                .accessibilityIdentifier("suite.supportNote")
            HStack(spacing: 18) {
                Link("Terms of Use", destination: Self.termsURL)
                    .accessibilityIdentifier("suite.terms")
                Link("Privacy Policy", destination: Self.privacyURL)
                    .accessibilityIdentifier("suite.privacy")
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var purchaseBar: some View {
        if let plan = selected {
            VStack(spacing: 8) {
                Button {
                    model.selected = plan.id
                    Task { await model.buySelected() }
                } label: {
                    Group {
                        if model.busy { ProgressView().tint(.white) }
                        else if plan.kind == .lifetime { Text("Buy for \(plan.displayPrice)") }
                        else if let days = plan.trialDays { Text("Try \(days) days free") }
                        else { Text("Subscribe") }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(.sqOrange, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(model.busy)
                .accessibilityIdentifier("suite.buy")
                // Trial, price, automatic renewal and where to cancel (App Review 3.1.2).
                if plan.kind != .lifetime {
                    Text(SuiteCopy.renewalLine(period: plan.kind == .yearly ? .year : .month,
                                               trialDays: plan.trialDays, price: plan.displayPrice))
                        .font(.caption2).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("suite.renewalLine")
                }
            }
            .padding(.horizontal).padding(.vertical, 10)
            .frame(maxWidth: WideLayout.singleColumnCap)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }
}
