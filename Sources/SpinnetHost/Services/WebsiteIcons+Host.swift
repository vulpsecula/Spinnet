import SpinnetCore

extension WebsiteIcons {
    /// The icons the running Host keeps; nil in tests, which reach no network.
    nonisolated(unsafe) static var current: WebsiteIcons?
}
