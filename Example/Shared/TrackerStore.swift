import Foundation
import ISSKit
import Observation

enum LoadPhase: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}

/// What is on the ground below the ISS, from the coordinates endpoint.
enum Below: Equatable {
    case unknown
    case country(CoordinateInfo)
    /// No country: over the sea. The API may still name a time zone.
    case water(CoordinateInfo?)
    case failed(String)

    var isSettled: Bool {
        switch self {
        case .country, .water: true
        case .unknown, .failed: false
        }
    }

    var info: CoordinateInfo? {
        switch self {
        case let .country(info): info
        case let .water(info): info
        case .unknown, .failed: nil
        }
    }
}

/// How much ground track to load around now.
struct TrackPlan: Equatable {
    var past: TimeInterval
    var future: TimeInterval
    var step: TimeInterval

    /// Apple TV: one orbit back and two ahead, one sample a minute (286 positions, 29 requests).
    static let television = TrackPlan(past: 95 * 60, future: 190 * 60, step: 60)
    /// Mac: 45 minutes back and six hours ahead for the pass list (406 positions, 41 requests).
    static let mac = TrackPlan(past: 45 * 60, future: 6 * 3600, step: 60)
}

/// The live state of both example apps. Every request goes through one `ISSClient`, so together
/// they stay at the API's pace of about one request a second.
@MainActor
@Observable
final class TrackerStore {
    let client: ISSClient
    let plan: TrackPlan
    let observers: [Observer]
    /// Recenter on every new position (off in screenshot scenes so the frame holds still).
    let follows: Bool

    private(set) var position: SatellitePosition?
    private(set) var livePhase: LoadPhase = .idle
    private(set) var below: Below = .unknown
    private(set) var track: GroundTrack?
    private(set) var trackPhase: LoadPhase = .idle
    private(set) var passes: [Pass] = []
    private(set) var tle: TLE?
    private(set) var tlePhase: LoadPhase = .idle
    var selectedPassID: Pass.ID?

    /// The map reported a full render (tiles and overlays) since its framing last changed.
    var mapRendered = false
    /// The map never reported a full render in time; the scene goes ahead with what is drawn.
    var mapWaitExpired = false

    @ObservationIgnored private var lastLookup: Date?

    /// Seconds between live positions, and between time zone lookups.
    static let liveInterval: TimeInterval = 5
    static let lookupInterval: TimeInterval = 30

    init(plan: TrackPlan, observers: [Observer], follows: Bool) {
        self.plan = plan
        self.observers = observers
        self.follows = follows
        self.client = ISSClient(configuration: ISSConfiguration(userAgent: "ISSTrackerDemo/1.0 (ISSKit)"))
    }

    var selectedPass: Pass? {
        passes.first { $0.id == selectedPassID }
    }

    /// Polls the live position until the task is cancelled, and looks up the place below now and then.
    func runLive() async {
        livePhase = .loading
        do {
            for try await position in client.livePositions(every: Self.liveInterval) {
                self.position = position
                livePhase = .loaded
                await lookUpBelow(position)
            }
        } catch {
            livePhase = .failed(error.localizedDescription)
            screenshotLog("live position failed: \(error.localizedDescription)")
        }
    }

    private func lookUpBelow(_ position: SatellitePosition) async {
        if let lastLookup, Date().timeIntervalSince(lastLookup) < Self.lookupInterval { return }
        lastLookup = Date()
        do {
            if let info = try await client.coordinatesIfKnown(position.coordinate) {
                below = info.countryCode == nil ? .water(info) : .country(info)
            } else {
                below = .water(nil)
            }
            screenshotLog("below: \(below.info?.countryCode ?? "water"), \(below.info?.timeZoneID ?? "no time zone")")
        } catch {
            // Keep an earlier answer; a failed first lookup stays visible (and keeps a screenshot
            // scene from reporting ready).
            if !below.isSettled {
                below = .failed(error.localizedDescription)
            }
            screenshotLog("coordinates lookup failed: \(error.localizedDescription)")
        }
    }

    /// Loads the ground track around now and finds the passes over ``observers``.
    func loadTrack() async {
        trackPhase = .loading
        do {
            let track = try await client.groundTrack(past: plan.past, future: plan.future, step: plan.step)
            self.track = track
            let ahead = track.positions.filter { $0.timestamp >= track.reference }
            passes = PassFinder.passes(over: observers, in: ahead, minimumElevation: 10)
            if let selectedPassID, !passes.contains(where: { $0.id == selectedPassID }) {
                self.selectedPassID = nil
            }
            trackPhase = .loaded
            screenshotLog("track: \(track.positions.count) positions, \(passes.count) passes")
        } catch {
            trackPhase = .failed(error.localizedDescription)
            screenshotLog("ground track failed: \(error.localizedDescription)")
        }
    }

    /// Reloads the track every ten minutes, so the "ahead" part never runs out.
    func runTrackRefresh() async {
        while !Task.isCancelled {
            await loadTrack()
            try? await Task.sleep(for: .seconds(600))
        }
    }

    func loadTLE() async {
        tlePhase = .loading
        do {
            tle = try await client.tle()
            tlePhase = .loaded
        } catch {
            tlePhase = .failed(error.localizedDescription)
            screenshotLog("TLE failed: \(error.localizedDescription)")
        }
    }

    /// The live data a scene needs is on screen.
    var hasLiveData: Bool {
        position != nil && below.isSettled && trackPhase == .loaded
    }

    var mapIsReady: Bool {
        mapRendered || mapWaitExpired
    }

    /// For the CI log.
    var readinessSummary: String {
        "position \(position.map { Format.latitude($0.latitude) + " " + Format.longitude($0.longitude) } ?? "none") (\(livePhase)), "
            + "below \(below.isSettled), track \(trackPhase), passes \(passes.count), tle \(tlePhase), map \(mapRendered ? "rendered" : mapWaitExpired ? "timed out" : "loading")"
    }

    // MARK: - What to draw

    /// The part of the track to draw: from `past` before the reference to `future` after it.
    func trackWindow(past: TimeInterval, future: TimeInterval) -> (past: [SatellitePosition], future: [SatellitePosition]) {
        guard let track else { return ([], []) }
        let from = track.reference.addingTimeInterval(-past)
        let to = track.reference.addingTimeInterval(future)
        return (
            track.past.filter { $0.timestamp >= from },
            track.future.filter { $0.timestamp <= to }
        )
    }
}
