import Foundation
import Testing
@testable import ISSKit

/// A clock tests move by hand.
final class ManualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: TimeInterval = 0

    var now: TimeInterval {
        lock.withLock { current }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock { current += seconds }
    }
}

@Suite("Rate limit")
struct ThrottleTests {
    @Test func spacesRequestsOneIntervalApart() async throws {
        let clock = ManualClock()
        let sleeps = SleepRecorder()
        let throttle = RequestThrottle(minimumInterval: 1, now: { clock.now }, sleep: sleeps.sleep)

        try await throttle.acquire()
        try await throttle.acquire()
        try await throttle.acquire()
        // The second caller waits one interval, the third two: slots are reserved in order.
        #expect(sleeps.recorded == [1.0, 2.0])

        clock.advance(by: 10)
        try await throttle.acquire()
        #expect(sleeps.recorded.count == 2)

        clock.advance(by: 0.25)
        try await throttle.acquire()
        #expect(sleeps.recorded.last == 0.75)
    }

    @Test func backsOffAfterTooManyRequests() async throws {
        let clock = ManualClock()
        let sleeps = SleepRecorder()
        let throttle = RequestThrottle(minimumInterval: 1, now: { clock.now }, sleep: sleeps.sleep)

        try await throttle.acquire()
        await throttle.backOff(for: 5)
        try await throttle.acquire()
        #expect(sleeps.recorded == [5.0])
    }

    @Test func zeroIntervalNeverWaits() async throws {
        let sleeps = SleepRecorder()
        let throttle = RequestThrottle(minimumInterval: 0, now: { 0 }, sleep: sleeps.sleep)
        for _ in 0..<5 {
            try await throttle.acquire()
        }
        #expect(sleeps.recorded.isEmpty)
    }

    @Test func defaultsToOneRequestASecond() {
        #expect(ISSConfiguration().minimumRequestInterval == 1)
        #expect(ISSClient().throttle.minimumInterval == 1)
        #expect(ISSConfiguration(minimumRequestInterval: -3).minimumRequestInterval == 0)
    }

    @Test func clientRequestsShareTheThrottle() async throws {
        let clock = ManualClock()
        let sleeps = SleepRecorder()
        let throttle = RequestThrottle(minimumInterval: 1, now: { clock.now }, sleep: sleeps.sleep)
        let stub = StubbedClient { _ in try .json("position") }
        let client = ISSClient(configuration: stub.client.configuration, throttle: throttle)

        _ = try await client.position()
        _ = try await client.position()
        #expect(sleeps.recorded == [1.0])
        #expect(stub.requests.count == 2)
    }
}

@Suite("Live positions")
struct LivePositionsTests {
    @Test func yieldsAPositionEveryInterval() async throws {
        let stub = StubbedClient { _ in try .json("position") }
        let sleeps = SleepRecorder()
        let live = LivePositions(client: stub.client, satelliteID: ISSClient.issID, units: .kilometers, interval: 5, maxConsecutiveFailures: 3, sleep: sleeps.sleep)

        var received: [SatellitePosition] = []
        for try await position in live {
            received.append(position)
            if received.count == 3 { break }
        }
        #expect(received.count == 3)
        #expect(stub.requests.count == 3)
        #expect(stub.lastPath == "/v1/satellites/25544")
        // No wait before the first position, one interval before each later one.
        #expect(sleeps.recorded == [5.0, 5.0])
    }

    @Test func intervalIsNeverBelowTheRequestRate() {
        let client = ISSClient()
        #expect(client.livePositions(every: 0.1).interval == 1)
        #expect(client.livePositions(every: 10).interval == 10)
    }

    @Test func recoversFromTransientFailures() async throws {
        let calls = Counter()
        let stub = StubbedClient(retryPolicy: .none) { _ in
            if calls.next() == 1 {
                return try StubResponse.status(503)
            }
            return try StubResponse.json("position")
        }
        let sleeps = SleepRecorder()
        let live = LivePositions(client: stub.client, satelliteID: ISSClient.issID, units: .kilometers, interval: 2, maxConsecutiveFailures: 3, sleep: sleeps.sleep)

        var iterator = live.makeAsyncIterator()
        let first = try await iterator.next()
        #expect(first?.satelliteID == 25544)
        #expect(stub.requests.count == 2)
        #expect(sleeps.recorded == [2.0])  // one longer wait after the failure
    }

    @Test func throwsAfterTooManyFailures() async {
        let stub = StubbedClient(retryPolicy: .none) { _ in try .status(500) }
        let sleeps = SleepRecorder()
        let live = LivePositions(client: stub.client, satelliteID: ISSClient.issID, units: .kilometers, interval: 2, maxConsecutiveFailures: 3, sleep: sleeps.sleep)

        var iterator = live.makeAsyncIterator()
        var thrown: ISSError?
        do {
            _ = try await iterator.next()
        } catch let error as ISSError {
            thrown = error
        } catch {}
        #expect(thrown == .http(status: 500, message: nil))
        #expect(stub.requests.count == 3)
        #expect(sleeps.recorded == [2.0, 4.0])
    }

    @Test func doesNotRetryPermanentErrors() async {
        let stub = StubbedClient(retryPolicy: .none) { _ in try .status(404, fixture: "error-not-found") }
        let live = LivePositions(client: stub.client, satelliteID: 1, units: .kilometers, interval: 2, maxConsecutiveFailures: 3, sleep: SleepRecorder().sleep)
        var iterator = live.makeAsyncIterator()
        var thrown: ISSError?
        do {
            _ = try await iterator.next()
        } catch let error as ISSError {
            thrown = error
        } catch {}
        #expect(thrown == .http(status: 404, message: "satellite not found"))
        #expect(stub.requests.count == 1)
    }
}
