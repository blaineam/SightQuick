import Foundation

/// Reads launch arguments used by the screenshot pipeline to seed deterministic
/// demo state and deep-link into a screen. No PII is ever shown in demo mode.
enum LaunchConfig {
    /// `-SQDemo 1` seeds demo sessions + a healthy credit balance.
    static var isDemo: Bool {
        UserDefaults.standard.bool(forKey: "SQDemo")
            || ProcessInfo.processInfo.arguments.contains("-SQDemoOn")
    }

    /// `-SQRoute generate|store|settings|session` deep-links on launch.
    static var route: String? {
        UserDefaults.standard.string(forKey: "SQRoute")
    }

    static var demoCredits: Int {
        let v = UserDefaults.standard.integer(forKey: "SQDemoCredits")
        return v > 0 ? v : 12
    }
}
