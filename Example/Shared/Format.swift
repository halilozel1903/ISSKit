import Foundation
import ISSKit

/// Text for the HUD and sidebar.
enum Format {
    static let english = Locale(identifier: "en_US")

    static func latitude(_ value: Double) -> String {
        String(format: "%.2f° %@", abs(value), value >= 0 ? "N" : "S")
    }

    static func longitude(_ value: Double) -> String {
        String(format: "%.2f° %@", abs(value), value >= 0 ? "E" : "W")
    }

    static func whole(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)).locale(english))
    }

    static func altitude(_ position: SatellitePosition) -> String {
        "\(whole(position.altitude)) \(position.units.symbol)"
    }

    static func speed(_ position: SatellitePosition) -> String {
        "\(whole(position.velocity)) \(position.units.speedSymbol)"
    }

    static func speedPerSecond(_ position: SatellitePosition) -> String {
        String(format: "%.2f km/s", position.velocityKilometersPerSecond)
    }

    static func footprint(_ position: SatellitePosition) -> String {
        "\(whole(position.footprint)) \(position.units.symbol) wide"
    }

    static func degrees(_ value: Double) -> String {
        "\(whole(value))°"
    }

    static func sunlight(_ visibility: Visibility) -> String {
        switch visibility {
        case .daylight: "Daylight"
        case .eclipsed: "Eclipse"
        case let .other(value): value.capitalized
        }
    }

    static func sunlightDetail(_ visibility: Visibility) -> String {
        switch visibility {
        case .daylight: "Lit by the Sun"
        case .eclipsed: "In Earth's shadow"
        case .other: "Sunlight unknown"
        }
    }

    static func sunlightSymbol(_ visibility: Visibility) -> String {
        visibility.isSunlit ? "sun.max.fill" : "moon.stars.fill"
    }

    /// `"14:03:21"` in `zone`.
    static func clock(_ date: Date, zone: TimeZone?, seconds: Bool = true) -> String {
        format(date, seconds ? "HH:mm:ss" : "HH:mm", zone: zone)
    }

    /// `"Tue 21:14"` in `zone`.
    static func dayAndTime(_ date: Date, zone: TimeZone?) -> String {
        format(date, "EEE HH:mm", zone: zone)
    }

    /// `"26 Oct 2026, 08:14 UTC"`.
    static func utcDateTime(_ date: Date) -> String {
        format(date, "d MMM yyyy, HH:mm", zone: TimeZone(identifier: "UTC")) + " UTC"
    }

    static func minutes(_ interval: TimeInterval) -> String {
        let minutes = max(1, Int((interval / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    static func countryName(_ code: String?) -> String? {
        code.flatMap { english.localizedString(forRegionCode: $0) }
    }

    /// The time zone's offset now, such as `"UTC+3"`.
    static func offset(of zone: TimeZone, at date: Date = Date()) -> String {
        let hours = Double(zone.secondsFromGMT(for: date)) / 3600
        let total = Int((hours * 60).rounded())
        guard total != 0 else { return "UTC" }
        let sign = total < 0 ? "\u{2212}" : "+"
        let minutes = abs(total)
        return minutes % 60 == 0 ? "UTC\(sign)\(minutes / 60)" : "UTC\(sign)\(minutes / 60):\(String(format: "%02ld", minutes % 60))"
    }

    private static func format(_ date: Date, _ pattern: String, zone: TimeZone?) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone ?? TimeZone(identifier: "UTC")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
