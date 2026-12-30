//
//  SightQuickPaywallContent.swift
//  SightQuick
//
//  What SightQuick's paywall shows. Buying stays in the app's own store.
//

import SwiftUI
import MillerSuite

extension SuiteShowcaseStyle {
    static let sightquick = SuiteShowcaseStyle(
        light: SuiteTheme(background: ["#FFFFFF", "#FFF6F0"], surface: "#FFF4EC", surfaceStroke: "#ECD8CC", accent: ["#C94807", "#C23A12"],
                                  textPrimary: "#1F0C0D", textSecondary: "#70564A", titleDesign: .standard),
        dark: SuiteTheme(background: ["#140803", "#2A1206"], surface: "#33170A", surfaceStroke: "#5C3018", accent: ["#C94807", "#C23A12"],
                                  textPrimary: "#FFFFFF", textSecondary: "#E8CDBD", titleDesign: .standard))
}

extension SuiteShowcaseContent {
    /// - Parameters:
    ///   - thanks: takes the place of the "free for everyone" line, for example for someone who bought the app before it went free.
    ///   - balance: how many credits are left ("12 credits remaining"), shown with the packs. Nil for a member.
    @MainActor static func sightquick(thanks: String? = nil, balance: String? = nil) -> SuiteShowcaseContent {
        func picture(_ name: String, from: CGFloat = 520) -> AnyViewBox { AnyViewBox(PaywallPicture(narrow: "Paywall-\(name)", wide: "Paywall-\(name)-wide", from: from)) }
        func pack(_ id: String, _ title: String, _ picture: String) -> Pack { Pack(productID: id, title: title, art: AnyViewBox(SuiteFill(Image("Paywall-\(picture)")))) }
        return SuiteShowcaseContent(
            appName: "SightQuick",
            headline: String(localized: "Zeroed in\nminutes"),
            subheadline: String(localized: "Print a target, shoot a group, take a photo. SightQuick does the math."),
            hero: picture("hero"),
            sections: [
                .card(.init(title: String(localized: "Snap your group"),
                            detail: String(localized: "One photo finds every shot and measures the group."),
                            artHeight: 210, art: picture("snap-your-group"))),
                .card(.init(title: String(localized: "Get the exact clicks"),
                            detail: String(localized: "Left, right, up or down, worked out for your own scope."),
                            artHeight: 190, art: picture("get-the-exact-clicks"))),
                .shelf(title: String(localized: "Targets"), detail: [balance.map { "\($0)." }, String(localized: "One credit makes one target. Photograph it as often as you need.")].compactMap { $0 }.joined(separator: " "), packs: [
                    pack("com.blainemiller.SightQuick.credits5", String(localized: "5 targets"), "pack-5"),
                    pack("com.blainemiller.SightQuick.credits20", String(localized: "20 targets"), "pack-20"),
                    pack("com.blainemiller.SightQuick.credits1", String(localized: "1 target"), "pack-1")
                ], width: 208, aspect: 1.38),
            ],
            featured: ["com.blainemiller.SightQuick.credits5", "com.blainemiller.SightQuick.credits20", "com.blainemiller.SightQuick.credits1"],
            preselected: "com.blainemiller.SightQuick.credits5",
            bundlesTitle: String(localized: "Or unlock every app I make"),
            bundles: [
                .init(tier: .suite, title: String(localized: "Miller Suite"), detail: String(localized: "SightQuick and every utility."),
                      art: AnyViewBox(PaywallBundles.wall(.suite, own: "com.blainemiller.SightQuick", colors: [Color(red: 0.247, green: 0.420, blue: 1.000), Color(red: 0.059, green: 0.639, blue: 0.780)]))),
                .init(tier: .ultimate, title: String(localized: "Ultimate"), detail: String(localized: "Every app and every game."),
                      art: AnyViewBox(PaywallBundles.wall(.ultimate, own: "com.blainemiller.SightQuick", colors: [Color(red: 0.247, green: 0.420, blue: 1.000), Color(red: 0.627, green: 0.169, blue: 0.878)]))),
            ],
            freeNote: thanks ?? String(localized: "Free for everyone: your profiles, your results and re-scans of a target you have."),
            termsURL: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!,
            privacyURL: URL(string: "https://wemiller.com/privacy/")!)
    }
}
