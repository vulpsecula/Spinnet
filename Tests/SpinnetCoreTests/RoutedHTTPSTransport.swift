import XCTest
@testable import SpinnetCore

final class RoutedHTTPSTransport: HTTPSTransport {
    struct Route {
        var response: HTTPSTransportResponse?
        var delay: TimeInterval = 0
    }

    private let lock = NSLock()
    private var routes: [String: Route]
    private var sent: [HTTPSTransportRequest] = []

    init(_ routes: [String: Route] = [:]) { self.routes = routes }

    var requests: [HTTPSTransportRequest] { lock.withLock { sent } }

    func send(_ request: HTTPSTransportRequest) throws -> HTTPSTransportResponse {
        let route = lock.withLock { () -> Route? in
            sent.append(request)
            return routes[request.url.host ?? ""]
        }
        if let delay = route?.delay, delay > 0 { Thread.sleep(forTimeInterval: delay) }
        guard let response = route?.response else { throw HTTPSTransportError.connectionFailed }
        return response
    }

    func answer(_ host: String, with route: Route) {
        lock.withLock { routes[host] = route }
    }

    static func json(_ body: String, status: Int = 200, delay: TimeInterval = 0) -> Route {
        Route(response: ScriptedHTTPSTransport.json(body, status: status), delay: delay)
    }
}
