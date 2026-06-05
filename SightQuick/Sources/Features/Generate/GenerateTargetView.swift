import SwiftUI
import SightKit

struct GenerateTargetView: View {
    @Environment(Router.self) private var router
    @Environment(SessionStore.self) private var sessions
    @Environment(ProfileStore.self) private var profiles
    @Environment(CreditLedger.self) private var ledger

    @State private var paperSize: PaperSize = .letter
    @State private var previewSpec = TargetSpec.mint(paperSize: .letter)

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                preview
                paperPicker
                riflePicker
                costRow
                generateButton
            }
            .padding()
        }
        .navigationTitle("New Target")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: paperSize) { _, newValue in
            previewSpec = TargetSpec.mint(paperSize: newValue)
        }
    }

    private var preview: some View {
        Group {
            if let image = try? TargetGenerator.makePreviewImage(spec: previewSpec, pixelsPerInch: 90) {
                Image(cgImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
                    .shadow(color: .black.opacity(0.1), radius: 8, y: 4)
            } else {
                ProgressView().frame(height: 320)
            }
        }
    }

    private var paperPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Paper size", systemImage: "doc")
                .font(.subheadline.bold())
            Picker("Paper size", selection: $paperSize) {
                ForEach(PaperSize.allCases) { size in
                    Text(size.displayName).tag(size)
                }
            }
            .pickerStyle(.segmented)
            Text(paperSize.dimensionsText)
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sqCard()
    }

    private var riflePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Rifle profile", systemImage: "scope")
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
                    Spacer()
                    Text("\(profiles.selected.clickValueMOA, format: .number) MOA · \(Int(profiles.selected.distanceYards)) yd")
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sqCard()
    }

    private var costRow: some View {
        HStack {
            Image(systemName: "ticket.fill").foregroundStyle(.sqOrange)
            if ledger.canGenerate {
                Text("Uses 1 credit").font(.subheadline)
                Spacer()
                Text("Balance: \(ledger.balance)").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("You're out of credits").font(.subheadline)
                Spacer()
                Button("Buy credits") { router.push(.store) }
                    .font(.subheadline.bold())
                    .foregroundStyle(.sqOrange)
            }
        }
        .sqCard()
    }

    private var generateButton: some View {
        Button {
            generate()
        } label: {
            Text(ledger.balance == 1 ? "Generate Free Target" : "Generate Target")
                .bold()
                .frame(maxWidth: .infinity)
                .padding()
                .background(ledger.canGenerate ? Color.sqOrange : Color.gray, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(!ledger.canGenerate)
    }

    private func generate() {
        let spec = TargetSpec.mint(paperSize: paperSize)
        guard ledger.spend(for: spec.serial) else { return }
        let profile = profiles.selected
        let session = ZeroingSession(
            serial: spec.serial,
            paperSize: paperSize,
            createdAt: spec.createdAt,
            profile: profile
        )
        sessions.upsert(session)
        router.path.removeLast() // drop Generate
        router.push(.session(session.id))
    }
}
