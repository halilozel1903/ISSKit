import Foundation

/// A two-line element set, from `GET /satellites/{id}/tles`.
public struct TLE: Sendable, Hashable, Decodable {
    /// The NORAD catalog id. The API sends it as a string.
    public var satelliteID: Int
    /// The API's name, `"iss"`.
    public var name: String
    /// The title line, `"ISS (ZARYA)"`.
    public var header: String
    /// Line 1 of the element set.
    public var line1: String
    /// Line 2 of the element set.
    public var line2: String
    /// The moment the request asked for.
    public var requestedAt: Date?
    /// When the API fetched this element set.
    public var fetchedAt: Date?

    public init(satelliteID: Int, name: String, header: String, line1: String, line2: String, requestedAt: Date? = nil, fetchedAt: Date? = nil) {
        self.satelliteID = satelliteID
        self.name = name
        self.header = header
        self.line1 = line1
        self.line2 = line2
        self.requestedAt = requestedAt
        self.fetchedAt = fetchedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, header, line1, line2
        case requestedTimestamp = "requested_timestamp"
        case tleTimestamp = "tle_timestamp"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        satelliteID = try container.lenientInt(forKey: .id)
        name = try container.lenientStringIfPresent(forKey: .name) ?? ""
        header = try container.lenientStringIfPresent(forKey: .header) ?? ""
        line1 = try container.decode(String.self, forKey: .line1)
        line2 = try container.decode(String.self, forKey: .line2)
        requestedAt = try container.lenientDoubleIfPresent(forKey: .requestedTimestamp).map(Date.init(timeIntervalSince1970:))
        fetchedAt = try container.lenientDoubleIfPresent(forKey: .tleTimestamp).map(Date.init(timeIntervalSince1970:))
    }

    /// The three lines as most tools expect them: header, line 1, line 2.
    public var text: String {
        [header, line1, line2].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Both lines pass their modulo-10 checksum.
    public var isChecksumValid: Bool {
        Self.isChecksumValid(line1) && Self.isChecksumValid(line2)
    }

    /// The orbital elements of the two lines, or `nil` when a line is too short or a field
    /// does not parse.
    public var elements: OrbitalElements? {
        OrbitalElements(line1: line1, line2: line2)
    }

    /// Checks the last digit of a TLE line: the sum of its digits, with every minus sign counted
    /// as 1, modulo 10.
    public static func isChecksumValid(_ line: String) -> Bool {
        let characters = Array(line.trimmingCharacters(in: .whitespaces))
        guard characters.count == 69, let expected = characters[68].wholeNumberValue else { return false }
        var sum = 0
        for character in characters[0..<68] {
            if let digit = character.wholeNumberValue {
                sum += digit
            } else if character == "-" {
                sum += 1
            }
        }
        return sum % 10 == expected
    }
}

/// The mean orbital elements of a ``TLE``, read from their fixed columns.
public struct OrbitalElements: Sendable, Hashable {
    /// Earth's gravitational parameter, km³/s².
    static let mu = 398_600.4418
    /// Earth's equatorial radius, km.
    static let equatorialRadius = 6378.137

    /// The moment the elements describe.
    public var epoch: Date
    /// Inclination, degrees.
    public var inclination: Double
    /// Right ascension of the ascending node, degrees.
    public var rightAscension: Double
    /// Eccentricity, 0 for a circle.
    public var eccentricity: Double
    /// Argument of perigee, degrees.
    public var argumentOfPerigee: Double
    /// Mean anomaly, degrees.
    public var meanAnomaly: Double
    /// Revolutions per day.
    public var meanMotion: Double
    /// Orbits completed at the epoch.
    public var revolutionNumber: Int?

    /// The time of one orbit, in seconds.
    public var period: TimeInterval { 86_400 / meanMotion }

    /// The semi-major axis in kilometers, from the mean motion by Kepler's third law.
    public var semiMajorAxis: Double {
        let n = meanMotion * 2 * .pi / 86_400
        return cbrt(Self.mu / (n * n))
    }

    /// The lowest height above the equatorial radius, in kilometers.
    public var perigeeAltitude: Double { semiMajorAxis * (1 - eccentricity) - Self.equatorialRadius }

    /// The greatest height above the equatorial radius, in kilometers.
    public var apogeeAltitude: Double { semiMajorAxis * (1 + eccentricity) - Self.equatorialRadius }

    public init(
        epoch: Date,
        inclination: Double,
        rightAscension: Double,
        eccentricity: Double,
        argumentOfPerigee: Double,
        meanAnomaly: Double,
        meanMotion: Double,
        revolutionNumber: Int?
    ) {
        self.epoch = epoch
        self.inclination = inclination
        self.rightAscension = rightAscension
        self.eccentricity = eccentricity
        self.argumentOfPerigee = argumentOfPerigee
        self.meanAnomaly = meanAnomaly
        self.meanMotion = meanMotion
        self.revolutionNumber = revolutionNumber
    }

    /// Parses lines 1 and 2 of a TLE.
    public init?(line1: String, line2: String) {
        let one = Array(line1)
        let two = Array(line2)
        guard one.count >= 32, two.count >= 63, one.first == "1", two.first == "2" else { return nil }

        func field(_ characters: [Character], _ range: Range<Int>) -> String {
            let upper = min(range.upperBound, characters.count)
            guard range.lowerBound < upper else { return "" }
            return String(characters[range.lowerBound..<upper]).trimmingCharacters(in: .whitespaces)
        }

        // Line 1, columns 19–32: two-digit year and fractional day of the year.
        let epochField = field(one, 18..<32)
        guard epochField.count > 2,
              let year = Int(epochField.prefix(2)),
              let dayOfYear = Double(epochField.dropFirst(2)),
              let epoch = Self.date(year: year < 57 ? 2000 + year : 1900 + year, dayOfYear: dayOfYear)
        else { return nil }

        guard let inclination = Double(field(two, 8..<16)),
              let rightAscension = Double(field(two, 17..<25)),
              let eccentricity = Double("0." + field(two, 26..<33)),
              let argumentOfPerigee = Double(field(two, 34..<42)),
              let meanAnomaly = Double(field(two, 43..<51)),
              let meanMotion = Double(field(two, 52..<63)),
              meanMotion > 0
        else { return nil }

        self.init(
            epoch: epoch,
            inclination: inclination,
            rightAscension: rightAscension,
            eccentricity: eccentricity,
            argumentOfPerigee: argumentOfPerigee,
            meanAnomaly: meanAnomaly,
            meanMotion: meanMotion,
            revolutionNumber: Int(field(two, 63..<68))
        )
    }

    /// January 1 of `year` at 00:00 UTC plus `dayOfYear − 1` days.
    static func date(year: Int, dayOfYear: Double) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard dayOfYear >= 1,
              let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1))
        else { return nil }
        return start.addingTimeInterval((dayOfYear - 1) * 86_400)
    }
}
