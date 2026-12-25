import Foundation

/// An endless sequence of live positions: one now, then one every `interval` seconds.
///
/// ```swift
/// for try await position in iss.livePositions(every: 5) {
///     marker.coordinate = position.coordinate
/// }
/// ```
///
/// Requests go through the client's ``RequestThrottle``, so the poller never sends more than about
/// one request a second, also while the same client loads a ground track. The interval is never
/// shorter than the client's ``ISSConfiguration/minimumRequestInterval``. A transient failure
/// (offline, HTTP 429 or 5xx) is retried after a longer wait; after `maxConsecutiveFailures`
/// failures in a row the sequence throws. Cancelling the task that iterates ends the sequence.
public struct LivePositions: AsyncSequence, Sendable {
    public typealias Element = SatellitePosition

    public let client: ISSClient
    public let satelliteID: Int
    public let units: DistanceUnit
    /// Seconds between two positions.
    public let interval: TimeInterval
    public let maxConsecutiveFailures: Int
    let sleep: @Sendable (TimeInterval) async throws -> Void

    init(
        client: ISSClient,
        satelliteID: Int,
        units: DistanceUnit,
        interval: TimeInterval,
        maxConsecutiveFailures: Int,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void
    ) {
        self.client = client
        self.satelliteID = satelliteID
        self.units = units
        self.interval = Swift.max(interval, client.configuration.minimumRequestInterval, 0)
        self.maxConsecutiveFailures = Swift.max(1, maxConsecutiveFailures)
        self.sleep = sleep
    }

    public func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(sequence: self)
    }

    public struct AsyncIterator: AsyncIteratorProtocol {
        let sequence: LivePositions
        var hasStarted = false

        public mutating func next() async throws -> SatellitePosition? {
            if hasStarted {
                guard await pause(sequence.interval) else { return nil }
            }
            hasStarted = true
            var failures = 0
            while true {
                if Task.isCancelled { return nil }
                do {
                    return try await sequence.client.position(of: sequence.satelliteID, units: sequence.units)
                } catch is CancellationError {
                    return nil
                } catch let error as ISSError where error.isTransient {
                    failures += 1
                    if failures >= sequence.maxConsecutiveFailures {
                        throw error
                    }
                    // Wait longer after each failure, at least 5 seconds after a 429.
                    let wait = Swift.max(sequence.interval * Double(failures), error.isRateLimited ? 5 : 0)
                    guard await pause(wait) else { return nil }
                }
            }
        }

        /// Sleeps; `false` when the task was cancelled.
        private func pause(_ seconds: TimeInterval) async -> Bool {
            do {
                try await sequence.sleep(seconds)
                return !Task.isCancelled
            } catch {
                return false
            }
        }
    }
}
