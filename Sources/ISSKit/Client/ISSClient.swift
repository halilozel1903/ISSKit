import Foundation

/// A client for the [Where the ISS at?](https://wheretheiss.at) API.
///
/// ```swift
/// let iss = ISSClient()
/// let now = try await iss.position()                              // the ISS right now
/// let track = try await iss.groundTrack(past: 45 * 60, future: 90 * 60)
/// let place = try await iss.coordinates(now.coordinate)          // time zone and country below
/// for try await position in iss.livePositions(every: 5) { … }
/// ```
///
/// The API is free and needs no key, but asks clients to stay at or below about one request per
/// second. Every request of a client waits its turn in one ``RequestThrottle``, so share one
/// client per app. The client is `Sendable`.
public final class ISSClient: Sendable {
    /// The NORAD catalog id of the International Space Station, the API's only satellite.
    public static let issID = 25544

    /// A client with the default configuration.
    public static let shared = ISSClient()

    public let configuration: ISSConfiguration
    public let throttle: RequestThrottle

    public init(configuration: ISSConfiguration = ISSConfiguration()) {
        self.configuration = configuration
        self.throttle = RequestThrottle(minimumInterval: configuration.minimumRequestInterval)
    }

    /// A client with its own throttle, for tests or to share one throttle between clients.
    public init(configuration: ISSConfiguration, throttle: RequestThrottle) {
        self.configuration = configuration
        self.throttle = throttle
    }

    // MARK: - Satellites

    /// The satellites the API knows (`GET /satellites`).
    public func satellites() async throws -> [Satellite] {
        try await get("satellites")
    }

    /// Where the satellite is now, or at `date` (`GET /satellites/{id}`).
    public func position(of satelliteID: Int = ISSClient.issID, at date: Date? = nil, units: DistanceUnit = .kilometers) async throws -> SatellitePosition {
        var query = [URLQueryItem(name: "units", value: units.rawValue)]
        if let date {
            query.append(URLQueryItem(name: "timestamp", value: Self.timestamp(date)))
        }
        return try await get("satellites/\(satelliteID)", query: query)
    }

    /// Where the satellite is at up to 10 moments (`GET /satellites/{id}/positions`).
    ///
    /// Throws ``ISSError/invalidRequest(_:)`` for no dates or more than 10; use
    /// ``positions(of:batchedAt:units:)`` or ``groundTrack(of:around:past:future:step:units:)``
    /// for more.
    public func positions(of satelliteID: Int = ISSClient.issID, at dates: [Date], units: DistanceUnit = .kilometers) async throws -> [SatellitePosition] {
        guard !dates.isEmpty else {
            throw ISSError.invalidRequest("positions needs at least one timestamp")
        }
        guard dates.count <= GroundTrack.maxTimestampsPerRequest else {
            throw ISSError.invalidRequest("positions takes at most \(GroundTrack.maxTimestampsPerRequest) timestamps, got \(dates.count)")
        }
        let positions: [SatellitePosition] = try await get("satellites/\(satelliteID)/positions", query: [
            URLQueryItem(name: "timestamps", value: dates.map(Self.timestamp).joined(separator: ",")),
            URLQueryItem(name: "units", value: units.rawValue),
        ])
        return positions.sorted { $0.timestamp < $1.timestamp }
    }

    /// Where the satellite is at any number of moments: one request per 10 timestamps, one after
    /// the other at the client's request rate. Duplicate whole seconds are asked for once.
    public func positions(of satelliteID: Int = ISSClient.issID, batchedAt dates: [Date], units: DistanceUnit = .kilometers) async throws -> [SatellitePosition] {
        var seen = Set<Int>()
        let unique = dates
            .sorted()
            .filter { seen.insert(Int($0.timeIntervalSince1970.rounded(.down))).inserted }
        var result: [SatellitePosition] = []
        for batch in GroundTrack.batches(unique) {
            try Task.checkCancellation()
            result += try await positions(of: satelliteID, at: batch, units: units)
        }
        return result.sorted { $0.timestamp < $1.timestamp }
    }

    /// Positions from `past` seconds before `reference` to `future` seconds after it, `step`
    /// seconds apart, fetched in batches of 10 timestamps.
    ///
    /// One orbit of the ISS takes about 92 minutes. 45 minutes back and 90 minutes ahead at one
    /// sample a minute is 136 positions in 14 requests, about 14 seconds at one request a second.
    public func groundTrack(
        of satelliteID: Int = ISSClient.issID,
        around reference: Date = Date(),
        past: TimeInterval = 45 * 60,
        future: TimeInterval = 90 * 60,
        step: TimeInterval = 60,
        units: DistanceUnit = .kilometers
    ) async throws -> GroundTrack {
        let dates = GroundTrack.timestamps(around: reference, past: past, future: future, step: step)
        let positions = try await self.positions(of: satelliteID, batchedAt: dates, units: units)
        return GroundTrack(reference: reference, positions: positions)
    }

    /// The current two-line element set (`GET /satellites/{id}/tles`).
    public func tle(of satelliteID: Int = ISSClient.issID) async throws -> TLE {
        try await get("satellites/\(satelliteID)/tles")
    }

    /// The two-line element set as plain text, three lines (`GET /satellites/{id}/tles?format=text`).
    public func tleText(of satelliteID: Int = ISSClient.issID) async throws -> String {
        let data = try await send(path: "satellites/\(satelliteID)/tles", query: [URLQueryItem(name: "format", value: "text")])
        guard let text = String(data: data, encoding: .utf8) else {
            throw ISSError.decoding(type: "String", description: "The TLE text is not UTF-8")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// An endless sequence of positions: one now, then one every `interval` seconds. See ``LivePositions``.
    public func livePositions(
        of satelliteID: Int = ISSClient.issID,
        every interval: TimeInterval = 5,
        units: DistanceUnit = .kilometers,
        maxConsecutiveFailures: Int = 5
    ) -> LivePositions {
        LivePositions(
            client: self,
            satelliteID: satelliteID,
            units: units,
            interval: interval,
            maxConsecutiveFailures: maxConsecutiveFailures,
            sleep: { seconds in try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000)) }
        )
    }

    // MARK: - Coordinates

    /// The time zone and country at a point (`GET /coordinates/{lat},{lon}`).
    ///
    /// Over the open sea the API may answer 404 or send no country code; ``coordinatesIfKnown(_:)``
    /// turns the 404 into `nil`.
    public func coordinates(_ coordinate: GeoCoordinate) async throws -> CoordinateInfo {
        guard coordinate.isValid else {
            throw ISSError.invalidRequest("\(coordinate.latitude),\(coordinate.longitude) is not a valid coordinate")
        }
        return try await get("coordinates/\(Self.format(coordinate.latitude)),\(Self.format(coordinate.longitude))")
    }

    /// Like ``coordinates(_:)``, but `nil` when the API has no answer for the point (HTTP 404).
    public func coordinatesIfKnown(_ coordinate: GeoCoordinate) async throws -> CoordinateInfo? {
        do {
            return try await coordinates(coordinate)
        } catch ISSError.http(status: 404, message: _) {
            return nil
        }
    }

    // MARK: - Any endpoint

    /// Decodes any path below the base URL, such as `satellites/25544`, into `T`.
    public func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], as type: T.Type = T.self) async throws -> T {
        let data = try await send(path: path, query: query)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw ISSError.decoding(type: String(describing: T.self), description: String(describing: error))
        }
    }

    /// The URL of `path` below the base URL.
    public func url(path: String, query: [URLQueryItem] = []) throws -> URL {
        guard var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            throw ISSError.invalidRequest(path)
        }
        let base = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = base + "/" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw ISSError.invalidRequest(path)
        }
        return url
    }

    // MARK: - Transport

    func send(path: String, query: [URLQueryItem]) async throws -> Data {
        let url = try self.url(path: path, query: query)
        var retry = 0
        while true {
            try await throttle.acquire()
            do {
                return try await perform(url)
            } catch let failure as HTTPFailure {
                let error = failure.error
                guard error.isTransient, case .http = error, retry < configuration.retryPolicy.maxRetries else {
                    throw error
                }
                retry += 1
                let delay = configuration.retryPolicy.delay(forRetry: retry, retryAfter: failure.retryAfter)
                await throttle.backOff(for: delay)
            }
        }
    }

    private struct HTTPFailure: Error {
        let error: ISSError
        let retryAfter: TimeInterval?
    }

    private func perform(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: configuration.timeout)
        request.httpMethod = "GET"
        request.setValue(configuration.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let result: (Data, URLResponse)
        do {
            result = try await configuration.session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw ISSError.transport(error)
        }
        let (data, response) = result
        guard let http = response as? HTTPURLResponse else {
            throw ISSError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
            throw HTTPFailure(error: .http(status: http.statusCode, message: Self.errorMessage(in: data)), retryAfter: retryAfter)
        }
        return data
    }

    /// The `error` text of the API's error body, `{"error": "satellite not found", "status": 404}`.
    static func errorMessage(in data: Data) -> String? {
        struct Body: Decodable { let error: String? }
        return (try? JSONDecoder().decode(Body.self, from: data))?.error
    }

    /// Whole Unix seconds, as the API expects.
    static func timestamp(_ date: Date) -> String {
        String(Int(date.timeIntervalSince1970.rounded(.down)))
    }

    /// Up to six decimals, without a locale's decimal comma and without trailing zeros.
    static func format(_ degrees: Double) -> String {
        var text = String(format: "%.6f", degrees)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }
}
