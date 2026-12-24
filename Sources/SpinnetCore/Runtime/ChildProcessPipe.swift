import Darwin
import Foundation

extension Pipe {
    /// Writing to a child that has exited throws instead of raising SIGPIPE,
    /// which would end the Host. Every pipe a child reads from needs this.
    func throwingOnBrokenPipe() -> Pipe {
        _ = fcntl(fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        return self
    }
}
