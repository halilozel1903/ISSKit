import Foundation

/// Spaces requests out: each call to ``acquire()`` returns no sooner than `minimumInterval`
/// seconds after the previous one did. Callers are served in the order they arrive.
///
/// Where the ISS at? asks clients to stay at or below about one request per second, which is the
/// default. One ``ISSClient`` owns one throttle, so the live poller, ground track batches and
/// lookups never run faster than that together.
public actor RequestThrottle {
    public nonisolated let minimumInterval: TimeInterval

    private let now: @Sendable () -> TimeInterval
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    /// When the most recently granted request may start.
    private var lastSlot: TimeInterval?

    public init(minimumInterval: TimeInterval = ISSConfiguration.defaultMinimumRequestInterval) {
        let clock = ContinuousClock()
        let origin = clock.now
        self.init(
            minimumInterval: minimumInterval,
            now: {
                let elapsed = origin.duration(to: clock.now)
                return Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            },
            sleep: { seconds in
                try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            }
        )
    }

    /// A throttle with its own clock, for tests.
    public init(
        minimumInterval: TimeInterval,
        now: @escaping @Sendable () -> TimeInterval,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void
    ) {
        self.minimumInterval = max(0, minimumInterval)
        self.now = now
        self.sleep = sleep
    }

    /// Waits until the next request may start.
    ///
    /// The slot is reserved before waiting, so callers that arrive together are spread out one
    /// interval apart instead of all waking at once.
    public func acquire() async throws {
        try Task.checkCancellation()
        let current = now()
        let slot = lastSlot.map { max(current, $0 + minimumInterval) } ?? current
        lastSlot = slot
        let wait = slot - current
        if wait > 0 {
            try await sleep(wait)
        }
    }

    /// Pushes the next slot back, for example after the server answered 429.
    public func backOff(for seconds: TimeInterval) {
        let current = now()
        let until = current + max(0, seconds) - minimumInterval
        lastSlot = max(lastSlot ?? until, until)
    }
}
