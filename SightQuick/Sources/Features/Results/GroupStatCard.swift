import SwiftUI
import SightKit

/// The group-quality headline: extreme spread + mean radius, in the shooter's
/// linear and angular units. The number reloaders and competitors care about.
struct GroupStatCard: View {
    let group: ShotGroup
    let profile: Profile
    let system: MeasurementSystem

    private var isAngular: Bool { profile.discipline != .archery }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("Group", systemImage: "scope").font(.subheadline.bold())
                Spacer()
                Text("\(group.shots.count) shots · \(profile.distanceText)")
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("session.groupStat")
            }
            HStack(spacing: 12) {
                stat(title: "Group size",
                     big: angularText(group.extremeSpreadInches) ?? system.length(group.extremeSpreadInches),
                     sub: angularText(group.extremeSpreadInches) != nil ? system.length(group.extremeSpreadInches) : "extreme spread")
                Divider().frame(height: 54)
                stat(title: "Mean radius",
                     big: angularText(group.meanRadiusInches) ?? system.length(group.meanRadiusInches),
                     sub: angularText(group.meanRadiusInches) != nil ? system.length(group.meanRadiusInches) : "avg from center")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.quaternary))
    }

    private func stat(title: String, big: String, sub: String) -> some View {
        VStack(spacing: 3) {
            Text(title.uppercased()).font(.caption2.bold()).foregroundStyle(.secondary)
            Text(big).font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
                .minimumScaleFactor(0.6).lineLimit(1)
            Text(sub).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// Angular size string (e.g. "0.7 MOA"), or nil for archery.
    private func angularText(_ inches: Double) -> String? {
        guard isAngular, profile.inchesPerAngularUnit > 0 else { return nil }
        return String(format: "%.2g %@", profile.angularSize(inches: inches), profile.angularUnitName)
    }
}
