import ISSKit
import SwiftUI

/// ISS Tracker for Apple TV: a full-screen Apple Maps view following the International Space
/// Station live, with its footprint, ground track and a HUD. Press Play/Pause to switch between
/// the tracker and the world ground track.
@main
struct ISSTrackerTVApp: App {
    @State private var store = TrackerStore(plan: .television, observers: [], follows: ScreenshotScene.current == nil)

    var body: some Scene {
        WindowGroup {
            TVTrackerView(scene: ScreenshotScene.current)
                .environment(store)
                .preferredColorScheme(.dark)
        }
    }
}

enum TVMode {
    case tracker
    case groundTrack
}

struct TVTrackerView: View {
    let scene: ScreenshotScene?

    @Environment(TrackerStore.self) private var store
    @State private var mode: TVMode

    init(scene: ScreenshotScene?) {
        self.scene = scene
        _mode = State(initialValue: scene == .groundtrack ? .groundTrack : .tracker)
    }

    var body: some View {
        ZStack {
            Theme.background
            TrackMapView(
                content: mapContent,
                framing: mode == .tracker ? .follow(latitudeSpan: 62, longitudeSpan: 95) : .world,
                insets: mode == .tracker ? EdgeInsets(top: 60, leading: 640, bottom: 60, trailing: 60) : EdgeInsets(top: 40, leading: 40, bottom: 250, trailing: 40),
                follows: store.follows,
                onRendered: { fully in
                    if fully && !store.mapRendered {
                        store.mapRendered = true
                        screenshotLog("map fully rendered")
                    }
                },
                onFramingChanged: { store.mapRendered = false }
            )
            .ignoresSafeArea()

            switch mode {
            case .tracker:
                HStack(alignment: .top) {
                    TVHUD()
                        .frame(width: 560)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Spacer()
                        TVLegend(pastLabel: "Past 45 min", futureLabel: "Next 90 min")
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 50)
            case .groundTrack:
                VStack {
                    HStack {
                        TVTitle(subtitle: "Ground track · one orbit back, two ahead")
                        Spacer()
                        TVLegend(pastLabel: "Past 95 min", futureLabel: "Next 3 h 10 min")
                    }
                    Spacer()
                    TVGroundTrackBar()
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 50)
            }

            if let failure {
                TVFailure(message: failure)
            }
        }
        .focusable()
        .onPlayPauseCommand {
            mode = mode == .tracker ? .groundTrack : .tracker
        }
        .task { await store.runLive() }
        .task {
            if scene == nil {
                await store.runTrackRefresh()
            } else {
                await store.loadTrack()
            }
        }
        .task(id: store.hasLiveData) {
            // Some tiles may never report a full render; go ahead after 45 seconds.
            guard scene != nil, store.hasLiveData else { return }
            try? await Task.sleep(for: .seconds(45))
            if !Task.isCancelled && !store.mapRendered {
                store.mapWaitExpired = true
                screenshotLog("map did not report a full render in 45 s; capturing what is drawn")
            }
        }
        .signalsScreenshotReady(scene, when: store.hasLiveData && store.mapIsReady)
        .onChange(of: store.readinessSummary) { _, summary in
            screenshotLog(summary)
        }
    }

    private var mapContent: TrackMapContent {
        let window = mode == .tracker
            ? store.trackWindow(past: 45 * 60, future: 90 * 60)
            : store.trackWindow(past: 95 * 60, future: 190 * 60)
        let position = store.position
        return TrackMapContent(
            iss: position?.coordinate,
            issSunlit: position?.isSunlit ?? true,
            footprintRadius: position?.footprintRadiusKilometers ?? 0,
            past: GroundTrack.segments(of: window.past),
            future: GroundTrack.segments(of: window.future),
            sun: mode == .groundTrack ? position?.solarCoordinate : nil,
            large: true
        )
    }

    private var failure: String? {
        if case let .failed(message) = store.livePhase { return message }
        if case let .failed(message) = store.trackPhase { return message }
        return nil
    }
}

// MARK: - HUD

struct TVTitle: View {
    let subtitle: String
    @Environment(TrackerStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 14) {
                Text("ISS")
                    .font(.system(size: 64, weight: .heavy, design: .rounded))
                LiveBadge(date: store.position?.timestamp)
            }
            Text(subtitle)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
}

struct LiveBadge: View {
    let date: Date?

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Theme.live)
                .frame(width: 14, height: 14)
            Text(date.map { "LIVE · \(Format.clock($0, zone: nil)) UTC" } ?? "CONNECTING")
                .font(.system(size: 22, weight: .bold, design: .monospaced))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Theme.live.opacity(0.18), in: Capsule())
    }
}

/// The panel on the left of the tracker: altitude, speed, sunlight, position, and the country
/// and time zone below.
struct TVHUD: View {
    @Environment(TrackerStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    Text("ISS")
                        .font(.system(size: 64, weight: .heavy, design: .rounded))
                    LiveBadge(date: store.position?.timestamp)
                }
                Text("International Space Station · NORAD \(String(ISSClient.issID))")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            if let position = store.position {
                TVStat(symbol: "arrow.up.to.line", label: "Altitude", value: Format.altitude(position), detail: nil)
                TVStat(symbol: "speedometer", label: "Speed", value: Format.speed(position), detail: Format.speedPerSecond(position))
                TVStat(
                    symbol: Format.sunlightSymbol(position.visibility),
                    label: "Sunlight",
                    value: Format.sunlight(position.visibility),
                    detail: Format.sunlightDetail(position.visibility),
                    tint: position.isSunlit ? Theme.accent : Theme.eclipse
                )
                TVStat(symbol: "location.fill", label: "Position", value: "\(Format.latitude(position.latitude))  \(Format.longitude(position.longitude))", detail: nil)
            } else {
                ProgressView()
            }

            Divider()

            BelowView(large: true)
        }
        .padding(36)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
    }
}

struct TVStat: View {
    let symbol: String
    let label: String
    let value: String
    let detail: String?
    var tint: Color = Theme.accent

    var body: some View {
        HStack(alignment: .center, spacing: 22) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(label.uppercased())
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let detail {
                    Text(detail)
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct TVLegend: View {
    let pastLabel: String
    let futureLabel: String

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            HStack(spacing: 28) {
                legend(color: .white.opacity(0.75), dashed: true, label: pastLabel)
                legend(color: Theme.accent, dashed: false, label: futureLabel)
                HStack(spacing: 10) {
                    Circle()
                        .stroke(Theme.accent, lineWidth: 3)
                        .background(Circle().fill(Theme.accent.opacity(0.2)))
                        .frame(width: 22, height: 22)
                    Text("Footprint")
                }
            }
            .font(.system(size: 22, weight: .medium))
            Text("Data: wheretheiss.at · Map: Apple Maps")
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func legend(color: Color, dashed: Bool, label: String) -> some View {
        HStack(spacing: 10) {
            Capsule()
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: dashed ? [6, 6] : []))
                .frame(width: 44, height: 4)
            Text(label)
        }
    }
}

/// The bar under the world ground track.
struct TVGroundTrackBar: View {
    @Environment(TrackerStore.self) private var store

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            if let position = store.position {
                Group {
                    TVStat(symbol: "arrow.up.to.line", label: "Altitude", value: Format.altitude(position), detail: nil)
                    TVStat(symbol: "speedometer", label: "Speed", value: Format.speed(position), detail: Format.speedPerSecond(position))
                    TVStat(
                        symbol: Format.sunlightSymbol(position.visibility),
                        label: "Sunlight",
                        value: Format.sunlight(position.visibility),
                        detail: Format.sunlightDetail(position.visibility),
                        tint: position.isSunlit ? Theme.accent : Theme.eclipse
                    )
                    if let sun = position.solarCoordinate {
                        TVStat(symbol: "sun.max.fill", label: "Sun overhead", value: Format.latitude(sun.latitude), detail: Format.longitude(sun.longitude), tint: .yellow)
                    }
                }
                // Every value keeps its full width; the place on the right takes what is left.
                .fixedSize(horizontal: true, vertical: false)
            }
            Spacer(minLength: 0)
            BelowView(large: true)
                .frame(maxWidth: 400, alignment: .leading)
        }
        .padding(.horizontal, 36)
        .padding(.vertical, 26)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
    }
}

struct TVFailure: View {
    let message: String

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "antenna.radiowaves.left.and.right.slash")
                .font(.system(size: 70))
            Text("Can't reach Where the ISS at?")
                .font(.title2.bold())
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
        }
        .padding(50)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
    }
}
