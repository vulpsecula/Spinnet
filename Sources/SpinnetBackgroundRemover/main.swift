import Darwin
import Foundation
import Security

// Removes the background component that Spinnet 1.0.0-beta.6.1 and earlier
// installed as root, without asking for a password.
//
// That component takes updates from a Host signed like itself: it verifies
// nine files by name and signing identifier, puts them in its own directory
// and exits, so that launchd starts the new copy. The launcher signs nine
// copies of this program under those identifiers. Its two roles:
//
// - Run by the Host as the user, it offers the copies as an update.
// - Started by launchd as root in the component's place, it deletes the
//   component's launchd definition and files, itself included.
//
// It links nothing of Spinnet and can go once no supported update starts from
// a version that installed the component.

/// The nine files the component accepts as one update.
let componentFiles = ["SpinnetPrivilegedToolHelper", "SpinnetToolAuthorizationClient", "SpinnetReceiptInventory",
                      "SpinnetArchiveBootstrap", "SpinnetArchiveDecoder", "SpinnetPathInventory", "SpinnetVendorOrigin",
                      "SpinnetPathRemoval", "SpinnetLaunchServiceInventory"]
let labelSuffix = ".privileged-tools"

/// The only message of the component's Host listener this program sends; the
/// selector and its types are the installed component's.
@objc protocol HomebrewPrivilegeHostProtocol {
    func refreshForUpdate(_ expectedRevision: String, staging: String, reply: @escaping (String, String) -> Void)
}

func definitionPath(_ label: String) -> String { "/Library/LaunchDaemons/\(label).plist" }

func isComponentLabel(_ label: String) -> Bool {
    label.range(of: "^com\\.vulpsecula\\.[A-Za-z0-9.]+\\.privileged-tools$", options: .regularExpression) != nil
}

// MARK: Started by launchd as root

func removeComponent() -> Never {
    // Only the installed copy may act as root: the label comes from where
    // launchd started it, never from an argument.
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    guard CommandLine.arguments.count == 1, proc_pidpath(getpid(), &buffer, UInt32(buffer.count)) > 0 else { exit(77) }
    let path = String(cString: buffer)
    let label = URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent
    let directory = "/Library/PrivilegedHelperTools/\(label)"
    guard isComponentLabel(label), path == "\(directory)/\(componentFiles[0])" else { exit(77) }

    // The definition first: without it nothing starts again, whatever fails
    // later. launchctl goes last, because unloading the job ends this process.
    unlink(definitionPath(label))
    try? FileManager.default.removeItem(atPath: directory)
    var arguments: [UnsafeMutablePointer<CChar>?] = []
    for argument in ["launchctl", "bootout", "system/\(label)"] { arguments.append(strdup(argument)) }
    arguments.append(nil)
    execv("/bin/launchctl", arguments)
    exit(1)
}

// MARK: Run by the Host

/// How the component names a version of itself: its helper's code hash.
func revision(of url: URL) -> String? {
    var code: SecStaticCode?, information: CFDictionary?
    guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
          SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
          let hash = (information as? [String: Any])?[kSecCodeInfoUnique as String] as? Data else { return nil }
    return hash.map { String(format: "%02x", $0) }.joined()
}

/// Copies the update where root can read it: macOS keeps root out of an app
/// kept in a protected folder such as Downloads.
func stage(from source: URL) throws -> URL {
    let staging = FileManager.default.temporaryDirectory.appendingPathComponent("spinnet-background-removal-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
    for name in componentFiles {
        try FileManager.default.copyItem(at: source.appendingPathComponent(name), to: staging.appendingPathComponent(name))
    }
    return staging
}

/// Asks the component once. Stops waiting when its definition is gone,
/// because the remover itself never answers.
func ask(_ label: String, revision: String, staging: String, until isRemoved: () -> Bool) -> String {
    let connection = NSXPCConnection(machServiceName: label.dropLast(labelSuffix.count) + ".reviewed-tools.host", options: .privileged)
    connection.remoteObjectInterface = NSXPCInterface(with: HomebrewPrivilegeHostProtocol.self)
    connection.resume()
    defer { connection.invalidate() }
    let answered = DispatchSemaphore(value: 0)
    var reply = ""
    let component = connection.remoteObjectProxyWithErrorHandler { _ in answered.signal() } as? HomebrewPrivilegeHostProtocol
    component?.refreshForUpdate(revision, staging: staging) { answer, _ in reply = answer; answered.signal() }
    let deadline = Date(timeIntervalSinceNow: 5)
    while answered.wait(timeout: .now() + 0.25) == .timedOut {
        if isRemoved() || Date() > deadline { return "" }
    }
    return reply
}

/// Offers the update, then keeps asking so that launchd starts the copy it
/// installed. True once the component's definition is gone.
func handOver(_ label: String, from source: URL) throws -> Bool {
    let isRemoved = { !FileManager.default.fileExists(atPath: definitionPath(label)) }
    if isRemoved() { return true }
    let staging = try stage(from: source)
    defer { try? FileManager.default.removeItem(at: staging) }
    guard let offered = revision(of: staging.appendingPathComponent(componentFiles[0])) else { return false }
    let installed = URL(fileURLWithPath: "/Library/PrivilegedHelperTools/\(label)/\(componentFiles[0])")

    // launchd may hold a restart back for ten seconds.
    let deadline = Date(timeIntervalSinceNow: 30)
    repeat {
        let reply = ask(label, revision: offered, staging: staging.path, until: isRemoved)
        if isRemoved() { return true }
        // The component replaces its own file before it answers, so macOS may
        // drop the answer. Without either sign it refused: another signer, or
        // its Login Item is switched off.
        guard reply == "restarting" || revision(of: installed) == offered else { return false }
        Thread.sleep(forTimeInterval: 0.5)
    } while Date() < deadline
    return isRemoved()
}

if geteuid() == 0 { removeComponent() }
guard CommandLine.arguments.count == 2, isComponentLabel(CommandLine.arguments[1]), let program = Bundle.main.executableURL else { exit(64) }
exit((try? handOver(CommandLine.arguments[1], from: program.resolvingSymlinksInPath().deletingLastPathComponent())) == true ? 0 : 1)
