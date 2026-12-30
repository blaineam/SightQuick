import SwiftUI
import MillerKit
import SightKit

struct SettingsView: View {
    @Environment(ProfileStore.self) private var profiles
    @Environment(AppSettings.self) private var settings
    @Environment(ForgeryGuard.self) private var forgeryGuard
    @Environment(Membership.self) private var membership
    @State private var editing: ProfileDraft?

    var body: some View {
        @Bindable var settings = settings
        return List {
            Section {
                Picker("Units", selection: $settings.system) {
                    ForEach(MeasurementSystem.allCases) { Text($0.displayName).tag($0) }
                }
                .accessibilityIdentifier("settings.units")
            } header: {
                Text("Units")
            } footer: {
                Text("Defaults to your region. Sets on-screen measurements and the grid (¼\u{2033} or 1 cm) on new targets.")
            }

            Section {
                ForEach(profiles.profiles) { profile in
                    Button {
                        profiles.select(profile.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.name).foregroundStyle(.primary)
                                Text(summary(profile)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if profile.id == profiles.selectedID {
                                Image(systemName: "checkmark").foregroundStyle(.sqOrange).bold()
                                    .accessibilityLabel("Selected")
                                    .accessibilityIdentifier("settings.profile.\(profile.name).selected")
                            }
                            Button {
                                editing = ProfileDraft(profile: profile, isNew: false)
                            } label: {
                                Image(systemName: "pencil").foregroundStyle(.sqOrange)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Edit \(profile.name)")
                            .accessibilityIdentifier("settings.profile.\(profile.name).edit")
                        }
                    }
                    .accessibilityIdentifier("settings.profile.\(profile.name)")
                    // The store keeps at least one profile; don't offer a
                    // swipe-delete it would refuse (the row vanished anyway).
                    .deleteDisabled(profiles.profiles.count <= 1)
                }
                .onDelete { indexSet in
                    indexSet.map { profiles.profiles[$0] }.forEach(profiles.delete)
                }
                Button {
                    editing = ProfileDraft(profile: Profile(name: "New Profile"), isNew: true)
                } label: {
                    Label("Add Profile", systemImage: "plus")
                }
                .accessibilityIdentifier("settings.addProfile")
            } header: {
                Text("Sighting Profiles")
            } footer: {
                Text("Pick the discipline, your optic's click value, and the zero distance so SightQuick can turn a group into exact clicks (or sight movement for archery).")
            }

            // DEBUG-only: a user-tappable reset would make the escalating
            // lockout decorative in production. Wrongly-flagged users go
            // through support (duplicate checks already only warn). Hidden in
            // demo mode so App Store screenshots match the shipping UI.
            #if DEBUG
            if !LaunchConfig.isDemo {
            Section {
                if forgeryGuard.isLocked {
                    LabeledContent("Status", value: "Locked \(forgeryGuard.lockoutText)")
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("settings.lockStatus")
                }
                Button(role: .destructive) { forgeryGuard.reset() } label: {
                    Label("Reset anti-abuse lock", systemImage: "lock.open")
                }
                .accessibilityIdentifier("settings.resetLock")
                .disabled(!forgeryGuard.isLocked && forgeryGuard.forgeryCount == 0)
            } header: {
                Text("Troubleshooting (debug)")
            } footer: {
                Text("Clears the forgery lockout on this device. Use if a valid target was wrongly flagged.")
            }
            }
            #endif

            Section("How it works") {
                NavigationLink { HowItWorksView() } label: {
                    Label("How SightQuick works", systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("settings.howItWorks")
            }

            if membership.isOffered {
                Section {
                    NavigationLink(value: Route.suite) {
                        Label("Miller Suite", systemImage: "infinity")
                    }
                    .accessibilityIdentifier("settings.suite")
                }
            }

            SupportSection(app: .sightQuick)
            LoveThisAppSection(app: .sightQuick)
            // Was a hand-rolled Info.plist read with no privacy row.
            // AboutSection owns the version and the one policy URL.
            AboutSection(app: .sightQuick)
        }
        .cappedWhenWide(background: Color(.systemGroupedBackground))
        .navigationTitle("Settings")
        .sheet(item: $editing) { draft in
            ProfileEditor(profile: draft.profile, isNew: draft.isNew) { profiles.upsert($0) }
        }
    }

    private func summary(_ p: Profile) -> String {
        switch p.discipline {
        case .archery: "Archery · \(p.distanceText)"
        case .rifle, .pistol:
            "\(p.discipline.displayName) · \(clickLabel(p)) · \(p.distanceText)"
        }
    }

    private func clickLabel(_ p: Profile) -> String {
        let v: String
        switch (p.clickUnit, p.clickValue) {
        case (.moa, 0.125): v = "⅛"
        case (.moa, 0.25): v = "¼"
        case (.moa, 0.5): v = "½"
        case (.moa, 1.0): v = "1"
        default: v = String(format: "%g", p.clickValue)
        }
        return "\(v) \(p.clickUnit.displayName)/click"
    }

}

/// The profile being edited, and whether it's new. `isNew` travels WITH the
/// sheet item: as a separate @State it was read stale by the sheet's content,
/// so "Add Profile" opened a sheet titled "Edit Profile".
private struct ProfileDraft: Identifiable {
    let profile: Profile
    let isNew: Bool
    var id: UUID { profile.id }
}

private struct ProfileEditor: View {
    @State var profile: Profile
    let isNew: Bool
    let onSave: (Profile) -> Void
    @Environment(\.dismiss) private var dismiss

    private func clickValues(_ unit: ClickUnit) -> [Double] {
        unit == .moa ? [0.125, 0.25, 0.5, 1.0] : [0.05, 0.1, 0.2, 0.25]
    }
    private func clickValueLabel(_ unit: ClickUnit, _ v: Double) -> String {
        if unit == .moa {
            switch v { case 0.125: return "⅛"; case 0.25: return "¼"; case 0.5: return "½"; case 1.0: return "1"; default: return String(format: "%g", v) }
        }
        return String(format: "%g", v)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Profile name", text: $profile.name)
                        .accessibilityIdentifier("profileEditor.name")
                }
                Section("Discipline") {
                    Picker("Discipline", selection: $profile.discipline) {
                        ForEach(Discipline.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("profileEditor.discipline")
                }

                if profile.discipline.usesClicks {
                    Section("Optic adjustment") {
                        Picker("Click unit", selection: $profile.clickUnit) {
                            ForEach(ClickUnit.allCases) { Text($0.displayName).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("profileEditor.clickUnit")
                        .onChange(of: profile.clickUnit) { _, newUnit in
                            // Snap to a sensible default for the unit.
                            profile.clickValue = newUnit == .moa ? 0.25 : 0.1
                        }
                        Picker("Per click", selection: $profile.clickValue) {
                            ForEach(clickValues(profile.clickUnit), id: \.self) { v in
                                Text("\(clickValueLabel(profile.clickUnit, v)) \(profile.clickUnit.displayName)").tag(v)
                            }
                        }
                        .accessibilityIdentifier("profileEditor.perClick")
                    }
                }

                Section("Zero distance") {
                    Stepper("\(Int(profile.distanceValue)) \(profile.distanceUnit.short)",
                            value: $profile.distanceValue, in: 5...1000, step: 5)
                        .accessibilityIdentifier("profileEditor.distance")
                    Picker("Distance unit", selection: $profile.distanceUnit) {
                        ForEach(DistanceUnit.allCases) { Text($0.short).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("profileEditor.distanceUnit")
                }
            }
            .navigationTitle(isNew ? "New Profile" : "Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("profileEditor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(profile); dismiss() }
                        .disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .accessibilityIdentifier("profileEditor.save")
                }
            }
        }
    }
}

private struct HowItWorksView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                step("1", "Generate & print", "Each target is uniquely coded with a QR so the app knows its exact size and grid — and so each printout is good for one zeroing.")
                step("2", "Shoot a group", "Fire three or more shots at the orange dot from a steady rest.")
                step("3", "Scan it", "Photograph the page. SightQuick straightens it, finds your holes, and measures them against the aim point.")
                step("4", "Dial it in", "Rifle/pistol: adjust your turrets the exact clicks shown, then fire another group to calibrate. Archery: move your sight toward the group and re-scan. Repeat until centered.")
            }
            .padding()
        }
        .navigationTitle("How it works")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ n: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(.sqOrange)
                Text(n).font(.headline.bold()).foregroundStyle(.white)
            }.frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(body).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
