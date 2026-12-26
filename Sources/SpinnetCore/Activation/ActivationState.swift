import Foundation

public enum ActivationState: Equatable, Sendable {
    case sourceBuild
    case trial(daysLeft: Int)
    case trialEnded
    case activated(ActivationCode)

    public init(isOfficialBuild: Bool, activation: ActivationCode?, trialStart: Date, now: Date) {
        guard isOfficialBuild else { self = .sourceBuild; return }
        if let activation { self = .activated(activation); return }
        let elapsed = max(0, now.timeIntervalSince(trialStart))
        let remaining = TimeInterval(Trial.days) * Trial.day - elapsed
        self = remaining > 0 ? .trial(daysLeft: Int((remaining / Trial.day).rounded(.up))) : .trialEnded
    }
}

public enum Trial {
    public static let days = 30
    static let day: TimeInterval = 24 * 60 * 60
}

public enum ActivationReminder {
    public static let interval: TimeInterval = 24 * 60 * 60

    public static func isDue(state: ActivationState, lastShown: Date?, now: Date) -> Bool {
        guard state == .trialEnded else { return false }
        guard let lastShown else { return true }
        // A reminder recorded in the future means the clock went back.
        return lastShown > now || now.timeIntervalSince(lastShown) >= interval
    }
}
