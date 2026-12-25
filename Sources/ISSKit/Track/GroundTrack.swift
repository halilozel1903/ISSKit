import Foundation

/// Past and future positions of a satellite around a reference moment, from
/// `GET /satellites/{id}/positions`, fetched in batches of at most 10 timestamps.
///
/// ```swift
/// let track = try await iss.groundTrack(past: 45 * 60, future: 90 * 60, step: 60)
/// track.past          // positions up to now
/// track.future        // positions after now
/// track.segments(of: track.future)   // polylines split where the track crosses ±180°
/// ```
public struct GroundTrack: Sendable, Hashable {
    /// The API accepts at most this many timestamps in one positions request.
    public static let maxTimestampsPerRequest = 10

    /// The moment the track is centered on, usually now.
    public var reference: Date
    /// Every position, earliest first.
    public var positions: [SatellitePosition]

    public init(reference: Date, positions: [SatellitePosition]) {
        self.reference = reference
        self.positions = positions.sorted { $0.timestamp < $1.timestamp }
    }

    /// Positions at or before ``reference``.
    public var past: [SatellitePosition] {
        positions.filter { $0.timestamp <= reference }
    }

    /// Positions after ``reference``. The last past position is included first, so a polyline of
    /// the future joins the past one.
    public var future: [SatellitePosition] {
        let later = positions.filter { $0.timestamp > reference }
        if let joint = past.last {
            return [joint] + later
        }
        return later
    }

    /// The sample nearest to `date`.
    public func position(nearest date: Date) -> SatellitePosition? {
        positions.min { abs($0.timestamp.timeIntervalSince(date)) < abs($1.timestamp.timeIntervalSince(date)) }
    }

    /// Passes over `observers`, earliest first. See ``PassFinder``.
    public func passes(over observers: [Observer], minimumElevation: Double = 10) -> [Pass] {
        PassFinder.passes(over: observers, in: positions, minimumElevation: minimumElevation)
    }

    // MARK: - Planning requests

    /// Whole-second moments from `reference − past` to `reference + future`, `step` seconds apart.
    /// The reference itself is always included.
    public static func timestamps(around reference: Date, past: TimeInterval, future: TimeInterval, step: TimeInterval) -> [Date] {
        let center = reference.timeIntervalSince1970.rounded(.down)
        let step = max(1, step.rounded())
        let before = Int(max(0, past) / step)
        let after = Int(max(0, future) / step)
        return (-before...after).map { Date(timeIntervalSince1970: center + Double($0) * step) }
    }

    /// Splits `dates` into requests of at most `size` (10, the API's limit) timestamps each.
    public static func batches(_ dates: [Date], size: Int = GroundTrack.maxTimestampsPerRequest) -> [[Date]] {
        let size = max(1, min(size, maxTimestampsPerRequest))
        return stride(from: 0, to: dates.count, by: size).map { Array(dates[$0..<min($0 + size, dates.count)]) }
    }

    // MARK: - Drawing

    /// Splits positions into polylines that never cross the ±180° meridian, so a flat map draws
    /// the track instead of a line across the whole world. Where the track crosses, each side gets
    /// an interpolated point on the meridian, so the pieces meet at the map's edge.
    public static func segments(of positions: [SatellitePosition]) -> [[GeoCoordinate]] {
        segments(of: positions.map(\.coordinate))
    }

    public static func segments(of coordinates: [GeoCoordinate]) -> [[GeoCoordinate]] {
        var segments: [[GeoCoordinate]] = []
        var current: [GeoCoordinate] = []
        for coordinate in coordinates {
            guard let previous = current.last else {
                current = [coordinate]
                continue
            }
            let delta = coordinate.longitude - previous.longitude
            if abs(delta) > 180 {
                // Unwrap the next point to the same side, find where the line meets ±180.
                let unwrapped = coordinate.longitude + (delta > 0 ? -360 : 360)
                let edge: Double = unwrapped > previous.longitude ? 180 : -180
                let fraction = (edge - previous.longitude) / (unwrapped - previous.longitude)
                let latitude = previous.latitude + (coordinate.latitude - previous.latitude) * fraction
                current.append(GeoCoordinate(latitude: latitude, longitude: edge))
                segments.append(current)
                current = [GeoCoordinate(latitude: latitude, longitude: -edge), coordinate]
            } else {
                current.append(coordinate)
            }
        }
        if current.count > 1 {
            segments.append(current)
        }
        return segments
    }

    /// Splits ``positions`` into polylines that never cross the ±180° meridian.
    public var segments: [[GeoCoordinate]] {
        Self.segments(of: positions)
    }
}
