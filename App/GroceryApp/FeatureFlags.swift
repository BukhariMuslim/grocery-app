import Foundation

/// Feature flags, read only by the app target. The composer uses them to choose implementations;
/// features never check flags themselves.
nonisolated struct FeatureFlags: Sendable {
    enum Flag: String, CaseIterable, Sendable {
        case cartRecommendations
        case deliveryTracking
    }

    private let disabled: Set<Flag>

    init(disabled: Set<Flag> = []) {
        self.disabled = disabled
    }

    /// `-disable-flag cartRecommendations` turns a flag off for a launch (demos, manual checks).
    init(arguments: [String]) {
        var disabled = Set<Flag>()
        for (index, argument) in arguments.enumerated() where argument == "-disable-flag" && index + 1 < arguments.count {
            if let flag = Flag(rawValue: arguments[index + 1]) { disabled.insert(flag) }
        }
        self.init(disabled: disabled)
    }

    func isEnabled(_ flag: Flag) -> Bool {
        !disabled.contains(flag)
    }
}
