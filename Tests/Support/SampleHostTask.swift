import SpinnetCore

public extension HostTask {
    /// A Task as a Host test needs it: named by its operation alone.
    static func sample(_ title: String = "Upgrade", _ state: State = .running, stage: String = "fetching",
                       output: String? = nil) -> HostTask {
        var task = HostTask(title: HostText(key: title, arguments: []), state: state, stage: stage)
        task.output = output
        return task
    }
}
