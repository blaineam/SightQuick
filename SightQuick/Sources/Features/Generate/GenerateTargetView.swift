import SwiftUI
import SightKit

struct GenerateTargetView: View {
    @Environment(Router.self) private var router
    @Environment(SessionStore.self) private var sessions
    @Environment(LadderStore.self) private var ladderStore
    @Environment(ProfileStore.self) private var profiles
    @Environment(CreditLedger.self) private var ledger
    @Environment(Membership.self) private var membership
    @Environment(AppSettings.self) private var settings
    @Environment(ForgeryGuard.self) private var forgeryGuard

    private enum TargetType { case zero, ladder }
    @State private var type: TargetType = .zero
    @State private var paperSize: PaperSize = .letter
    @State private var ladderDots = 10           // 6 (2×3) or 10 (2×5)
    @State private var chargeStart = 43.0
    @State private var chargeStep = 0.2
    @State private var customLabels: [String]?   // manual override of auto labels
    @State private var editingLabels = false
    @State private var previewSpec = TargetSpec.mint(paperSize: .letter)

    private var cost: Int { GeneratePricing.cost(isLadder: type == .ladder) }

    /// Effective dot labels — manual override if set for this dot count, else the
    /// auto charge-ladder fill.
    private func ladderLabels() -> [String] {
        if let c = customLabels, c.count == ladderDots { return c }
        return LadderSession.chargeLabels(count: ladderDots, start: chargeStart, step: chargeStep)
    }

    var body: some View {
        GeometryReader { geo in
            if WideLayout.isWide(geo.size) {
                wideForm(size: geo.size)
            } else {
                ScrollView {
                    VStack(spacing: 20) {
                        preview(maxHeight: 320)
                        typePicker
                        paperPicker
                        profilePicker
                        if type == .ladder { ladderOptions } else { gridNote }
                        costRow
                        generateButton
                    }
                    .padding()
                }
            }
        }
        .navigationTitle("New Target")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: paperSize) { previewSpec = makeSpec() }
        .onChange(of: type) { previewSpec = makeSpec() }
        .onChange(of: ladderDots) { customLabels = nil; previewSpec = makeSpec() }
        .onChange(of: chargeStart) { customLabels = nil }
        .onChange(of: chargeStep) { customLabels = nil }
        .onAppear { previewSpec = makeSpec() }
        .sheet(isPresented: $editingLabels) {
            GenerateLabelEditor(labels: ladderLabels()) { customLabels = $0 }
        }
    }

    /// Paper preview on the left; the options form on the right with the cost
    /// and the Generate action pinned beneath it so the primary action never
    /// scrolls away.
    private func wideForm(size: CGSize) -> some View {
        HStack(alignment: .top, spacing: 0) {
            VStack {
                preview(maxHeight: max(240, size.height - 80))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 16) {
                        typePicker
                        paperPicker
                        profilePicker
                        if type == .ladder { ladderOptions } else { gridNote }
                    }
                    .padding([.horizontal, .top])
                    .padding(.bottom, 8)
                }
                VStack(spacing: 12) {
                    costRow
                    generateButton
                }
                .padding()
            }
        }
    }

    // Printed targets are gridless (works at any distance); the grid is shown
    // virtually over the photo at scan time, sized to the rifle profile.
    private func makeSpec(serial: String = TargetSerial.mintSerial()) -> TargetSpec {
        if type == .ladder {
            return TargetSpec(serial: serial, paperSize: paperSize, system: settings.system,
                              ladderRows: 2, ladderCols: ladderDots / 2)
        }
        return TargetSpec(serial: serial, paperSize: paperSize, system: settings.system)
    }

    private var typePicker: some View {
        Picker("Type", selection: $type) {
            Text("Zero").tag(TargetType.zero)
            Text("Load Ladder").tag(TargetType.ladder)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("generate.type")
    }

    private var ladderOptions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Load ladder", systemImage: "list.number")
                .font(.subheadline.bold())
            Picker("Dots", selection: $ladderDots) {
                Text("6 dots (2×3)").tag(6)
                Text("10 dots (2×5)").tag(10)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("generate.ladderDots")
            Stepper("Start charge: \(chargeStart, format: .number.precision(.fractionLength(1)))",
                    value: $chargeStart, in: 1...200, step: 0.1)
                .accessibilityIdentifier("generate.chargeStart")
            Stepper("Step: +\(chargeStep, format: .number.precision(.fractionLength(1)))",
                    value: $chargeStep, in: 0.1...5, step: 0.1)
                .accessibilityIdentifier("generate.chargeStep")
            HStack(alignment: .firstTextBaseline) {
                Text((customLabels != nil ? "Custom: " : "Labels: ")
                     + ladderLabels().prefix(4).joined(separator: ", ")
                     + (ladderDots > 4 ? " …" : ""))
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("generate.labelsText")
                Spacer()
                Button("Edit") { editingLabels = true }
                    .font(.caption.bold()).foregroundStyle(.sqOrange)
                    .accessibilityIdentifier("generate.editLabels")
            }
            if customLabels != nil {
                Text("Manual labels — charge stepper changes will reset them.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sqCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("generate.ladderOptions")
    }

    private var gridNote: some View {
        Label("No grid is printed — SightQuick overlays a MOA/MIL grid on your photo when you scan, sized to your profile.",
              systemImage: "grid")
            .font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sqCard()
            .accessibilityIdentifier("generate.gridNote")
    }

    private func preview(maxHeight: CGFloat) -> some View {
        Group {
            if let image = try? TargetGenerator.makePreviewImage(spec: previewSpec, pixelsPerInch: 90) {
                Image(cgImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: maxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
                    .shadow(color: .black.opacity(0.1), radius: 8, y: 4)
                    .accessibilityIdentifier("generate.preview")
            } else {
                ProgressView().frame(height: maxHeight)
            }
        }
    }

    private var paperPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Paper size", systemImage: "doc")
                .font(.subheadline.bold())
            Menu {
                Section("Home printer") {
                    ForEach(PaperSize.allCases.filter { !$0.isLargeFormat }) { sizeButton($0) }
                }
                Section("Large format (print shop / FedEx)") {
                    ForEach(PaperSize.allCases.filter { $0.isLargeFormat }) { sizeButton($0) }
                }
            } label: {
                HStack {
                    Text(paperSize.displayName)
                        .accessibilityIdentifier("generate.paperValue")
                    Spacer()
                    Text(paperSize.dimensionsText).foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("generate.paperMenu")
            if paperSize.isLargeFormat {
                Label("Take the PDF to a print shop for this size.", systemImage: "printer.dotmatrix")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("generate.largeFormatNote")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sqCard()
    }

    private func sizeButton(_ size: PaperSize) -> some View {
        Button {
            paperSize = size
        } label: {
            if size == paperSize {
                Label("\(size.displayName) · \(size.dimensionsText)", systemImage: "checkmark")
            } else {
                Text("\(size.displayName) · \(size.dimensionsText)")
            }
        }
    }

    private var profilePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Sighting profile", systemImage: "scope")
                .font(.subheadline.bold())
            Menu {
                ForEach(profiles.profiles) { profile in
                    Button {
                        profiles.select(profile.id)
                    } label: {
                        if profile.id == profiles.selectedID {
                            Label(profile.name, systemImage: "checkmark")
                        } else {
                            Text(profile.name)
                        }
                    }
                }
                Divider()
                Button { router.push(.settings) } label: {
                    Label("Manage profiles…", systemImage: "slider.horizontal.3")
                }
            } label: {
                HStack {
                    Text(profiles.selected.name)
                        .accessibilityIdentifier("generate.profileValue")
                    Spacer()
                    Text(profileSummary(profiles.selected)).foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("generate.profileMenu")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sqCard()
    }

    private func profileSummary(_ p: Profile) -> String {
        switch p.discipline {
        case .archery: "Archery · \(p.distanceText)"
        case .rifle, .pistol:
            "\(p.clickValue.formatted()) \(p.clickUnit.displayName) · \(p.distanceText)"
        }
    }

    private var costRow: some View {
        HStack {
            Image(systemName: "ticket.fill").foregroundStyle(.sqOrange)
            if membership.isMember {
                Text("Included with your membership").font(.subheadline)
                    .accessibilityIdentifier("generate.costText")
                Spacer()
            } else if ledger.canAfford(cost) {
                Text(cost == 1 ? "Uses 1 credit" : "Uses \(cost) credits").font(.subheadline)
                    .accessibilityIdentifier("generate.costText")
                Spacer()
                Text("Balance: \(ledger.balance)").font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityIdentifier("generate.balanceText")
            } else {
                Text(ledger.balance == 0 ? "You're out of credits" : "Needs \(cost) credits")
                    .font(.subheadline)
                    .accessibilityIdentifier("generate.costText")
                Spacer()
                Button("Buy credits") { router.push(.store) }
                    .font(.subheadline.bold())
                    .foregroundStyle(.sqOrange)
                    .accessibilityIdentifier("generate.buyCredits")
            }
        }
        .sqCard()
    }

    private var generateButton: some View {
        let pricing = GeneratePricing(isLadder: type == .ladder, balance: ledger.balance,
                                      isLocked: forgeryGuard.isLocked, lockoutText: forgeryGuard.lockoutText,
                                      isMember: membership.isMember)
        let blocked = pricing.isBlocked
        let title = pricing.buttonTitle
        return Button {
            generate()
        } label: {
            Text(title)
                .bold()
                .frame(maxWidth: .infinity)
                .padding()
                .background(blocked ? Color.gray : Color.sqOrange, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(blocked)
        .accessibilityIdentifier("generate.generateButton")
    }

    private func generate() {
        let spec = makeSpec()
        // A member opens the serial without spending; bought credits stay.
        guard ledger.spend(for: spec.serial, cost: membership.isMember ? 0 : cost) else { return }
        router.path.removeLast() // drop Generate
        if type == .ladder {
            let count = ladderDots
            let labels = ladderLabels()
            let dots = (0..<count).map { LadderDot(index: $0, label: labels[$0]) }
            let ladder = LadderSession(
                serial: spec.serial, paperSize: paperSize, system: settings.system,
                rows: 2, cols: count / 2, createdAt: spec.createdAt,
                profile: profiles.selected, dots: dots)
            ladderStore.upsert(ladder)
            router.push(.ladder(ladder.id))
        } else {
            let session = ZeroingSession(
                serial: spec.serial, paperSize: paperSize, system: settings.system,
                createdAt: spec.createdAt, profile: profiles.selected)
            sessions.upsert(session)
            router.push(.session(session.id))
        }
    }
}

/// Manual override of ladder dot labels at generation time. Seeded from the
/// auto charge-ladder fill; the user can type anything (ammo names, lots, …).
private struct GenerateLabelEditor: View {
    @State private var labels: [String]
    let onSave: ([String]) -> Void
    @Environment(\.dismiss) private var dismiss

    init(labels: [String], onSave: @escaping ([String]) -> Void) {
        _labels = State(initialValue: labels)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Dot labels") {
                    ForEach(labels.indices, id: \.self) { i in
                        HStack {
                            Text("Dot \(i + 1)").foregroundStyle(.secondary)
                            TextField("Label", text: $labels[i]).multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("labelEditor.field.\(i)")
                        }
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
                    Button("Save") { onSave(labels); dismiss() }.accessibilityIdentifier("labelEditor.save")
                }
            }
        }
    }
}

/// The Generate screen's credit rules, kept out of the view so they're testable.
struct GeneratePricing {
    /// A ladder is one sheet but many groups, so it costs a little more.
    static let ladderCost = 2

    static func cost(isLadder: Bool) -> Int { isLadder ? ladderCost : 1 }

    let isLadder: Bool
    let balance: Int
    let isLocked: Bool
    let lockoutText: String
    /// Miller Suite and Ultimate members need no credits.
    var isMember = false

    var cost: Int { Self.cost(isLadder: isLadder) }
    var canAfford: Bool { isMember || balance >= cost }
    /// Generating is blocked when the balance can't cover it or a forgery
    /// lockout is active.
    var isBlocked: Bool { !canAfford || isLocked }

    var buttonTitle: String {
        if isLocked { return "Locked \(lockoutText)" }
        if isMember { return isLadder ? String(localized: "Generate Ladder") : "Generate Target" }
        if cost == 1 && balance == 1 { return "Generate Free Target" }
        return isLadder ? "Generate Ladder (\(cost) credits)" : "Generate Target"
    }
}
