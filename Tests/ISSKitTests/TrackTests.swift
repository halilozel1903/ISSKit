import Foundation
import Testing
@testable import ISSKit

@Suite("Ground track")
struct TrackTests {
    @Test func timestampsAroundAReference() {
        let reference = Date(timeIntervalSince1970: 1_000.9)
        let dates = GroundTrack.timestamps(around: reference, past: 180, future: 120, step: 60)
        let seconds = dates.map(\.timeIntervalSince1970)
        #expect(seconds == [820.0, 880.0, 940.0, 1000.0, 1060.0, 1120.0])
    }

    @Test func timestampsForAnOrbit() {
        let dates = GroundTrack.timestamps(around: Date(timeIntervalSince1970: 0), past: 45 * 60, future: 90 * 60, step: 60)
        #expect(dates.count == 136)
        #expect(GroundTrack.batches(dates).count == 14)
    }

    @Test func batchesOfAtMostTen() {
        let dates = (0..<25).map { Date(timeIntervalSince1970: Double($0)) }
        #expect(GroundTrack.batches(dates).map(\.count) == [10, 10, 5])
        #expect(GroundTrack.batches(dates, size: 4).map(\.count) == [4, 4, 4, 4, 4, 4, 1])
        // Never more than the API's limit, whatever is asked for.
        #expect(GroundTrack.batches(dates, size: 50).map(\.count) == [10, 10, 5])
        #expect(GroundTrack.batches([]).isEmpty)
    }

    @Test func splitsAtTheAntimeridian() {
        let coordinates = [
            GeoCoordinate(latitude: 10, longitude: 170),
            GeoCoordinate(latitude: 12, longitude: 176),
            GeoCoordinate(latitude: 14, longitude: -178),
            GeoCoordinate(latitude: 16, longitude: -172),
        ]
        let segments = GroundTrack.segments(of: coordinates)
        #expect(segments.count == 2)
        let east = segments[0]
        let west = segments[1]
        #expect(east.count == 3)
        #expect(west.count == 3)
        #expect(east.last?.longitude == 180)
        #expect(west.first?.longitude == -180)
        // 176 → 182 (−178): the meridian is two thirds of the way, at latitude 13⅓.
        let latitude = east.last?.latitude ?? 0
        #expect(abs(latitude - 12 - 4.0 / 3.0) < 1e-9)
        #expect(west.first?.latitude == east.last?.latitude)
    }

    @Test func splitsGoingWestToo() {
        let segments = GroundTrack.segments(of: [
            GeoCoordinate(latitude: 0, longitude: -175),
            GeoCoordinate(latitude: 0, longitude: 175),
        ])
        #expect(segments.count == 2)
        #expect(segments[0].last?.longitude == -180)
        #expect(segments[1].first?.longitude == 180)
    }

    @Test func keepsATrackThatDoesNotCross() {
        let segments = GroundTrack.segments(of: [
            GeoCoordinate(latitude: 0, longitude: -10),
            GeoCoordinate(latitude: 5, longitude: 10),
            GeoCoordinate(latitude: 10, longitude: 30),
        ])
        #expect(segments.count == 1)
        #expect(segments[0].count == 3)
        #expect(GroundTrack.segments(of: [GeoCoordinate]()).isEmpty)
    }

    @Test func pastAndFuture() throws {
        let positions = try Fixture.decode([SatellitePosition].self, from: "positions")
        let track = GroundTrack(reference: Date(timeIntervalSince1970: 1_761_480_120), positions: positions.reversed())
        #expect(track.positions.first?.timestamp == Date(timeIntervalSince1970: 1_761_480_000))
        #expect(track.past.count == 3)
        #expect(track.future.count == 8)
        #expect(track.future.first == track.past.last)
        #expect(track.position(nearest: Date(timeIntervalSince1970: 1_761_480_200))?.timestamp == Date(timeIntervalSince1970: 1_761_480_180))
    }
}

@Suite("Geometry")
struct GeometryTests {
    @Test func distances() {
        let origin = GeoCoordinate(latitude: 0, longitude: 0)
        let quarter = GeoCoordinate(latitude: 0, longitude: 90)
        #expect(abs(origin.distance(to: quarter) - .pi / 2 * GeoCoordinate.earthRadius) < 1e-6)
        #expect(origin.distance(to: origin) == 0)
        #expect(abs(origin.bearing(to: quarter) - 90) < 1e-9)
        #expect(abs(origin.bearing(to: GeoCoordinate(latitude: 10, longitude: 0))) < 1e-9)
        #expect(abs(origin.bearing(to: GeoCoordinate(latitude: 0, longitude: -10)) - 270) < 1e-9)
    }

    @Test func elevationOverhead() {
        let observer = GeoCoordinate(latitude: 41, longitude: 29)
        let overhead = LookAngle(observer: observer, subpoint: observer, altitude: 420)
        #expect(abs(overhead.elevation - 90) < 1e-9)
        #expect(abs(overhead.range - 420) < 1e-6)
    }

    @Test func elevationAtTheHorizon() {
        // At 420 km the horizon is acos(R / (R + h)) away from the subpoint.
        let radius = GeoCoordinate.earthRadius
        let horizonAngle = acos(radius / (radius + 420)) * 180 / .pi
        let observer = GeoCoordinate(latitude: 0, longitude: 0)
        let atHorizon = LookAngle(observer: observer, subpoint: GeoCoordinate(latitude: 0, longitude: horizonAngle), altitude: 420)
        #expect(abs(atHorizon.elevation) < 1e-6)
        #expect(abs(atHorizon.azimuth - 90) < 1e-9)
        let below = LookAngle(observer: observer, subpoint: GeoCoordinate(latitude: 0, longitude: -(horizonAngle + 5)), altitude: 420)
        #expect(below.elevation < 0)
        #expect(below.compassDirection == "W")
    }

    @Test func compassDirections() {
        #expect(LookAngle.compassDirection(0) == "N")
        #expect(LookAngle.compassDirection(359) == "N")
        #expect(LookAngle.compassDirection(44) == "NE")
        #expect(LookAngle.compassDirection(135) == "SE")
        #expect(LookAngle.compassDirection(-90) == "W")
    }

    @Test func sunElevation() {
        let subsolar = GeoCoordinate(latitude: 0, longitude: 0)
        #expect(abs(subsolar.sunElevation(subsolarPoint: subsolar) - 90) < 1e-9)
        let night = GeoCoordinate(latitude: 0, longitude: 180)
        #expect(abs(night.sunElevation(subsolarPoint: subsolar) - -90) < 1e-9)
        let dusk = GeoCoordinate(latitude: 0, longitude: 96)
        #expect(abs(dusk.sunElevation(subsolarPoint: subsolar) - -6) < 1e-9)
    }

    @Test func normalizesLongitudes() {
        #expect(GeoCoordinate.normalizedLongitude(190) == -170)
        #expect(GeoCoordinate.normalizedLongitude(-190) == 170)
        #expect(GeoCoordinate.normalizedLongitude(180) == 180)
        #expect(GeoCoordinate.normalizedLongitude(-180) == -180)
        #expect(GeoCoordinate.normalizedLongitude(540) == 180)
        #expect(GeoCoordinate.normalizedLongitude(0) == 0)
        #expect(GeoCoordinate(latitude: 0, longitude: 181).isValid == false)
    }
}

@Suite("Passes")
struct PassTests {
    /// A track straight up the meridian of the observer, 1° of latitude a minute.
    func meridianTrack(observerLongitude: Double = 0, offset: Double = 0, visibility: Visibility = .daylight, solar: GeoCoordinate? = nil) -> [SatellitePosition] {
        (0...60).map { minute in
            samplePosition(
                latitude: -30 + Double(minute),
                longitude: observerLongitude + offset,
                at: Double(minute) * 60,
                visibility: visibility,
                solar: solar
            )
        }
    }

    @Test func findsAnOverheadPass() throws {
        let observer = Observer(name: "Equator", coordinate: GeoCoordinate(latitude: 0, longitude: 0))
        let passes = PassFinder.passes(over: observer, in: meridianTrack(), minimumElevation: 10)
        #expect(passes.count == 1)
        let pass = try #require(passes.first)
        #expect(abs(pass.maxElevation - 90) < 1e-9)
        #expect(pass.peak == Date(timeIntervalSince1970: 30 * 60))
        // Symmetric around the peak.
        let rise = pass.peak.timeIntervalSince(pass.start)
        let set = pass.end.timeIntervalSince(pass.peak)
        #expect(abs(rise - set) < 1e-6)
        #expect(pass.duration > 0)
        #expect(pass.directionDescription == "S \u{2192} N")
        #expect(pass.positions.allSatisfy { $0.lookAngle(from: observer.coordinate).elevation >= 10 })
        #expect(pass.id == "Equator@\(Int(pass.start.timeIntervalSince1970))")
    }

    @Test func aLowerMinimumMakesALongerPass() throws {
        let observer = Observer(name: "Equator", coordinate: GeoCoordinate(latitude: 0, longitude: 0))
        let high = try #require(PassFinder.passes(over: observer, in: meridianTrack(), minimumElevation: 30).first)
        let low = try #require(PassFinder.passes(over: observer, in: meridianTrack(), minimumElevation: 0).first)
        #expect(low.duration > high.duration)
        #expect(low.start < high.start)
    }

    @Test func noPassWhenTheTrackIsFarAway() {
        let observer = Observer(name: "Far", coordinate: GeoCoordinate(latitude: 0, longitude: 60))
        #expect(PassFinder.passes(over: observer, in: meridianTrack()).isEmpty)
    }

    @Test func leavesOutPassesCutOffByTheTrack() {
        let observer = Observer(name: "Edge", coordinate: GeoCoordinate(latitude: -30, longitude: 0))
        #expect(PassFinder.passes(over: observer, in: meridianTrack()).isEmpty)
        #expect(PassFinder.passes(over: observer, in: Array(meridianTrack().prefix(2))).isEmpty)
    }

    @Test func nakedEyeVisibility() throws {
        let observer = Observer(name: "Night", coordinate: GeoCoordinate(latitude: 0, longitude: 0))
        // The Sun overhead at 120° E: 120° away, so 30° below the observer's horizon.
        let sun = GeoCoordinate(latitude: 0, longitude: 120)
        let lit = try #require(PassFinder.passes(over: observer, in: meridianTrack(solar: sun)).first)
        #expect(lit.isSunlitAtPeak)
        #expect(abs((lit.sunElevationAtPeak ?? 0) - -30) < 1e-9)
        #expect(lit.isNakedEyeVisible)

        let shadow = try #require(PassFinder.passes(over: observer, in: meridianTrack(visibility: .eclipsed, solar: sun)).first)
        #expect(!shadow.isNakedEyeVisible)

        let daytime = try #require(PassFinder.passes(over: observer, in: meridianTrack(solar: GeoCoordinate(latitude: 0, longitude: 10))).first)
        #expect(!daytime.isNakedEyeVisible)

        let unknownSun = try #require(PassFinder.passes(over: observer, in: meridianTrack()).first)
        #expect(!unknownSun.isNakedEyeVisible)
    }

    @Test func passesOverSeveralObserversAreSorted() {
        let north = Observer(name: "North", coordinate: GeoCoordinate(latitude: 10, longitude: 0))
        let south = Observer(name: "South", coordinate: GeoCoordinate(latitude: -10, longitude: 0))
        let passes = PassFinder.passes(over: [north, south], in: meridianTrack())
        #expect(passes.map(\.observer.name) == ["South", "North"])
        let track = GroundTrack(reference: Date(timeIntervalSince1970: 0), positions: meridianTrack())
        #expect(track.passes(over: [north, south]).map(\.observer.name) == ["South", "North"])
    }
}
