import AppKit
import Darwin
import SpinnetCore
import SpinnetReviewedTools

// sudo invokes this signed executable. Its sole stdout value is the password;
// errors, cancellations and command context are never written to that stream.
if CommandLine.arguments == [CommandLine.arguments[0], "--verify"] { exit(0) }
func runAskpass() throws -> Int32 {
    guard getuid() != 0, let socket = ProcessInfo.processInfo.environment[HomebrewAskpass.socketEnvironment] else { return 77 }
    let checking = CommandLine.arguments.count == 2 && CommandLine.arguments[1] == "--check"
    if !checking { try HomebrewAskpass.verifySudoParent() }
    let fd = try HomebrewAskpass.connect(socket)
    defer { close(fd) }
    let context = try HomebrewAskpass.receiveContext(fd)
    // Signed packaging probe exercises mutual peer validation without UI,
    // passwords, sudo, or a Homebrew mutation.
    if checking { return 0 }
    // The signed runner's opt-in sudo probe reaches every production guard,
    // then cancels without opening a window, reading or emitting a password.
    if context.verificationOnly {
        FileHandle.standardError.write(Data("Spinnet sudo askpass verified; cancelled without credentials\n".utf8))
        return 1
    }
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    // The helper sits in Spinnet.app/Contents/Helpers; badge the lock with
    // that App's icon.
    let helpers = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
    let app = helpers.deletingLastPathComponent().deletingLastPathComponent()
    let hostIcon = app.pathExtension == "app" ? NSWorkspace.shared.icon(forFile: app.path) : nil
    let prompt = PasswordPrompt(command: context.command, hostIcon: hostIcon)
    let password = prompt.password
    var valid = true
    let timer = Timer(timeInterval: 0.2, repeats: true) { _ in
        var event = pollfd(fd: fd, events: Int16(POLLIN | POLLHUP), revents: 0)
        if poll(&event, 1, 0) > 0 {
            valid = false
            prompt.abort()
        }
    }
    RunLoop.main.add(timer, forMode: .common)
    RunLoop.main.add(timer, forMode: .modalPanel)
    let answer = prompt.run()
    timer.invalidate()
    defer { password.stringValue = "" }
    guard valid, answer == .OK else { return 1 }
    var bytes = Data(password.stringValue.utf8)
    guard !bytes.isEmpty, bytes.count <= 4096, !bytes.contains(10), !bytes.contains(0) else { return 1 }
    bytes.append(10)
    defer { bytes.resetBytes(in: 0..<bytes.count) }
    // The password travels only through sudo's stdout pipe, never the context
    // socket, logging, subprocess argv or environment.
    try FileHandle.standardOutput.write(contentsOf: bytes)
    return 0
}
do { exit(try runAskpass()) } catch {
    FileHandle.standardError.write(Data("Spinnet could not verify the password request. No password was sent.\n".utf8))
    exit(1)
}
