import SpinnetCore

public extension HostTask {
    static func sample(_ title: String = "Upgrade", _ state: State = .running, stage: String = "fetching",
                       output: String? = nil) -> HostTask {
        var task = HostTask(title: HostText(key: title, arguments: []), state: state, stage: stage)
        task.output = output
        return task
    }
}
