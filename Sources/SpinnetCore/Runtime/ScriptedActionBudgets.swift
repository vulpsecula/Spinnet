import Foundation

/// These budgets are a published contract Plugin authors rely on;
/// `ScriptedActionBudgetsTests` checks them against the documentation.
public enum ScriptedActionBudgets {

    public static let progressDelay: TimeInterval = 0.5

    public static let actionDeadline: TimeInterval = 4

    public static let helperIdleExit: TimeInterval = 30

    public static let helperGracefulExit: TimeInterval = 0.25

    public static let helperPhysFootprintBytes: UInt64 = 64 * 1024 * 1024

    public static let footprintSampleInterval: TimeInterval = 0.1

    public static let consecutiveFootprintSamples = 2

    public static let activeHelperIncrementalFootprintBytes: UInt64 = 6 * 1024 * 1024

    public static let maximumMessageBytes = 1_048_576

    public static let viewStateBytes = 64 * 1024

    public static let viewDescriptionBytes = 256 * 1024

    public static var viewEventDeadline: TimeInterval { actionDeadline }

    public static let fieldChangeDebounce: TimeInterval = 0.1

    public static let selectionChangeSettle: TimeInterval = 0.25

    public static let viewUpdateAfterPauseWarm: TimeInterval = 0.15
    public static let viewUpdateAfterPauseCold: TimeInterval = 0.3

    public static let hostFetchedSectionDeadline: TimeInterval = 15

    public static var terminalStateCeiling: TimeInterval {
        actionDeadline + helperGracefulExit
    }
}
