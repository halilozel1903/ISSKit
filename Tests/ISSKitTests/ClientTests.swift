import Foundation
import Testing
@testable import ISSKit

@Suite("Client")
struct ClientTests {
    @Test func satellites() async throws {
        let stub = StubbedClient { _ in try .json("satellites") }
        let satellites = try await stub.client.satellites()
        #expect(satellites.first?.id == ISSClient.issID)
        #expect(stub.lastPath == "/v1/satellites")
        #expect(stub.lastQuery.isEmpty)
    }

    @Test func sendsHeaders() async throws {
        let stub = StubbedClient { _ in try .json("satellites") }
        _ = try await stub.client.satellites()
        let request = try #require(stub.requests.last)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "ISSKit/1.0")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")

        let custom = StubbedClient(userAgent: "MyTracker/2.0") { _ in try .json("satellites") }
        _ = try await custom.client.satellites()
        #expect(custom.requests.last?.value(forHTTPHeaderField: "User-Agent") == "MyTracker/2.0")
    }

    @Test func currentPosition() async throws {
        let stub = StubbedClient { _ in try .json("position") }
        let position = try await stub.client.position()
        #expect(position.satelliteID == 25544)
        #expect(stub.lastPath == "/v1/satellites/25544")
        #expect(stub.lastQuery == ["units": "kilometers"])
    }

    @Test func positionAtAMomentInMiles() async throws {
        let stub = StubbedClient { _ in try .json("position-miles") }
        _ = try await stub.client.position(at: Date(timeIntervalSince1970: 1_761_480_000.75), units: .miles)
        #expect(stub.lastQuery == ["units": "miles", "timestamp": "1761480000"])
    }

    @Test func positionsJoinTimestamps() async throws {
        let stub = StubbedClient { _ in try .json("positions") }
        let dates = [1_761_480_060.0, 1_761_480_000.0].map(Date.init(timeIntervalSince1970:))
        let positions = try await stub.client.positions(at: dates)
        #expect(positions.count == 10)
        #expect(stub.lastPath == "/v1/satellites/25544/positions")
        #expect(stub.lastQuery == ["timestamps": "1761480060,1761480000", "units": "kilometers"])
        #expect(positions.map(\.timestamp) == positions.map(\.timestamp).sorted())
    }

    @Test func positionsRejectsMoreThanTenTimestamps() async {
        let stub = StubbedClient { _ in try .json("positions") }
        let dates = (0..<11).map { Date(timeIntervalSince1970: 1_761_480_000 + Double($0)) }
        await #expect(throws: ISSError.self) {
            try await stub.client.positions(at: dates)
        }
        await #expect(throws: ISSError.self) {
            try await stub.client.positions(at: [])
        }
        #expect(stub.requests.isEmpty)
    }

    @Test func batchesTimestampsByTen() async throws {
        let stub = StubbedClient { request in
            // Echo one position per asked timestamp.
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let stamps = query.first { $0.name == "timestamps" }?.value?.split(separator: ",") ?? []
            let template = try Fixture.decode(SatellitePosition.self, from: "position")
            let body = stamps.map { stamp in
                #"{"name":"iss","id":25544,"latitude":\#(template.latitude),"longitude":\#(template.longitude),"altitude":420,"velocity":27600,"visibility":"daylight","footprint":4500,"timestamp":\#(stamp),"units":"kilometers"}"#
            }
            return StubResponse(status: 200, body: Data(("[" + body.joined(separator: ",") + "]").utf8))
        }
        // 23 distinct seconds, plus a duplicate of the first.
        var dates = (0..<23).map { Date(timeIntervalSince1970: 1_761_480_000 + Double($0) * 60) }
        dates.append(Date(timeIntervalSince1970: 1_761_480_000.4))
        let positions = try await stub.client.positions(batchedAt: Array(dates.reversed()))

        #expect(positions.count == 23)
        let sizes = stub.requests.map { stub.query(of: $0)["timestamps"]?.split(separator: ",").count ?? 0 }
        #expect(sizes == [10, 10, 3])
        #expect(positions.first?.timestamp == Date(timeIntervalSince1970: 1_761_480_000))
        #expect(positions.last?.timestamp == Date(timeIntervalSince1970: 1_761_480_000 + 22 * 60))
    }

    @Test func groundTrackAroundAMoment() async throws {
        let stub = StubbedClient { _ in try .json("positions") }
        let reference = Date(timeIntervalSince1970: 1_761_480_270)
        let track = try await stub.client.groundTrack(around: reference, past: 5 * 60, future: 4 * 60, step: 60)
        // 10 timestamps fit one request.
        #expect(stub.requests.count == 1)
        #expect(stub.lastQuery["timestamps"]?.split(separator: ",").count == 10)
        #expect(track.positions.count == 10)
        #expect(track.past.count == 5)
        #expect(track.future.count == 6)  // the last past position joins the future
    }

    @Test func tleJSONAndText() async throws {
        let stub = StubbedClient { request in
            if request.url?.query?.contains("format=text") == true {
                return StubResponse(status: 200, body: try Fixture.data("tle", extension: "txt"))
            }
            return try StubResponse.json("tle")
        }
        let tle = try await stub.client.tle()
        #expect(tle.isChecksumValid)
        #expect(stub.lastPath == "/v1/satellites/25544/tles")

        let text = try await stub.client.tleText()
        #expect(text.hasPrefix("ISS (ZARYA)\n1 25544U"))
        #expect(text == tle.text)
        #expect(stub.lastQuery == ["format": "text"])
    }

    @Test func coordinatesPath() async throws {
        let stub = StubbedClient { _ in try .json("coordinates") }
        let info = try await stub.client.coordinates(GeoCoordinate(latitude: 37.795517, longitude: -122.393693))
        #expect(info.countryCode == "US")
        #expect(stub.lastPath == "/v1/coordinates/37.795517,-122.393693")

        _ = try await stub.client.coordinates(GeoCoordinate(latitude: 51.5, longitude: -0.0000001))
        #expect(stub.lastPath == "/v1/coordinates/51.5,0")
    }

    @Test func coordinatesRejectsInvalidPoints() async {
        let stub = StubbedClient { _ in try .json("coordinates") }
        await #expect(throws: ISSError.self) {
            try await stub.client.coordinates(GeoCoordinate(latitude: 91, longitude: 0))
        }
        await #expect(throws: ISSError.self) {
            try await stub.client.coordinates(GeoCoordinate(latitude: 0, longitude: .nan))
        }
        #expect(stub.requests.isEmpty)
    }

    @Test func coordinatesIfKnownTurns404IntoNil() async throws {
        let stub = StubbedClient { _ in try .status(404, fixture: "error-not-found") }
        let info = try await stub.client.coordinatesIfKnown(GeoCoordinate(latitude: -40, longitude: -120))
        #expect(info == nil)
    }

    @Test func reportsTheAPIErrorMessage() async {
        let stub = StubbedClient { _ in try .status(404, fixture: "error-not-found") }
        do {
            _ = try await stub.client.position(of: 1)
            Issue.record("Expected an error")
        } catch let error as ISSError {
            #expect(error == .http(status: 404, message: "satellite not found"))
            #expect(!error.isTransient)
            #expect(error.errorDescription?.contains("satellite not found") == true)
        } catch {
            Issue.record("Unexpected error \(error)")
        }
        #expect(stub.requests.count == 1)  // 404 is not retried
        #expect(stub.lastPath == "/v1/satellites/1")
    }

    @Test func retriesTooManyRequests() async throws {
        let calls = Counter()
        let stub = StubbedClient { _ in
            if calls.next() == 1 {
                return try StubResponse.status(429, headers: ["Retry-After": "0"])
            }
            return try StubResponse.json("position")
        }
        let position = try await stub.client.position()
        #expect(position.satelliteID == 25544)
        #expect(stub.requests.count == 2)
    }

    @Test func givesUpAfterTheRetries() async {
        let stub = StubbedClient { _ in try .status(503) }
        do {
            _ = try await stub.client.position()
            Issue.record("Expected an error")
        } catch let error as ISSError {
            #expect(error == .http(status: 503, message: nil))
            #expect(error.isTransient)
        } catch {
            Issue.record("Unexpected error \(error)")
        }
        #expect(stub.requests.count == 3)  // the first attempt and two retries
    }

    @Test func reportsDecodingErrors() async {
        let stub = StubbedClient { _ in StubResponse(status: 200, body: Data(#"{"not": "a position"}"#.utf8)) }
        do {
            _ = try await stub.client.position()
            Issue.record("Expected an error")
        } catch let ISSError.decoding(type, _) {
            #expect(type == "SatellitePosition")
        } catch {
            Issue.record("Unexpected error \(error)")
        }
    }

    @Test func formatsDegreesWithoutALocale() {
        #expect(ISSClient.format(37.795517) == "37.795517")
        #expect(ISSClient.format(-122.3936931234) == "-122.393693")
        #expect(ISSClient.format(10) == "10")
        #expect(ISSClient.format(-0.0000001) == "0")
        #expect(ISSClient.timestamp(Date(timeIntervalSince1970: 99.9)) == "99")
    }

    @Test func retryDelays() {
        let policy = RetryPolicy(maxRetries: 3, baseDelay: 2, maxDelay: 5)
        #expect(policy.delay(forRetry: 1, retryAfter: nil) == 2)
        #expect(policy.delay(forRetry: 2, retryAfter: nil) == 4)
        #expect(policy.delay(forRetry: 3, retryAfter: nil) == 5)
        #expect(policy.delay(forRetry: 1, retryAfter: 30) == 5)
    }
}
