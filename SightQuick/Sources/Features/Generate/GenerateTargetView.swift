import SwiftUI
import SightKit

struct GenerateTargetView: View {
    @Environment(Router.self) private var router
    @Environment(SessionStore.self) private var sessions
    @Environment(ProfileStore.self) private var profiles
    @Environment(CreditLedger.self) private var ledger
    @Environment(AppSettings.self) private var settings
    @Environment(ForgeryGuard.self) private var forgeryGuard

    @State private var paperSize: PaperSize = .letter
    @State private var previewSpec = TargetSpec.mint(paperSize: .letter)

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                preview
                paperPicker
                profilePicker
                gridNote
                costRow
                generateButton
            }
            .padding()
        }
        .navigationTitle("New Target")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: paperSize) { previewSpec = makeSpec() }
        .onAppear { previewSpec = makeSpec() }
    }

    // Printed targets are gridless (works at any distance); the grid is shown
    // virtually over the photo at scan time, sized to the rifle profile.
    private func makeSpec(serial: String = TargetSerial.mintSerial()) -> TargetSpec {
        TargetSpec(serial: serial, paperSize: paperSize, system: settings.system)
    }

    private var gridNote: some View {
        Label("No grid is printed — SightQuick overlays a MOA/MIL grid on your photo when you scan, sized to your profile.",
              systemImage: "grid")
            .font(.caption).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sqCard()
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
                    Spacer()
                    Text(paperSize.dimensionsText).foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
            }
            if paperSize.isLargeFormat {
                Label("Take the PDF to a print shop for this size.", systemImage: "printer.dotmatrix")
                    .font(.caption).foregroundStyle(.secondary)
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
                    Spacer()
                    Text(profileSummary(profiles.selected)).foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
                }
            }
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
        let blocked = !ledger.canGenerate || forgeryGuard.isLocked
        return Button {
            generate()
        } label: {
            Text(forgeryGuard.isLocked ? "Locked \(forgeryGuard.lockoutText)" : (ledger.balance == 1 ? "Generate Free Target" : "Generate Target"))
                .bold()
                .frame(maxWidth: .infinity)
                .padding()
                .background(blocked ? Color.gray : Color.sqOrange, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .disabled(blocked)
    }

    private func generate() {
        let spec = makeSpec()
        guard ledger.spend(for: spec.serial) else { return }
        let session = ZeroingSession(
            serial: spec.serial,
            paperSize: paperSize,
            system: settings.system,
            createdAt: spec.createdAt,
            profile: profiles.selected
        )
        sessions.upsert(session)
        router.path.removeLast() // drop Generate
        router.push(.session(session.id))
    }
}
