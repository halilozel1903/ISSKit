import ISSKit
import MapKit
import SwiftUI

#if os(macOS)
typealias PlatformColor = NSColor
typealias PlatformImage = NSImage
typealias PlatformEdgeInsets = NSEdgeInsets
#else
typealias PlatformColor = UIColor
typealias PlatformImage = UIImage
typealias PlatformEdgeInsets = UIEdgeInsets
#endif

/// A city pin on the map.
struct MapPin: Equatable, Identifiable {
    var id: String
    var title: String
    var coordinate: GeoCoordinate
}

/// Everything the map draws.
struct TrackMapContent: Equatable {
    var iss: GeoCoordinate?
    var issSunlit = true
    /// Half the API's footprint, in kilometers.
    var footprintRadius: Double = 0
    var past: [[GeoCoordinate]] = []
    var future: [[GeoCoordinate]] = []
    var highlight: [[GeoCoordinate]] = []
    var sun: GeoCoordinate?
    var pins: [MapPin] = []
    /// Bigger lines and markers for the television.
    var large = false
}

/// What part of the world the map shows.
enum TrackMapFraming: Equatable {
    /// Centered on the ISS, so many degrees of latitude and longitude around it.
    case follow(latitudeSpan: Double, longitudeSpan: Double)
    /// The whole width of the world, centered on the ISS's longitude.
    case world
    /// Fits these points.
    case fit([GeoCoordinate])
}

/// An Apple Maps view (MKMapView) with the ISS, its footprint and ground track, on tvOS and macOS.
///
/// SwiftUI's `Map` has no signal for "the tiles are loaded"; MKMapView reports
/// `mapViewDidFinishRenderingMap(_:fullyRendered:)`, which the screenshot scenes wait for.
struct TrackMapView {
    var content: TrackMapContent
    var framing: TrackMapFraming
    /// Space covered by the HUD; framing keeps the ISS out from under it.
    var insets = EdgeInsets()
    /// Recenter whenever the ISS moves (``TrackMapFraming/follow(latitudeSpan:longitudeSpan:)`` only).
    var follows = false
    var interactive = false
    /// Called with `true` when the map finished rendering with every tile.
    var onRendered: @MainActor (Bool) -> Void = { _ in }
    /// Called when the framing changes, before new tiles load.
    var onFramingChanged: @MainActor () -> Void = {}

    @MainActor
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    private func makeMapView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        let configuration = MKHybridMapConfiguration(elevationStyle: .flat)
        configuration.pointOfInterestFilter = .excludingAll
        mapView.preferredConfiguration = configuration
        mapView.delegate = context.coordinator
        #if !os(tvOS)
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false
        #endif
        mapView.isZoomEnabled = interactive
        mapView.isScrollEnabled = interactive
        #if os(macOS)
        mapView.showsCompass = false
        mapView.showsZoomControls = false
        mapView.showsScale = false
        #endif
        return mapView
    }

    @MainActor
    private func update(_ mapView: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onRendered = onRendered
        coordinator.large = content.large
        coordinator.sync(content, on: mapView)
        coordinator.frame(mapView, framing: framing, iss: content.iss, insets: insets, follows: follows, onChange: onFramingChanged)
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, @preconcurrency MKMapViewDelegate {
        var onRendered: @MainActor (Bool) -> Void = { _ in }
        var large = false

        private var content = TrackMapContent()
        private var trackOverlays: [MKOverlay] = []
        private var footprint: MKCircle?
        private let issAnnotation = ISSAnnotation()
        private var sunAnnotation: SunAnnotation?
        private var pinAnnotations: [MKPointAnnotation] = []
        private var appliedFraming: TrackMapFraming?
        private var appliedCenter: GeoCoordinate?
        private var markerImages: [String: PlatformImage] = [:]

        // MARK: Content

        func sync(_ new: TrackMapContent, on mapView: MKMapView) {
            let old = content
            content = new

            if new.past != old.past || new.future != old.future || new.highlight != old.highlight || trackOverlays.isEmpty != (new.past + new.future + new.highlight).isEmpty {
                mapView.removeOverlays(trackOverlays)
                trackOverlays = Self.polylines(new.past, style: .past) + Self.polylines(new.future, style: .future) + Self.polylines(new.highlight, style: .highlight)
                mapView.addOverlays(trackOverlays, level: .aboveLabels)
            }

            if new.iss != old.iss || new.footprintRadius != old.footprintRadius || (footprint == nil && new.iss != nil) {
                if let footprint { mapView.removeOverlay(footprint) }
                footprint = nil
                if let iss = new.iss, new.footprintRadius > 0 {
                    let circle = MKCircle(center: iss.location, radius: new.footprintRadius * 1000)
                    circle.title = OverlayStyle.footprint.rawValue
                    mapView.addOverlay(circle, level: .aboveRoads)
                    footprint = circle
                }
            }

            if let iss = new.iss {
                issAnnotation.coordinate = iss.location
                if new.issSunlit != old.issSunlit, let view = mapView.view(for: issAnnotation) {
                    view.image = issImage(sunlit: new.issSunlit)
                }
                issAnnotation.sunlit = new.issSunlit
                if !mapView.annotations.contains(where: { $0 === issAnnotation }) {
                    mapView.addAnnotation(issAnnotation)
                }
            } else if mapView.annotations.contains(where: { $0 === issAnnotation }) {
                mapView.removeAnnotation(issAnnotation)
            }

            if new.sun != old.sun || (sunAnnotation == nil && new.sun != nil) {
                if let sun = new.sun {
                    if let sunAnnotation {
                        sunAnnotation.coordinate = sun.location
                    } else {
                        let annotation = SunAnnotation(coordinate: sun.location)
                        sunAnnotation = annotation
                        mapView.addAnnotation(annotation)
                    }
                } else if let sunAnnotation {
                    mapView.removeAnnotation(sunAnnotation)
                    self.sunAnnotation = nil
                }
            }

            if new.pins != old.pins {
                mapView.removeAnnotations(pinAnnotations)
                pinAnnotations = new.pins.map { pin in
                    let annotation = MKPointAnnotation()
                    annotation.coordinate = pin.coordinate.location
                    annotation.title = pin.title
                    return annotation
                }
                mapView.addAnnotations(pinAnnotations)
            }
        }

        private static func polylines(_ segments: [[GeoCoordinate]], style: OverlayStyle) -> [MKOverlay] {
            segments.filter { $0.count > 1 }.map { segment in
                let coordinates = segment.map(\.location)
                let polyline = MKPolyline(coordinates: coordinates, count: coordinates.count)
                polyline.title = style.rawValue
                return polyline
            }
        }

        // MARK: Framing

        func frame(_ mapView: MKMapView, framing: TrackMapFraming, iss: GeoCoordinate?, insets: EdgeInsets, follows: Bool, onChange: @escaping @MainActor () -> Void) {
            let framingChanged = framing != appliedFraming
            let issMoved = follows && iss != appliedCenter
            let needsISS: Bool
            switch framing {
            case .follow, .world: needsISS = true
            case .fit: needsISS = false
            }
            if needsISS && iss == nil { return }
            guard framingChanged || issMoved || (needsISS && appliedCenter == nil) else { return }
            guard mapView.bounds.width > 0, mapView.bounds.height > 0 else {
                // Not laid out yet: try again shortly.
                Task { @MainActor [weak mapView, weak self] in
                    try? await Task.sleep(for: .milliseconds(100))
                    guard let mapView, let self else { return }
                    self.frame(mapView, framing: framing, iss: iss, insets: insets, follows: follows, onChange: onChange)
                }
                return
            }

            let rect: MKMapRect
            switch framing {
            case let .follow(latitudeSpan, longitudeSpan):
                guard let iss else { return }
                rect = Self.rect(center: iss, latitudeSpan: latitudeSpan, longitudeSpan: longitudeSpan)
            case .world:
                guard let iss else { return }
                rect = Self.rect(center: GeoCoordinate(latitude: 10, longitude: iss.longitude), latitudeSpan: 140, longitudeSpan: 359)
            case let .fit(points):
                guard let fitted = Self.rect(fitting: points) else { return }
                rect = fitted
            }

            let animated = appliedFraming != nil && !framingChanged
            if framingChanged {
                onChange()
            }
            appliedFraming = framing
            appliedCenter = iss
            let padding = PlatformEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing)
            mapView.setVisibleMapRect(rect, edgePadding: padding, animated: animated)
            if case .world = framing, let iss {
                // A world wide rect crosses the antimeridian, and MapKit then picks its own center. A wide screen may
                // also not zoom out to the whole world. Centering again keeps the ISS in view, above the bottom bar.
                let center = CLLocationCoordinate2D(latitude: iss.latitude * 0.6 - 8, longitude: iss.longitude)
                mapView.setCenter(center, animated: false)
            }
        }

        /// A rect around `center`, `latitudeSpan` by `longitudeSpan` degrees, in map points.
        static func rect(center: GeoCoordinate, latitudeSpan: Double, longitudeSpan: Double) -> MKMapRect {
            let world = MKMapSize.world
            let top = MKMapPoint(CLLocationCoordinate2D(latitude: min(84, center.latitude + latitudeSpan / 2), longitude: center.longitude))
            let bottom = MKMapPoint(CLLocationCoordinate2D(latitude: max(-84, center.latitude - latitudeSpan / 2), longitude: center.longitude))
            let width = world.width * min(longitudeSpan, 359.9) / 360
            var x = top.x - width / 2
            if x < 0 { x += world.width }
            return MKMapRect(x: x, y: top.y, width: width, height: bottom.y - top.y)
        }

        /// A rect around `points` with a margin of a third on every side.
        static func rect(fitting points: [GeoCoordinate]) -> MKMapRect? {
            guard let first = points.first else { return nil }
            var rect = MKMapRect(origin: MKMapPoint(first.location), size: MKMapSize(width: 0, height: 0))
            for point in points.dropFirst() {
                rect = rect.union(MKMapRect(origin: MKMapPoint(point.location), size: MKMapSize(width: 0, height: 0)))
            }
            let minimum = MKMapSize.world.width / 40
            let width = max(rect.width, minimum)
            let height = max(rect.height, minimum)
            return MKMapRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
                .insetBy(dx: -width / 3, dy: -height / 3)
        }

        // MARK: MKMapViewDelegate

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            let scale: CGFloat = large ? 1.6 : 1
            if let circle = overlay as? MKCircle {
                let renderer = MKCircleRenderer(circle: circle)
                renderer.fillColor = PlatformColor(Theme.accent).withAlphaComponent(0.14)
                renderer.strokeColor = PlatformColor(Theme.accent).withAlphaComponent(0.85)
                renderer.lineWidth = 2 * scale
                return renderer
            }
            if let polyline = overlay as? MKPolyline {
                let renderer = MKPolylineRenderer(polyline: polyline)
                switch OverlayStyle(rawValue: polyline.title ?? "") ?? .future {
                case .past:
                    renderer.strokeColor = PlatformColor.white.withAlphaComponent(0.7)
                    renderer.lineWidth = 2.5 * scale
                    renderer.lineDashPattern = [NSNumber(value: Double(6 * scale)), NSNumber(value: Double(6 * scale))]
                case .future, .footprint:
                    renderer.strokeColor = PlatformColor(Theme.accent)
                    renderer.lineWidth = 3 * scale
                case .highlight:
                    renderer.strokeColor = PlatformColor(Theme.pass)
                    renderer.lineWidth = 6 * scale
                }
                renderer.lineCap = .round
                return renderer
            }
            return MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let iss = annotation as? ISSAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: "iss") ?? MKAnnotationView(annotation: iss, reuseIdentifier: "iss")
                view.annotation = iss
                view.image = issImage(sunlit: iss.sunlit)
                view.canShowCallout = false
                view.displayPriority = .required
                view.zPriority = .max
                return view
            }
            if let sun = annotation as? SunAnnotation {
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: "sun") ?? MKAnnotationView(annotation: sun, reuseIdentifier: "sun")
                view.annotation = sun
                view.image = markerImage(key: "sun") { SunMarker(size: large ? 54 : 34) }
                view.canShowCallout = false
                view.displayPriority = .required
                return view
            }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: "pin") as? MKMarkerAnnotationView
                ?? MKMarkerAnnotationView(annotation: annotation, reuseIdentifier: "pin")
            view.annotation = annotation
            view.markerTintColor = PlatformColor(Theme.pass)
            view.titleVisibility = .visible
            view.displayPriority = .required
            return view
        }

        func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) {
            onRendered(fullyRendered)
        }

        func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: any Error) {
            screenshotLog("map failed to load: \(error.localizedDescription)")
        }

        // MARK: Marker images

        private func issImage(sunlit: Bool) -> PlatformImage? {
            markerImage(key: "iss-\(sunlit)-\(large)") { ISSMarker(sunlit: sunlit, size: large ? 96 : 60) }
        }

        private func markerImage<V: View>(key: String, @ViewBuilder _ view: () -> V) -> PlatformImage? {
            if let cached = markerImages[key] { return cached }
            let renderer = ImageRenderer(content: view())
            renderer.scale = 2
            #if os(macOS)
            let image = renderer.nsImage
            #else
            let image = renderer.uiImage
            #endif
            markerImages[key] = image
            return image
        }
    }
}

#if os(macOS)
extension TrackMapView: NSViewRepresentable {
    func makeNSView(context: Context) -> MKMapView {
        makeMapView(context: context)
    }

    func updateNSView(_ mapView: MKMapView, context: Context) {
        update(mapView, context: context)
    }
}
#else
extension TrackMapView: UIViewRepresentable {
    func makeUIView(context: Context) -> MKMapView {
        makeMapView(context: context)
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        update(mapView, context: context)
    }
}
#endif

enum OverlayStyle: String {
    case past
    case future
    case highlight
    case footprint
}

final class ISSAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    var sunlit = true
    var title: String? { "ISS" }
}

final class SunAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D

    init(coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
    }
}

extension GeoCoordinate {
    var location: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// The ISS on the map: a glowing halo around a body with two solar wings. Amber in sunlight,
/// blue in Earth's shadow.
struct ISSMarker: View {
    let sunlit: Bool
    let size: CGFloat

    var body: some View {
        let tint = sunlit ? Theme.accent : Theme.eclipse
        ZStack {
            Circle()
                .fill(tint.opacity(0.28))
            Circle()
                .stroke(tint, lineWidth: size * 0.035)
                .padding(size * 0.12)
            HStack(spacing: size * 0.03) {
                wing
                RoundedRectangle(cornerRadius: size * 0.03)
                    .fill(Color.white)
                    .frame(width: size * 0.13, height: size * 0.2)
                wing
            }
            .shadow(color: .black.opacity(0.6), radius: size * 0.03)
        }
        .frame(width: size, height: size)
    }

    private var wing: some View {
        RoundedRectangle(cornerRadius: size * 0.015)
            .fill(Color(red: 0.25, green: 0.45, blue: 0.95))
            .overlay(RoundedRectangle(cornerRadius: size * 0.015).stroke(Color.white, lineWidth: size * 0.018))
            .frame(width: size * 0.2, height: size * 0.36)
    }
}

/// The point where the Sun is overhead.
struct SunMarker: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.yellow.opacity(0.25))
            Image(systemName: "sun.max.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(Color.yellow)
                .padding(size * 0.14)
        }
        .frame(width: size, height: size)
    }
}
