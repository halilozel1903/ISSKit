import Foundation

/// A point on Earth in degrees. ISSKit uses its own type so the library needs no CoreLocation;
/// convert with `CLLocationCoordinate2D(latitude:longitude:)` where you need one.
public struct GeoCoordinate: Sendable, Hashable, Codable {
    /// The mean Earth radius ISSKit's spherical geometry uses, in kilometers.
    public static let earthRadius = 6371.0

    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Latitude from −90 to 90 and longitude from −180 to 180.
    public var isValid: Bool {
        latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }

    /// The angle between two points seen from Earth's center, in radians (haversine formula).
    public func centralAngle(to other: GeoCoordinate) -> Double {
        let phi1 = latitude.radians, phi2 = other.latitude.radians
        let deltaPhi = phi2 - phi1
        let deltaLambda = (other.longitude - longitude).radians
        let a = sin(deltaPhi / 2) * sin(deltaPhi / 2) + cos(phi1) * cos(phi2) * sin(deltaLambda / 2) * sin(deltaLambda / 2)
        return 2 * atan2(sqrt(min(1, a)), sqrt(max(0, 1 - a)))
    }

    /// The great-circle distance to `other` along the ground, in kilometers.
    public func distance(to other: GeoCoordinate) -> Double {
        centralAngle(to: other) * Self.earthRadius
    }

    /// The initial compass bearing from this point toward `other`, 0 to 360 degrees clockwise from north.
    public func bearing(to other: GeoCoordinate) -> Double {
        let phi1 = latitude.radians, phi2 = other.latitude.radians
        let deltaLambda = (other.longitude - longitude).radians
        let y = sin(deltaLambda) * cos(phi2)
        let x = cos(phi1) * sin(phi2) - sin(phi1) * cos(phi2) * cos(deltaLambda)
        let degrees = atan2(y, x).degrees
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    /// The Sun's elevation above the horizon at this point, in degrees, given the point where the
    /// Sun is straight overhead (``SatellitePosition/solarCoordinate``). Below −6° is civil
    /// twilight's end; refraction is ignored.
    public func sunElevation(subsolarPoint: GeoCoordinate) -> Double {
        90 - centralAngle(to: subsolarPoint).degrees
    }

    /// Wraps a longitude into −180...180.
    public static func normalizedLongitude(_ longitude: Double) -> Double {
        guard longitude.isFinite else { return longitude }
        var value = (longitude + 180).truncatingRemainder(dividingBy: 360)
        if value < 0 { value += 360 }
        let wrapped = value - 180
        // Keep 180 as 180 rather than turning it into −180.
        return wrapped == -180 && longitude > 0 ? 180 : wrapped
    }
}

/// Where a satellite appears in the sky of an observer.
public struct LookAngle: Sendable, Hashable {
    /// Degrees above the horizon; negative when below it.
    public var elevation: Double
    /// Compass direction, 0 to 360 degrees clockwise from north.
    public var azimuth: Double
    /// Straight-line distance from the observer to the satellite, in kilometers.
    public var range: Double

    public init(elevation: Double, azimuth: Double, range: Double) {
        self.elevation = elevation
        self.azimuth = azimuth
        self.range = range
    }

    /// The look angle of a satellite at `altitude` kilometers above `subpoint`, seen from
    /// `observer` on the ground, on a spherical Earth.
    public init(observer: GeoCoordinate, subpoint: GeoCoordinate, altitude: Double) {
        let radius = GeoCoordinate.earthRadius
        let orbit = radius + max(0, altitude)
        let gamma = observer.centralAngle(to: subpoint)
        elevation = atan2(cos(gamma) - radius / orbit, sin(gamma)).degrees
        azimuth = gamma < 1e-9 ? 0 : observer.bearing(to: subpoint)
        range = sqrt(radius * radius + orbit * orbit - 2 * radius * orbit * cos(gamma))
    }

    /// The 8-point compass direction of ``azimuth``: N, NE, E, SE, S, SW, W or NW.
    public var compassDirection: String {
        Self.compassDirection(azimuth)
    }

    public static func compassDirection(_ azimuth: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let normalized = (azimuth.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return names[Int((normalized / 45).rounded()) % 8]
    }
}

extension SatellitePosition {
    /// Where the satellite appears in the sky of an observer at `observer`.
    public func lookAngle(from observer: GeoCoordinate) -> LookAngle {
        LookAngle(observer: observer, subpoint: coordinate, altitude: altitudeKilometers)
    }

    /// The Sun's elevation at `observer` at this moment, when the API sent the subsolar point.
    public func sunElevation(at observer: GeoCoordinate) -> Double? {
        solarCoordinate.map { observer.sunElevation(subsolarPoint: $0) }
    }
}

extension Double {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }
}
