import SwiftUI
import SightKit

struct SettingsView: View {
    @Environment(ProfileStore.self) private var profiles
    @State private var editing: RifleProfile?
    @State private var isNew = false

    var body: some View {
        List {
            Section {
                ForEach(profiles.profiles) { profile in
                    Button {
                        profiles.select(profile.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.name).foregroundStyle(.primary)
                                Text("\(clickLabel(profile.clickValueMOA)) MOA/click · \(Int(profile.distanceYards)) yd")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if profile.id == profiles.selectedID {
                                Image(systemName: "checkmark").foregroundStyle(.sqOrange).bold()
                            }
                            Button {
                                isNew = false
                                editing = profile
                            } label: {
                                Image(systemName: "pencil").foregroundStyle(.sqOrange)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .onDelete { indexSet in
                    indexSet.map { profiles.profiles[$0] }.forEach(profiles.delete)
                }
                Button {
                    isNew = true
                    editing = RifleProfile(name: "New Rifle")
                } label: {
                    Label("Add Rifle Profile", systemImage: "plus")
                }
            } header: {
                Text("Rifle Profiles")
            } footer: {
                Text("Click value and distance let SightQuick convert your group's offset into exact turret clicks.")
            }

            Section("About") {
                LabeledContent("Version", value: appVersion)
                NavigationLink {
                    HowItWorksView()
                } label: {
                    Label("How SightQuick works", systemImage: "questionmark.circle")
                }
            }
        }
        .navigationTitle("Settings")
        .sheet(item: $editing) { profile in
            ProfileEditor(profile: profile, isNew: isNew) { saved in
                profiles.upsert(saved)
            }
        }
    }

    private func clickLabel(_ value: Double) -> String {
        switch value {
        case 0.125: "⅛"
        case 0.25: "¼"
        case 0.5: "½"
        case 1.0: "1"
        default: String(format: "%.3g", value)
        }
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}

private struct ProfileEditor: View {
    @State var profile: RifleProfile
    let isNew: Bool
    let onSave: (RifleProfile) -> Void
    @Environment(\.dismiss) private var dismiss

    private let clickOptions: [Double] = [0.125, 0.25, 0.5, 1.0]

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Rifle name", text: $profile.name)
                }
                Section("Click value (MOA)") {
                    Picker("MOA per click", selection: $profile.clickValueMOA) {
                        Text("⅛").tag(0.125)
                        Text("¼").tag(0.25)
                        Text("½").tag(0.5)
                        Text("1").tag(1.0)
                    }
                    .pickerStyle(.segmented)
                }
                Section("Zero distance") {
                    Stepper("\(Int(profile.distanceYards)) yards",
                            value: $profile.distanceYards, in: 10...500, step: 5)
                }
            }
            .navigationTitle(isNew ? "New Profile" : "Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(profile)
                        dismiss()
                    }
                    .disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty)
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
                step("4", "Dial the clicks", "Adjust your turrets the exact number of clicks shown. Fire another group and scan again — SightQuick calibrates to your scope's real-world click value for a perfect zero.")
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
