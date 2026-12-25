import Foundation
@testable import ISSKit

/// JSON responses in `Fixtures/`, in the shapes Where the ISS at? documents. The positions are
/// computed for a circular orbit like the ISS's, not recorded; the TLE is the documented example
/// with its checksums.
enum Fixture {
    struct Missing: Error {
        let name: String
    }

    static func data(_ name: String, extension fileExtension: String = "json") throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: fileExtension, subdirectory: "Fixtures") else {
            throw Missing(name: name)
        }
        return try Data(contentsOf: url)
    }

    static func decode<T: Decodable>(_ type: T.Type, from name: String) throws -> T {
        try JSONDecoder().decode(T.self, from: data(name))
    }
}

/// A canned HTTP response.
struct StubResponse: Sendable {
    var status: Int
    var body: Data
    var headers: [String: String] = [:]

    static func json(_ fixture: String) throws -> StubResponse {
        try StubResponse(status: 200, body: Fixture.data(fixture))
    }

    static func status(_ status: Int, fixture: String? = nil, headers: [String: String] = [:]) throws -> StubResponse {
        StubResponse(status: status, body: try fixture.map { try Fixture.data($0) } ?? Data(), headers: headers)
    }
}

typealias StubHandler = @Sendable (URLRequest) throws -> StubResponse

/// Answers requests from a handler registered for the request's host, so every test can run in
/// parallel with a host of its own. Nothing ever reaches the network.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url, let host = url.host, let handler = StubRegistry.shared.handler(for: host) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        StubRegistry.shared.record(request)
        do {
            let stub = try handler(request)
            var headers = ["Content-Type": "application/json"]
            headers.merge(stub.headers) { _, new in new }
            guard let response = HTTPURLResponse(url: url, statusCode: stub.status, httpVersion: "HTTP/1.1", headerFields: headers) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: stub.body)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
        }
    }

    override func stopLoading() {}
}

final class StubRegistry: @unchecked Sendable {
    static let shared = StubRegistry()

    private let lock = NSLock()
    private var handlers: [String: StubHandler] = [:]
    private var requests: [URLRequest] = []

    func register(_ handler: @escaping StubHandler, for host: String) {
        lock.withLock { handlers[host.lowercased()] = handler }
    }

    func handler(for host: String) -> StubHandler? {
        lock.withLock { handlers[host.lowercased()] }
    }

    func record(_ request: URLRequest) {
        lock.withLock { requests.append(request) }
    }

    func requests(toHost host: String) -> [URLRequest] {
        lock.withLock { requests.filter { $0.url?.host?.lowercased() == host.lowercased() } }
    }
}

/// Counts calls across `@Sendable` closures.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.withLock {
            count += 1
            return count
        }
    }

    var value: Int {
        lock.withLock { count }
    }
}

/// Records the waits of a fake `sleep` without waiting.
final class SleepRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var waits: [TimeInterval] = []

    var sleep: @Sendable (TimeInterval) async throws -> Void {
        { [self] seconds in
            lock.withLock { waits.append(seconds) }
        }
    }

    var recorded: [TimeInterval] {
        lock.withLock { waits }
    }
}

/// A client on a stubbed host of its own, without throttling.
struct StubbedClient {
    let host: String
    let client: ISSClient

    init(
        userAgent: String = ISSConfiguration.defaultUserAgent,
        retryPolicy: RetryPolicy = RetryPolicy(maxRetries: 2, baseDelay: 0.01, maxDelay: 0.05),
        handler: @escaping StubHandler
    ) {
        host = "iss-\(UUID().uuidString.lowercased()).test"
        StubRegistry.shared.register(handler, for: host)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        client = ISSClient(configuration: ISSConfiguration(
            baseURL: URL(string: "https://\(host)/v1")!,
            session: URLSession(configuration: configuration),
            userAgent: userAgent,
            minimumRequestInterval: 0,
            retryPolicy: retryPolicy
        ))
    }

    var requests: [URLRequest] {
        StubRegistry.shared.requests(toHost: host)
    }

    var lastPath: String? {
        requests.last?.url?.path
    }

    var lastQuery: [String: String] {
        query(of: requests.last)
    }

    func query(of request: URLRequest?) -> [String: String] {
        guard let url = request?.url,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        else { return [:] }
        var query: [String: String] = [:]
        for item in items {
            query[item.name] = item.value ?? ""
        }
        return query
    }
}

/// A position for geometry tests.
func samplePosition(latitude: Double, longitude: Double, at seconds: TimeInterval, altitude: Double = 420, visibility: Visibility = .daylight, solar: GeoCoordinate? = nil) -> SatellitePosition {
    SatellitePosition(
        latitude: latitude,
        longitude: longitude,
        altitude: altitude,
        velocity: 27_600,
        visibility: visibility,
        footprint: 4_500,
        timestamp: Date(timeIntervalSince1970: seconds),
        solarLatitude: solar?.latitude,
        solarLongitude: solar?.longitude
    )
}
