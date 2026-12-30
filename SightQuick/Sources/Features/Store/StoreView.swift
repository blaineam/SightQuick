import SwiftUI
import StoreKit

struct StoreView: View {
    @Environment(CreditStore.self) private var store
    @Environment(CreditLedger.self) private var ledger
    @Environment(Membership.self) private var membership

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                balanceCard
                explainer
                if membership.isMember {
                    // Nothing to sell a member: targets are unlimited.
                    suiteCard
                } else if !store.available.isEmpty {
                    ForEach(store.available, id: \.id) { product in
                        productRow(product)
                    }
                } else if LaunchConfig.isDemo || LaunchConfig.isUITest {
                    ForEach(DemoPack.all) { pack in
                        demoRow(pack)
                    }
                } else {
                    placeholder
                }
                if !membership.isMember && membership.isOffered { suiteCard }
            }
            .padding()
        }
        .cappedWhenWide(background: Color(.systemBackground))
        .navigationTitle("Credits")
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.load() }
    }

    private var balanceCard: some View {
        VStack(spacing: 6) {
            Text("\(ledger.balance)")
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .foregroundStyle(.sqOrange)
                .accessibilityIdentifier("store.balance")
            Text(ledger.balance == 1 ? "credit remaining" : "credits remaining")
                .font(.subheadline).foregroundStyle(.secondary)
                .accessibilityIdentifier("store.balanceCaption")
        }
        .frame(maxWidth: .infinity)
        .sqCard()
    }

    private var explainer: some View {
        Label("Each credit creates one uniquely-coded target — good for one complete zeroing session you can re-photograph as you dial in.",
              systemImage: "info.circle")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sqCard()
    }

    private var suiteCard: some View {
        NavigationLink(value: Route.suite) {
            HStack(spacing: 14) {
                Image(systemName: membership.isMember ? "checkmark.circle.fill" : "infinity")
                    .font(.title2)
                    .foregroundStyle(membership.isMember ? Color.green : Color.sqOrange)
                    .frame(width: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Miller Suite").font(.subheadline.bold())
                    Text(membership.isMember ? "Your membership is active. Thank you."
                                             : "Unlimited targets, plus the paid features of my other utility apps.")
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
            }
            .sqCard()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("store.suite")
    }

    private func productRow(_ product: Product) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.sqOrange.opacity(0.15))
                Text("\(store.credits(for: product))").font(.title3.bold()).foregroundStyle(.sqOrange)
            }.frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(product.displayName).font(.subheadline.bold())
                Text("\(store.credits(for: product)) targets").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task { await store.purchase(product) }
            } label: {
                if store.purchasingID == product.id {
                    ProgressView()
                } else {
                    Text(product.displayPrice).bold()
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.sqOrange, in: Capsule())
                        .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
        }
        .sqCard()
    }

    private func demoRow(_ pack: DemoPack) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.sqOrange.opacity(0.15))
                Text("\(pack.credits)").font(.title3.bold()).foregroundStyle(.sqOrange)
            }.frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(pack.name).font(.subheadline.bold())
                Text("\(pack.credits) targets").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            demoPrice(pack)
        }
        .sqCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("store.pack.\(pack.credits)")
    }

    /// Static price capsule. Inert in demo/screenshot mode; in UI-test mode it
    /// is a button that grants the pack via the in-memory purchase stub.
    @ViewBuilder
    private func demoPrice(_ pack: DemoPack) -> some View {
        let price = Text(pack.price).bold()
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.sqOrange, in: Capsule())
            .foregroundStyle(.white)
        #if DEBUG
        if LaunchConfig.isUITest {
            Button { store.purchaseStub(credits: pack.credits) } label: { price }
                .buttonStyle(.plain)
                .accessibilityIdentifier("store.pack.\(pack.credits).buy")
        } else {
            price
        }
        #else
        price
        #endif
    }

    private var placeholder: some View {
        VStack(spacing: 8) {
            ProgressView()
            Text("Loading credit packs…")
                .font(.footnote).foregroundStyle(.secondary)
            if let error = store.lastError {
                Text(error).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .sqCard()
    }
}

/// Static pack data shown in demo/screenshot mode when StoreKit products
/// aren't loaded (e.g. launched outside the Xcode scheme).
private struct DemoPack: Identifiable {
    let id = UUID()
    let credits: Int
    let name: String
    let price: String

    static let all: [DemoPack] = [
        DemoPack(credits: 1, name: "1 Target Credit", price: "$1.99"),
        DemoPack(credits: 5, name: "5 Target Credits", price: "$8.99"),
        DemoPack(credits: 20, name: "20 Target Credits", price: "$29.99"),
    ]
}
