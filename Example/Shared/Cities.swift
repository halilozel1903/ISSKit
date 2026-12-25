import ISSKit

/// World cities the example finds passes for. The ISS flies between 51.6° N and 51.6° S, so
/// cities in that band (and a little beyond, such as Moscow) can see it.
enum Cities {
    static let all: [Observer] = [
        city("London", "GB", 51.5074, -0.1278, "Europe/London"),
        city("Paris", "FR", 48.8566, 2.3522, "Europe/Paris"),
        city("Istanbul", "TR", 41.0082, 28.9784, "Europe/Istanbul"),
        city("Moscow", "RU", 55.7558, 37.6173, "Europe/Moscow"),
        city("Cairo", "EG", 30.0444, 31.2357, "Africa/Cairo"),
        city("Lagos", "NG", 6.5244, 3.3792, "Africa/Lagos"),
        city("Nairobi", "KE", -1.2921, 36.8219, "Africa/Nairobi"),
        city("Johannesburg", "ZA", -26.2041, 28.0473, "Africa/Johannesburg"),
        city("Dubai", "AE", 25.2048, 55.2708, "Asia/Dubai"),
        city("Mumbai", "IN", 19.0760, 72.8777, "Asia/Kolkata"),
        city("Singapore", "SG", 1.3521, 103.8198, "Asia/Singapore"),
        city("Beijing", "CN", 39.9042, 116.4074, "Asia/Shanghai"),
        city("Tokyo", "JP", 35.6762, 139.6503, "Asia/Tokyo"),
        city("Sydney", "AU", -33.8688, 151.2093, "Australia/Sydney"),
        city("Auckland", "NZ", -36.8485, 174.7633, "Pacific/Auckland"),
        city("Honolulu", "US", 21.3069, -157.8583, "Pacific/Honolulu"),
        city("Los Angeles", "US", 34.0522, -118.2437, "America/Los_Angeles"),
        city("Denver", "US", 39.7392, -104.9903, "America/Denver"),
        city("Mexico City", "MX", 19.4326, -99.1332, "America/Mexico_City"),
        city("Houston", "US", 29.7604, -95.3698, "America/Chicago"),
        city("New York", "US", 40.7128, -74.0060, "America/New_York"),
        city("Bogotá", "CO", 4.7110, -74.0721, "America/Bogota"),
        city("Lima", "PE", -12.0464, -77.0428, "America/Lima"),
        city("São Paulo", "BR", -23.5505, -46.6333, "America/Sao_Paulo"),
        city("Buenos Aires", "AR", -34.6037, -58.3816, "America/Argentina/Buenos_Aires"),
    ]

    private static func city(_ name: String, _ country: String, _ latitude: Double, _ longitude: Double, _ zone: String) -> Observer {
        Observer(name: name, coordinate: GeoCoordinate(latitude: latitude, longitude: longitude), timeZoneID: zone, countryCode: country)
    }
}
