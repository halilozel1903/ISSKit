import Foundation
import Testing
@testable import ISSKit

@Suite("Decoding")
struct DecodingTests {
    @Test func satellites() throws {
        let satellites = try Fixture.decode([Satellite].self, from: "satellites")
        #expect(satellites == [Satellite(id: 25544, name: "iss")])
    }

    @Test func position() throws {
        let position = try Fixture.decode(SatellitePosition.self, from: "position")
        #expect(position.name == "iss")
        #expect(position.satelliteID == 25544)
        #expect(abs(position.latitude - 26.27956077871) < 1e-9)
        #expect(abs(position.longitude - -16.99510483074) < 1e-9)
        #expect(position.altitude == 417.0)
        #expect(position.velocity == 27594.0)
        #expect(position.visibility == .daylight)
        #expect(position.isSunlit)
        #expect(position.units == .kilometers)
        #expect(position.timestamp == Date(timeIntervalSince1970: 1_761_480_000))
        #expect(position.dayNumber == 2460975.0)
        #expect(position.solarLatitude == -12.47)
        #expect(position.solarLongitude == 0.0)
        #expect(abs(position.footprintRadiusKilometers - 2244.75) < 0.01)
        #expect(abs(position.velocityKilometersPerSecond - 7.665) < 0.001)
    }

    @Test func positionInMiles() throws {
        let miles = try Fixture.decode(SatellitePosition.self, from: "position-miles")
        let kilometers = try Fixture.decode(SatellitePosition.self, from: "position")
        #expect(miles.units == .miles)
        #expect(abs(miles.altitudeKilometers - kilometers.altitudeKilometers) < 0.001)
        #expect(abs(miles.velocityKilometersPerHour - kilometers.velocityKilometersPerHour) < 0.01)
        #expect(DistanceUnit.miles.speedSymbol == "mph")
    }

    @Test func positionsList() throws {
        let positions = try Fixture.decode([SatellitePosition].self, from: "positions")
        #expect(positions.count == 10)
        #expect(positions.first?.timestamp == Date(timeIntervalSince1970: 1_761_480_000))
        #expect(positions.last?.timestamp == Date(timeIntervalSince1970: 1_761_480_540))
    }

    @Test func solarLongitudeIsWrapped() throws {
        let json = #"{"name":"iss","id":25544,"latitude":10,"longitude":20,"altitude":420,"velocity":27600,"visibility":"eclipsed","footprint":4500,"timestamp":1761480000,"solar_lat":-12.5,"solar_lon":238.78,"units":"kilometers"}"#
        let position = try JSONDecoder().decode(SatellitePosition.self, from: Data(json.utf8))
        #expect(position.visibility == .eclipsed)
        #expect(!position.isSunlit)
        let solarLongitude = try #require(position.solarLongitude)
        #expect(abs(solarLongitude - -121.22) < 1e-9)
    }

    @Test func lenientNumbersAndUnknownValues() throws {
        let json = #"{"name":"iss","id":"25544","latitude":"-51.5","longitude":"179.25","altitude":"421.5","velocity":27600,"visibility":"penumbra","footprint":null,"timestamp":"1761480000","units":"parsecs"}"#
        let position = try JSONDecoder().decode(SatellitePosition.self, from: Data(json.utf8))
        #expect(position.satelliteID == 25544)
        #expect(position.latitude == -51.5)
        #expect(position.longitude == 179.25)
        #expect(position.altitude == 421.5)
        #expect(position.visibility == .other("penumbra"))
        #expect(position.footprint == 0)
        #expect(position.units == .kilometers)
        #expect(position.solarCoordinate == nil)
    }

    @Test func tle() throws {
        let tle = try Fixture.decode(TLE.self, from: "tle")
        #expect(tle.satelliteID == 25544)
        #expect(tle.header == "ISS (ZARYA)")
        #expect(tle.requestedAt == Date(timeIntervalSince1970: 1_428_343_829))
        #expect(tle.fetchedAt == Date(timeIntervalSince1970: 1_428_324_049))
        #expect(tle.isChecksumValid)
        #expect(tle.text.split(separator: "\n").count == 3)

        let elements = try #require(tle.elements)
        #expect(elements.inclination == 51.6469)
        #expect(elements.rightAscension == 213.6728)
        #expect(elements.eccentricity == 0.0005479)
        #expect(elements.argumentOfPerigee == 182.5512)
        #expect(elements.meanAnomaly == 271.3034)
        #expect(elements.meanMotion == 15.55468594)
        #expect(elements.revolutionNumber == 93676)
        #expect(abs(elements.epoch.timeIntervalSince1970 - 1_428_324_049.128) < 0.01)
        #expect(abs(elements.period - 5554.6) < 1)
        #expect(elements.perigeeAltitude > 380 && elements.perigeeAltitude < 410)
        #expect(elements.apogeeAltitude > elements.perigeeAltitude)
    }

    @Test func tleChecksum() throws {
        let tle = try Fixture.decode(TLE.self, from: "tle")
        #expect(TLE.isChecksumValid(tle.line1))
        var broken = tle.line1
        broken.removeLast()
        broken.append("0")
        #expect(!TLE.isChecksumValid(broken))
        #expect(!TLE.isChecksumValid("1 25544U"))
        #expect(OrbitalElements(line1: "1 short", line2: "2 short") == nil)
    }

    @Test func coordinates() throws {
        let info = try Fixture.decode(CoordinateInfo.self, from: "coordinates")
        #expect(info.latitude == 37.795517)
        #expect(info.longitude == -122.393693)
        #expect(info.timeZoneID == "America/Los_Angeles")
        #expect(info.timeZone?.identifier == "America/Los_Angeles")
        #expect(info.offset == -7)
        #expect(info.offsetDescription == "UTC\u{2212}7")
        #expect(info.countryCode == "US")
        #expect(info.flag == "🇺🇸")
        #expect(info.countryName(locale: Locale(identifier: "en_US")) == "United States")
        #expect(info.mapURL?.host == "maps.google.com")
    }

    @Test func coordinatesOverTheSea() throws {
        let info = try Fixture.decode(CoordinateInfo.self, from: "coordinates-ocean")
        #expect(info.countryCode == nil)
        #expect(info.flag == nil)
        #expect(info.countryName() == nil)
        #expect(info.timeZoneID == "Pacific/Tahiti")
        #expect(info.offsetDescription == "UTC\u{2212}10")
    }

    @Test func offsetsAndFlags() {
        #expect(CoordinateInfo.describeOffset(hours: 0) == "UTC")
        #expect(CoordinateInfo.describeOffset(hours: 5.5) == "UTC+5:30")
        #expect(CoordinateInfo.describeOffset(hours: 3) == "UTC+3")
        #expect(CoordinateInfo.describeOffset(hours: -9.5) == "UTC\u{2212}9:30")
        #expect(CoordinateInfo.flag(forCountryCode: "tr") == "🇹🇷")
        #expect(CoordinateInfo.flag(forCountryCode: "??") == nil)
        let fixed = CoordinateInfo(latitude: 0, longitude: 0, timeZoneID: "Not/AZone", offset: 5.5, countryCode: nil)
        #expect(fixed.timeZone?.secondsFromGMT() == 19_800)
    }
}
