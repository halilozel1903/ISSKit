import Foundation

/// A place on the ground to find passes for.
public struct Observer: Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var coordinate: GeoCoordinate
    /// An IANA time zone for showing pass times in local time, such as `"Europe/Istanbul"`.
    public var timeZoneID: String?
    /// The ISO country code, such as `"TR"`.
    public var countryCode: String?

    public init(id: String? = nil, name: String, coordinate: GeoCoordinate, timeZoneID: String? = nil, countryCode: String? = nil) {
        self.id = id ?? name
        self.name = name
        self.coordinate = coordinate
        self.timeZoneID = timeZoneID
        self.countryCode = countryCode
    }

    public var timeZone: TimeZone? {
        timeZoneID.flatMap(TimeZone.init(identifier:))
    }
}

/// A pass of the satellite over an observer: the time it spends above a minimum elevation.
public struct Pass: Sendable, Hashable, Identifiable {
    public var observer: Observer
    /// When the satellite climbs above the minimum elevation.
    public var start: Date
    /// When it sinks below it again.
    public var end: Date
    /// The sampled moment with the highest elevation.
    public var peak: Date
    /// The highest elevation, in degrees.
    public var maxElevation: Double
    /// Compass direction at the first and last samples above the minimum elevation, and at the peak.
    public var riseAzimuth: Double
    public var setAzimuth: Double
    public var peakAzimuth: Double
    /// The satellite was in sunlight at the peak.
    public var isSunlitAtPeak: Bool
    /// The Sun's elevation at the observer at the peak, when the track has the subsolar point.
    public var sunElevationAtPeak: Double?
    /// The track samples during the pass.
    public var positions: [SatellitePosition]

    public var id: String { "\(observer.id)@\(Int(start.timeIntervalSince1970))" }

    public var duration: TimeInterval { end.timeIntervalSince(start) }

    /// A naked-eye pass: the satellite is lit by the Sun while the observer's sky is dark
    /// (the Sun at least 6° below the horizon).
    public var isNakedEyeVisible: Bool {
        guard isSunlitAtPeak, let sunElevationAtPeak else { return false }
        return sunElevationAtPeak < -6
    }

    /// `"NW → SE"`.
    public var directionDescription: String {
        "\(LookAngle.compassDirection(riseAzimuth)) \u{2192} \(LookAngle.compassDirection(setAzimuth))"
    }
}

/// Finds passes in a sampled track, such as a ``GroundTrack``.
///
/// Elevations come from spherical geometry at each sample; the start and end are interpolated
/// between the samples on either side of the minimum elevation. Smaller steps give more precise
/// times: one minute is plenty for listing passes. Passes cut off by the start or the end of the
/// track are left out, because their rise or set time is unknown.
public enum PassFinder {
    public static func passes(over observer: Observer, in positions: [SatellitePosition], minimumElevation: Double = 10) -> [Pass] {
        let samples = positions.sorted { $0.timestamp < $1.timestamp }
        guard samples.count >= 3 else { return [] }
        let elevations = samples.map { $0.lookAngle(from: observer.coordinate).elevation }

        var passes: [Pass] = []
        var index = 1
        while index < samples.count {
            guard elevations[index] >= minimumElevation, elevations[index - 1] < minimumElevation else {
                index += 1
                continue
            }
            let first = index
            var last = index
            while last + 1 < samples.count, elevations[last + 1] >= minimumElevation {
                last += 1
            }
            guard last + 1 < samples.count else { break }  // still above at the end of the track

            let start = crossing(samples[first - 1], elevations[first - 1], samples[first], elevations[first], minimumElevation)
            let end = crossing(samples[last], elevations[last], samples[last + 1], elevations[last + 1], minimumElevation)
            let inPass = Array(samples[first...last])
            let peakIndex = (first...last).max { elevations[$0] < elevations[$1] } ?? first
            let peak = samples[peakIndex]

            passes.append(Pass(
                observer: observer,
                start: start,
                end: end,
                peak: peak.timestamp,
                maxElevation: elevations[peakIndex],
                riseAzimuth: samples[first].lookAngle(from: observer.coordinate).azimuth,
                setAzimuth: samples[last].lookAngle(from: observer.coordinate).azimuth,
                peakAzimuth: peak.lookAngle(from: observer.coordinate).azimuth,
                isSunlitAtPeak: peak.isSunlit,
                sunElevationAtPeak: peak.sunElevation(at: observer.coordinate),
                positions: inPass
            ))
            index = last + 1
        }
        return passes
    }

    /// Passes over several observers, earliest first.
    public static func passes(over observers: [Observer], in positions: [SatellitePosition], minimumElevation: Double = 10) -> [Pass] {
        observers
            .flatMap { passes(over: $0, in: positions, minimumElevation: minimumElevation) }
            .sorted { ($0.start, $0.observer.name) < ($1.start, $1.observer.name) }
    }

    /// The moment between two samples where the elevation crosses `threshold`, linearly interpolated.
    static func crossing(_ a: SatellitePosition, _ elevationA: Double, _ b: SatellitePosition, _ elevationB: Double, _ threshold: Double) -> Date {
        let span = elevationB - elevationA
        guard abs(span) > 1e-9 else { return a.timestamp }
        let fraction = min(max((threshold - elevationA) / span, 0), 1)
        return a.timestamp.addingTimeInterval(b.timestamp.timeIntervalSince(a.timestamp) * fraction)
    }
}
