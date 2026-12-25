<p align="center">
  <img src="docs/banner.svg" alt="ISSKit: a Swift client for the Where the ISS at? API with live Apple TV and Mac trackers" width="100%">
</p>

<p align="center">
  <a href="https://github.com/halilozel1903/ISSKit/actions/workflows/ci.yml"><img src="https://github.com/halilozel1903/ISSKit/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white" alt="Swift 6.2">
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/tvOS-17%2B-000000?logo=apple" alt="tvOS 17+">
  <img src="https://img.shields.io/badge/iOS-17%2B-000000?logo=apple" alt="iOS 17+">
  <img src="https://img.shields.io/badge/SPM-compatible-brightgreen" alt="Swift Package Manager">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT License"></a>
</p>

**ISSKit** is a Swift client for the [Where the ISS at?](https://wheretheiss.at) API, with example apps for **Apple TV and Mac** that track the International Space Station live on Apple Maps. Get the station's position, altitude, velocity, sunlight or eclipse, footprint and subsolar point, poll it as an `AsyncSequence`, load past and future ground track in batches of 10 timestamps, look up the time zone and country below it, read the two-line element set, and find passes over any place on Earth. No API key, no dependencies, and every request respects the API's limit of about one request a second.

```swift
import ISSKit

let iss = ISSClient()

let now = try await iss.position()                         // SatellitePosition
now.coordinate                                             // 41.2° N, 28.9° E
now.altitude, now.velocity                                 // 417.8 km, 27,594 km/h
now.visibility                                             // .daylight or .eclipsed

let below = try await iss.coordinatesIfKnown(now.coordinate)
below?.countryCode, below?.timeZoneID                      // "TR", "Europe/Istanbul"

let track = try await iss.groundTrack(past: 45 * 60, future: 90 * 60, step: 60)   // 14 requests

for try await position in iss.livePositions(every: 5) {
    print(position.latitude, position.longitude)
}
```

> **Rate limit.** Where the ISS at? is a free service and asks clients to stay at or below **about one request per second**; faster clients get HTTP 429. Every `ISSClient` sends its requests through one `RequestThrottle`, which spaces them at least one second apart, so the live poller, ground track batches and lookups of one client never go faster than that together. Share one client in your app, and poll every few seconds rather than every second.

## Screenshots

Captured by CI from the example app, *ISS Tracker*, with live data from the Where the ISS at? API at the moment of the run: the real position, ground track, time zone and country below the station, and passes computed from the live track, on Apple Maps imagery. Nothing is bundled or simulated, so each run shows wherever the ISS happened to be.

| Apple TV: tracker | Apple TV: ground track |
| :---: | :---: |
| <img src="docs/screenshots/tv-tracker.png" alt="Apple TV: full-screen satellite map following the ISS with its footprint circle, past and future ground track, and a HUD with altitude, speed, daylight or eclipse, position, and the country and time zone below" width="420"> | <img src="docs/screenshots/tv-groundtrack.png" alt="Apple TV: a wide map around the ISS with one orbit of past track and two orbits ahead, the subsolar point, and a bar with altitude, speed, sunlight and the place below" width="420"> |

| Mac: tracker | Mac: details |
| :---: | :---: |
| <img src="docs/screenshots/mac-tracker.png" alt="Mac: the ISS Tracker window with live stats, the place below and the next passes over world cities in the sidebar, and the map with the ISS, its footprint and track" width="420"> | <img src="docs/screenshots/mac-details.png" alt="Mac: the first upcoming pass over a world city highlighted on the map, its times, elevation, direction and naked-eye visibility, the orbital elements and the current TLE" width="420"> |

## Features

- **Every endpoint**: `satellites`, `satellites/25544` (now or at a moment), `satellites/25544/positions?timestamps=…`, `satellites/25544/tles` (JSON or text) and `coordinates/{lat},{lon}`, in kilometers or miles.
- **Typed, forgiving models**: `SatellitePosition` (latitude, longitude, altitude, velocity, visibility, footprint, timestamp, daynum, `solar_lat`/`solar_lon`, units), `TLE`, `CoordinateInfo`, `Satellite`. Numbers sent as strings, unknown visibility values and `"??"` country codes all decode.
- **Rate limiting built in**: a fair `RequestThrottle` (one request a second by default) and automatic retries of HTTP 429 and 5xx that honor `Retry-After`.
- **Live poller**: `livePositions(every:)` is an `AsyncSequence` that yields a position now and then every interval, never faster than the throttle, rides out short outages, and ends when its task is cancelled.
- **Ground track**: `groundTrack(past:future:step:)` plans the timestamps, fetches them 10 at a time, and returns past and future positions; `GroundTrack.segments` splits a track where it crosses ±180° so flat maps draw it right.
- **Passes and geometry**: look angles (elevation, azimuth, range), the Sun's elevation from the subsolar point, and `PassFinder` for passes over any `Observer`, with naked-eye visibility (ISS sunlit, sky dark).
- **TLE elements**: checksums, epoch, inclination, eccentricity, mean motion, period, perigee and apogee.
- **Swift 6 strict concurrency**: the client is `Sendable`, the throttle is an actor. Tested with Swift Testing and fixtures on macOS and on tvOS and iOS simulators.

## API coverage

| Endpoint | Method |
| --- | --- |
| `GET /v1/satellites` | `satellites()` → `[Satellite]` |
| `GET /v1/satellites/{id}?units=&timestamp=` | `position(of:at:units:)` → `SatellitePosition` |
| | `livePositions(of:every:units:maxConsecutiveFailures:)` → `LivePositions` (`AsyncSequence`) |
| `GET /v1/satellites/{id}/positions?timestamps=&units=` | `positions(of:at:units:)` → `[SatellitePosition]` (1 to 10 timestamps) |
| | `positions(of:batchedAt:units:)` → `[SatellitePosition]` (any number, 10 per request) |
| | `groundTrack(of:around:past:future:step:units:)` → `GroundTrack` |
| `GET /v1/satellites/{id}/tles` | `tle(of:)` → `TLE` |
| `GET /v1/satellites/{id}/tles?format=text` | `tleText(of:)` → `String` |
| `GET /v1/coordinates/{lat},{lon}` | `coordinates(_:)` → `CoordinateInfo` |
| | `coordinatesIfKnown(_:)` → `CoordinateInfo?` (`nil` on 404) |
| anything else | `get(_:query:as:)` decodes any path into your own `Decodable` |

The satellite id defaults to `ISSClient.issID` (25544, the ISS), the only satellite the API tracks today.

## Installation

In Xcode choose **File › Add Package Dependencies…** and enter:

```
https://github.com/halilozel1903/ISSKit
```

Or add it to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/halilozel1903/ISSKit", from: "1.0.0")
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "ISSKit", package: "ISSKit"),
    ])
]
```

## Usage

### Position

```swift
let iss = ISSClient(configuration: ISSConfiguration(userAgent: "MyTracker/1.0"))

let position = try await iss.position(units: .miles)
position.altitude                     // in miles
position.altitudeKilometers           // always kilometers
position.velocityKilometersPerSecond  // ≈ 7.66
position.footprintRadiusKilometers    // half the API's footprint diameter
position.isSunlit                     // visibility == .daylight
position.solarCoordinate              // where the Sun is overhead

let earlier = try await iss.position(at: Date().addingTimeInterval(-3600))
```

### Live updates

```swift
let task = Task {
    for try await position in iss.livePositions(every: 5) {
        await MainActor.run { model.position = position }
    }
}
// later
task.cancel()   // the sequence ends
```

The interval is never shorter than the client's `minimumRequestInterval` (1 second). Transient failures (offline, 429, 5xx) wait longer and try again; after `maxConsecutiveFailures` in a row the sequence throws.

### Ground track

```swift
let track = try await iss.groundTrack(past: 45 * 60, future: 90 * 60, step: 60)
track.past        // positions up to now
track.future      // from the last past position on
track.position(nearest: Date().addingTimeInterval(600))

for segment in GroundTrack.segments(of: track.future) {   // [[GeoCoordinate]], split at ±180°
    let coordinates = segment.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    // MKPolyline(coordinates: coordinates, count: coordinates.count)
}

// Plan requests yourself:
let dates = GroundTrack.timestamps(around: Date(), past: 0, future: 3 * 3600, step: 30)
GroundTrack.batches(dates)                                 // [[Date]], 10 per request
```

One orbit takes about 92 minutes. At one sample a minute, 45 minutes back and 90 ahead is 136 positions in 14 requests, about 14 seconds at the API's pace.

### Time zone and country below

```swift
if let place = try await iss.coordinatesIfKnown(position.coordinate) {
    place.countryCode                  // "BR", or nil over the sea
    place.flag                         // "🇧🇷"
    place.countryName()                // "Brazil"
    place.timeZoneID                   // "America/Sao_Paulo"
    place.timeZone                     // TimeZone
    place.offsetDescription            // "UTC−3"
}
```

### Passes

```swift
let istanbul = Observer(name: "Istanbul", coordinate: GeoCoordinate(latitude: 41.0082, longitude: 28.9784), timeZoneID: "Europe/Istanbul")
let track = try await iss.groundTrack(past: 0, future: 12 * 3600, step: 60)

for pass in track.passes(over: [istanbul], minimumElevation: 10) {
    pass.start, pass.end, pass.duration
    pass.maxElevation                  // degrees
    pass.directionDescription          // "NW → SE"
    pass.isNakedEyeVisible             // ISS sunlit and the Sun 6° or more below the horizon
}

position.lookAngle(from: istanbul.coordinate)   // elevation, azimuth, range
```

Pass times come from the sampled track (start and end are interpolated), on a spherical Earth, so they are good to about a minute: plenty for a list, not for pointing a telescope.

### Orbital elements

```swift
let tle = try await iss.tle()
tle.header, tle.line1, tle.line2       // "ISS (ZARYA)", "1 25544U …", "2 25544 …"
tle.isChecksumValid
if let elements = tle.elements {
    elements.epoch, elements.inclination, elements.meanMotion
    elements.period                    // seconds
    elements.perigeeAltitude, elements.apogeeAltitude
}
let text = try await iss.tleText()     // three lines for other tools
```

### Errors

```swift
do {
    _ = try await iss.position(of: 1)
} catch let error as ISSError {
    switch error {
    case .http(let status, let message): break   // 404 "satellite not found", 429 after retries
    case .transport(let urlError): break
    case .decoding(let type, let description): break
    case .invalidRequest(let detail): break      // more than 10 timestamps, latitude above 90°
    case .invalidResponse: break
    }
    error.isRateLimited, error.isTransient
}
```

### Testing your code

Pass a `URLSession` whose configuration has your `URLProtocol` stub, a base URL of your own, and no throttle; the package's own tests answer every request from fixtures this way and never touch the network.

```swift
let configuration = URLSessionConfiguration.ephemeral
configuration.protocolClasses = [MyStubProtocol.self]
let client = ISSClient(configuration: ISSConfiguration(
    baseURL: URL(string: "https://stub.test/v1")!,
    session: URLSession(configuration: configuration),
    minimumRequestInterval: 0
))
```

## Example app

`Example/` holds *ISS Tracker*, built with [XcodeGen](https://github.com/yonaskolb/XcodeGen) on Apple Maps (`MKMapView` with hybrid satellite imagery):

- **Apple TV** (`ISSTrackerTV`): a full-screen map following the ISS with its marker (amber in sunlight, blue in eclipse), footprint circle, past and future ground track, and a HUD with altitude, speed, daylight or eclipse, position, and the country (with its flag) or open water below, with its time zone and local time. Press Play/Pause for the world ground track, one orbit back and two ahead, with the subsolar point.
- **Mac** (`ISSTrackerMac`): the map, and a sidebar with live stats, the place below, and the next passes over 25 world cities in the coming six hours (at least 10° high, with an eye for naked-eye passes). Pick a pass to see it on the map, with its times in the city's time zone, maximum elevation, direction, visibility, the orbital elements and the current TLE.

Both apps share one `ISSClient`, so the live poller (every 5 seconds), the time zone lookup (every 30 seconds) and the ground track batches stay at one request a second together.

```bash
brew install xcodegen
cd Example && xcodegen generate && open ISSKitDemo.xcodeproj
```

Launch with `-screenshot tracker|groundtrack|details` to open the scenes CI captures (`scripts/screenshots-mac.sh` and `scripts/screenshots.sh`).

## Requirements

- Xcode 26 or later (Swift 6.2 or newer); built and tested with Xcode 27
- macOS 14, tvOS 17, iOS 17, watchOS 10 or visionOS 1

## Credits

ISS data from [Where the ISS at?](https://wheretheiss.at), a free API. Please keep to its rate limit of about one request per second and credit it in your app. Map imagery in the example apps is Apple Maps. ISSKit is not affiliated with wheretheiss.at, NASA or any space agency.

## License

ISSKit is available under the MIT license. See [LICENSE](LICENSE).
