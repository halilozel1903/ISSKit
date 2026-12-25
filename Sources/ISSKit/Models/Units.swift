import Foundation

/// The unit of altitude, velocity and footprint in a ``SatellitePosition``.
///
/// With `.kilometers` (the API's default) altitude and footprint are in kilometers and velocity in
/// kilometers per hour; with `.miles`, in miles and miles per hour.
public enum DistanceUnit: String, Sendable, Hashable, Codable, CaseIterable {
    case kilometers
    case miles

    /// Kilometers in one of this unit.
    public var kilometers: Double {
        switch self {
        case .kilometers: 1
        case .miles: 1.609344
        }
    }

    /// `"km"` or `"mi"`.
    public var symbol: String {
        switch self {
        case .kilometers: "km"
        case .miles: "mi"
        }
    }

    /// `"km/h"` or `"mph"`.
    public var speedSymbol: String {
        switch self {
        case .kilometers: "km/h"
        case .miles: "mph"
        }
    }

    /// Converts a length in this unit to kilometers.
    public func toKilometers(_ value: Double) -> Double {
        value * kilometers
    }
}

/// Whether the satellite is lit by the Sun or in Earth's shadow.
public enum Visibility: Sendable, Hashable {
    /// In sunlight (the API's `"daylight"`).
    case daylight
    /// In Earth's shadow (the API's `"eclipsed"`).
    case eclipsed
    /// A value this version does not know.
    case other(String)

    public init(rawValue: String) {
        switch rawValue.lowercased() {
        case "daylight": self = .daylight
        case "eclipsed": self = .eclipsed
        default: self = .other(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .daylight: "daylight"
        case .eclipsed: "eclipsed"
        case let .other(value): value
        }
    }

    /// The satellite reflects sunlight, so it can be seen from the dark ground below.
    public var isSunlit: Bool {
        self == .daylight
    }
}
