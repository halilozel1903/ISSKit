import Foundation

/// The API sends most numbers as JSON numbers, but some (the coordinates endpoint's latitude and
/// longitude, the TLE endpoint's id) as strings. These helpers accept both.
extension KeyedDecodingContainer {
    func lenientDouble(forKey key: Key) throws -> Double {
        if let value = try lenientDoubleIfPresent(forKey: key) {
            return value
        }
        throw DecodingError.valueNotFound(
            Double.self,
            DecodingError.Context(codingPath: codingPath + [key], debugDescription: "Expected a number for \(key.stringValue)")
        )
    }

    func lenientDoubleIfPresent(forKey key: Key) throws -> Double? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        if let double = try? decode(Double.self, forKey: key) {
            return double
        }
        if let string = try? decode(String.self, forKey: key) {
            let trimmed = string.trimmingCharacters(in: .whitespaces)
            if let double = Double(trimmed) {
                return double
            }
            if trimmed.isEmpty || trimmed.lowercased() == "null" {
                return nil
            }
        }
        throw DecodingError.typeMismatch(
            Double.self,
            DecodingError.Context(codingPath: codingPath + [key], debugDescription: "Expected a number or a numeric string for \(key.stringValue)")
        )
    }

    func lenientInt(forKey key: Key) throws -> Int {
        let double = try lenientDouble(forKey: key)
        guard double.isFinite, double.rounded() == double, abs(double) < 9.0e15 else {
            throw DecodingError.typeMismatch(
                Int.self,
                DecodingError.Context(codingPath: codingPath + [key], debugDescription: "Expected a whole number for \(key.stringValue)")
            )
        }
        return Int(double)
    }

    func lenientStringIfPresent(forKey key: Key) throws -> String? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        if let string = try? decode(String.self, forKey: key) {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let int = try? decode(Int.self, forKey: key) {
            return String(int)
        }
        if let double = try? decode(Double.self, forKey: key) {
            return String(double)
        }
        return nil
    }

    func lenientDate(forKey key: Key) throws -> Date {
        Date(timeIntervalSince1970: try lenientDouble(forKey: key))
    }
}
