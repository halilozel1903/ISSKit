import ISSKit
import SwiftUI

enum SidebarTab: String, CaseIterable, Identifiable {
    case live = "Live"
    case details = "Details"

    var id: Self { self }
}

/// The sidebar of live stats and passes, and the map.
struct MacRootView: View {
    let scene: ScreenshotScene?

    @Environment(TrackerStore.self) private var store
    @State private var tab: SidebarTab

    init(scene: ScreenshotScene?) {
        self.scene = scene
        _tab = State(initialValue: scene == .details ? .details : .live)
    }

    var body: some View {
        NavigationSplitView {
            MacSidebar(tab: $tab)
                .navigationSplitViewColumnWidth(min: 300, ideal: 330, max: 380)
        } detail: {
            ZStack(alignment: .bottomTrailing) {
                TrackMapView(
                    content: mapContent,
                    framing: framing,
                    insets: EdgeInsets(top: 30, leading: 30, bottom: tab == .details ? 150 : 70, trailing: 30),
                    follows: store.follows && tab == .live,
                    interactive: true,
                    onRendered: { fully in
                        if fully && !store.mapRendered {
                            store.mapRendered = true
                            screenshotLog("map fully rendered")
                        }
                    },
                    onFramingChanged: { store.mapRendered = false }
                )
                .ignoresSafeArea()

                if tab == .details, let tle = store.tle {
                    TLECard(tle: tle)
                        .padding(16)
                } else {
                    MapLegend()
                        .padding(14)
                }
            }
            .background(Theme.background)
            .navigationTitle("ISS Tracker")
            .navigationSubtitle(subtitle)
        }
        .task { await store.runLive() }
        .task {
            if scene == nil {
                await store.runTrackRefresh()
            } else {
                await store.loadTrack()
            }
        }
        .task { await store.loadTLE() }
        .onChange(of: store.passes) { _, passes in
            // The details scene opens on the first upcoming pass.
            if scene == .details, store.selectedPassID == nil {
                store.selectedPassID = passes.first?.id
            }
        }
        .task(id: store.hasLiveData) {
            guard scene != nil, store.hasLiveData else { return }
            try? await Task.sleep(for: .seconds(45))
            if !Task.isCancelled && !store.mapRendered {
                store.mapWaitExpired = true
                screenshotLog("map did not report a full render in 45 s; capturing what is drawn")
            }
        }
        .signalsScreenshotReady(scene, when: isScreenshotReady)
        .onChange(of: store.readinessSummary) { _, summary in
            screenshotLog(summary)
        }
    }

    private var isScreenshotReady: Bool {
        guard store.hasLiveData, store.mapIsReady else { return false }
        switch scene {
        case .details:
            return store.tlePhase == .loaded && (store.passes.isEmpty || store.selectedPass != nil)
        default:
            return true
        }
    }

    private var subtitle: String {
        guard let position = store.position else { return "Connecting to wheretheiss.at" }
        return "\(Format.latitude(position.latitude)), \(Format.longitude(position.longitude)) · \(Format.clock(position.timestamp, zone: nil)) UTC"
    }

    private var framing: TrackMapFraming {
        if tab == .details, let pass = store.selectedPass {
            return .fit(pass.positions.map(\.coordinate) + [pass.observer.coordinate])
        }
        return .follow(latitudeSpan: 64, longitudeSpan: 100)
    }

    private var mapContent: TrackMapContent {
        let window = store.trackWindow(past: 45 * 60, future: 90 * 60)
        let position = store.position
        var content = TrackMapContent(
            iss: position?.coordinate,
            issSunlit: position?.isSunlit ?? true,
            footprintRadius: position?.footprintRadiusKilometers ?? 0,
            past: GroundTrack.segments(of: window.past),
            future: GroundTrack.segments(of: window.future),
            sun: position?.solarCoordinate
        )
        if let pass = store.selectedPass {
            content.highlight = GroundTrack.segments(of: pass.positions)
            content.pins = [MapPin(id: pass.observer.id, title: pass.observer.name, coordinate: pass.observer.coordinate)]
            if tab == .details, let track = store.track {
                // Show the whole stretch of track leading into the pass.
                let lead = track.positions.filter { $0.timestamp >= pass.start.addingTimeInterval(-15 * 60) && $0.timestamp <= pass.end.addingTimeInterval(10 * 60) }
                content.future = GroundTrack.segments(of: lead)
            }
        }
        return content
    }
}

struct MapLegend: View {
    var body: some View {
        HStack(spacing: 18) {
            item(Capsule().stroke(Color.white.opacity(0.75), style: StrokeStyle(lineWidth: 2.5, dash: [4, 4])).frame(width: 28, height: 3), "Past 45 min")
            item(Capsule().fill(Theme.accent).frame(width: 28, height: 3), "Next 90 min")
            item(Circle().stroke(Theme.accent, lineWidth: 2).background(Circle().fill(Theme.accent.opacity(0.2))).frame(width: 14, height: 14), "Footprint")
            item(Image(systemName: "sun.max.fill").foregroundStyle(.yellow), "Sun overhead")
            Divider().frame(height: 14)
            Text("wheretheiss.at")
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
    }

    private func item<V: View>(_ mark: V, _ label: String) -> some View {
        HStack(spacing: 6) {
            mark
            Text(label)
        }
    }
}

/// The current two-line element set under the map in the Details tab.
struct TLECard: View {
    let tle: TLE

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Two-line elements · \(tle.header)", systemImage: "list.bullet.rectangle")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if let epoch = tle.elements?.epoch {
                    Text("Epoch \(Format.utcDateTime(epoch))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Image(systemName: tle.isChecksumValid ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(tle.isChecksumValid ? Theme.pass : .orange)
                    .help(tle.isChecksumValid ? "Checksums valid" : "Checksum mismatch")
            }
            Text(tle.line1 + "\n" + tle.line2)
                .font(.system(size: 11.5, design: .monospaced))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .textSelection(.enabled)
        }
        .padding(12)
        .frame(maxWidth: 560)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
