import Foundation

/// The time zone and country of a place, from `GET /coordinates/{lat},{lon}`.
public struct CoordinateInfo: Sendable, Hashable, Decodable {
    public var latitude: Double
    public var longitude: Double
    /// An IANA time zone, such as `"America/Los_Angeles"`.
    public var timeZoneID: String?
    /// The offset from UTC in hours at the time of the request, such as `-7` or `5.5`.
    public var offset: Double?
    /// The ISO 3166-1 alpha-2 country code, such as `"US"`. `nil` over the sea or where the API
    /// sends no code (it can send `"??"`).
    public var countryCode: String?
    /// A link to the place on a web map.
    public var mapURL: URL?

    public init(latitude: Double, longitude: Double, timeZoneID: String?, offset: Double?, countryCode: String?, mapURL: URL? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.timeZoneID = timeZoneID
        self.offset = offset
        self.countryCode = Self.normalizedCountryCode(countryCode)
        self.mapURL = mapURL
    }

    private enum CodingKeys: String, CodingKey {
        case latitude, longitude, offset
        case timeZoneID = "timezone_id"
        case countryCode = "country_code"
        case mapURL = "map_url"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            latitude: try container.lenientDouble(forKey: .latitude),
            longitude: try container.lenientDouble(forKey: .longitude),
            timeZoneID: try container.lenientStringIfPresent(forKey: .timeZoneID),
            offset: try container.lenientDoubleIfPresent(forKey: .offset),
            countryCode: try container.lenientStringIfPresent(forKey: .countryCode),
            mapURL: try container.lenientStringIfPresent(forKey: .mapURL).flatMap(URL.init(string:))
        )
    }

    /// The time zone, when Foundation knows ``timeZoneID``; otherwise a fixed offset from ``offset``.
    public var timeZone: TimeZone? {
        if let timeZoneID, let zone = TimeZone(identifier: timeZoneID) {
            return zone
        }
        guard let offset else { return nil }
        return TimeZone(secondsFromGMT: Int((offset * 3600).rounded()))
    }

    /// The country's name in `locale`, such as `"United States"`.
    public func countryName(locale: Locale = .current) -> String? {
        guard let countryCode else { return nil }
        return locale.localizedString(forRegionCode: countryCode)
    }

    /// The country's flag emoji, such as 🇺🇸.
    public var flag: String? {
        countryCode.flatMap(Self.flag(forCountryCode:))
    }

    /// `"UTC−7"`, `"UTC+5:30"` or `"UTC"`.
    public var offsetDescription: String? {
        offset.map(Self.describeOffset(hours:))
    }

    // MARK: - Helpers

    static func normalizedCountryCode(_ code: String?) -> String? {
        guard let code = code?.trimmingCharacters(in: .whitespaces).uppercased(),
              code.count == 2,
              code.unicodeScalars.allSatisfy({ $0.value >= 65 && $0.value <= 90 })
        else { return nil }
        return code
    }

    /// The regional-indicator flag of a two-letter country code.
    public static func flag(forCountryCode code: String) -> String? {
        guard let code = normalizedCountryCode(code) else { return nil }
        var flag = ""
        for scalar in code.unicodeScalars {
            guard let indicator = Unicode.Scalar(0x1F1E6 + scalar.value - 65) else { return nil }
            flag.unicodeScalars.append(indicator)
        }
        return flag
    }

    static func describeOffset(hours: Double) -> String {
        let totalMinutes = Int((hours * 60).rounded())
        guard totalMinutes != 0 else { return "UTC" }
        let sign = totalMinutes < 0 ? "\u{2212}" : "+"
        let minutes = abs(totalMinutes)
        return minutes % 60 == 0
            ? "UTC\(sign)\(minutes / 60)"
            : "UTC\(sign)\(minutes / 60):" + (minutes % 60 < 10 ? "0" : "") + String(minutes % 60)
    }
}
