import Foundation

/// A satellite the API knows, from `GET /satellites`. Today that is the ISS only.
public struct Satellite: Sendable, Hashable, Identifiable, Decodable {
    /// The NORAD catalog id, `25544` for the ISS.
    public var id: Int
    /// The API's name, `"iss"`.
    public var name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }

    private enum CodingKeys: String, CodingKey {
        case id, name
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.lenientInt(forKey: .id)
        name = try container.lenientStringIfPresent(forKey: .name) ?? ""
    }
}

/// Where a satellite is at one moment: `GET /satellites/{id}` and each element of
/// `GET /satellites/{id}/positions`.
public struct SatellitePosition: Sendable, Hashable, Identifiable, Decodable {
    /// The API's name, `"iss"`.
    public var name: String
    /// The NORAD catalog id, `25544` for the ISS.
    public var satelliteID: Int
    /// Degrees north of the equator of the point straight below the satellite.
    public var latitude: Double
    /// Degrees east of Greenwich of the point straight below the satellite, from −180 to 180.
    public var longitude: Double
    /// Height above the ground, in ``units``.
    public var altitude: Double
    /// Speed, in ``units`` per hour.
    public var velocity: Double
    /// In sunlight or in Earth's shadow.
    public var visibility: Visibility
    /// The diameter of the area on the ground the satellite can see (and be seen from), in ``units``.
    public var footprint: Double
    /// The moment the position is for.
    public var timestamp: Date
    /// The Julian day number of ``timestamp``.
    public var dayNumber: Double?
    /// The latitude of the point where the Sun is straight overhead.
    public var solarLatitude: Double?
    /// The longitude of the point where the Sun is straight overhead, from −180 to 180.
    public var solarLongitude: Double?
    /// The unit of ``altitude``, ``velocity`` and ``footprint``.
    public var units: DistanceUnit

    /// Positions are unique by their moment within one track.
    public var id: Date { timestamp }

    public init(
        name: String = "iss",
        satelliteID: Int = ISSClient.issID,
        latitude: Double,
        longitude: Double,
        altitude: Double,
        velocity: Double,
        visibility: Visibility,
        footprint: Double,
        timestamp: Date,
        dayNumber: Double? = nil,
        solarLatitude: Double? = nil,
        solarLongitude: Double? = nil,
        units: DistanceUnit = .kilometers
    ) {
        self.name = name
        self.satelliteID = satelliteID
        self.latitude = latitude
        self.longitude = GeoCoordinate.normalizedLongitude(longitude)
        self.altitude = altitude
        self.velocity = velocity
        self.visibility = visibility
        self.footprint = footprint
        self.timestamp = timestamp
        self.dayNumber = dayNumber
        self.solarLatitude = solarLatitude
        self.solarLongitude = solarLongitude.map(GeoCoordinate.normalizedLongitude)
        self.units = units
    }

    private enum CodingKeys: String, CodingKey {
        case name, id, latitude, longitude, altitude, velocity, visibility, footprint, timestamp, daynum
        case solarLatitude = "solar_lat"
        case solarLongitude = "solar_lon"
        case units
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let unitName = try container.lenientStringIfPresent(forKey: .units)?.lowercased()
        self.init(
            name: try container.lenientStringIfPresent(forKey: .name) ?? "iss",
            satelliteID: try container.lenientInt(forKey: .id),
            latitude: try container.lenientDouble(forKey: .latitude),
            longitude: try container.lenientDouble(forKey: .longitude),
            altitude: try container.lenientDouble(forKey: .altitude),
            velocity: try container.lenientDouble(forKey: .velocity),
            visibility: Visibility(rawValue: try container.lenientStringIfPresent(forKey: .visibility) ?? ""),
            footprint: try container.lenientDoubleIfPresent(forKey: .footprint) ?? 0,
            timestamp: try container.lenientDate(forKey: .timestamp),
            dayNumber: try container.lenientDoubleIfPresent(forKey: .daynum),
            solarLatitude: try container.lenientDoubleIfPresent(forKey: .solarLatitude),
            solarLongitude: try container.lenientDoubleIfPresent(forKey: .solarLongitude),
            units: unitName.flatMap(DistanceUnit.init(rawValue:)) ?? .kilometers
        )
    }

    // MARK: - Derived values

    /// The point on the ground straight below the satellite.
    public var coordinate: GeoCoordinate {
        GeoCoordinate(latitude: latitude, longitude: longitude)
    }

    /// The point on the ground where the Sun is straight overhead, when the API sent it.
    public var solarCoordinate: GeoCoordinate? {
        guard let solarLatitude, let solarLongitude else { return nil }
        return GeoCoordinate(latitude: solarLatitude, longitude: solarLongitude)
    }

    /// ``altitude`` in kilometers, whatever the ``units``.
    public var altitudeKilometers: Double { units.toKilometers(altitude) }

    /// ``velocity`` in kilometers per hour, whatever the ``units``.
    public var velocityKilometersPerHour: Double { units.toKilometers(velocity) }

    /// ``velocity`` in kilometers per second.
    public var velocityKilometersPerSecond: Double { velocityKilometersPerHour / 3600 }

    /// The radius of the footprint in kilometers: half the API's ``footprint`` diameter.
    public var footprintRadiusKilometers: Double { units.toKilometers(footprint) / 2 }

    /// In sunlight, so it can be seen from the dark ground below.
    public var isSunlit: Bool { visibility.isSunlit }
}
