import ISSKit
import SwiftUI

/// Live stats and the next passes (Live), or the selected pass and the orbit (Details).
struct MacSidebar: View {
    @Binding var tab: SidebarTab
    @Environment(TrackerStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch tab {
                case .live:
                    LiveSection()
                    PassList(limit: 8) { pass in
                        store.selectedPassID = pass.id
                        tab = .details
                    }
                case .details:
                    PassDetail()
                    OrbitSection()
                    PassList(limit: 5, title: "Other passes") { pass in
                        store.selectedPassID = pass.id
                    }
                }
            }
            .padding(14)
        }
        // An opaque sidebar: a translucent one can be captured as a blank white panel on CI.
        .scrollContentBackground(.hidden)
        .background(Theme.surface)
        .safeAreaInset(edge: .top) {
            Picker("View", selection: $tab) {
                ForEach(SidebarTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.surface)
        }
        .safeAreaInset(edge: .bottom) {
            Label("Data from wheretheiss.at, about 1 request/s", systemImage: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Theme.surface)
        }
    }
}

struct Card<Content: View>: View {
    let title: String
    var trailing: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct LiveSection: View {
    @Environment(TrackerStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Text("ISS")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                VStack(alignment: .leading, spacing: 1) {
                    Text("International Space Station")
                        .font(.system(size: 12, weight: .semibold))
                    HStack(spacing: 5) {
                        Circle().fill(Theme.live).frame(width: 7, height: 7)
                        Text(store.position.map { "Live · \(Format.clock($0.timestamp, zone: nil)) UTC" } ?? "Connecting…")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let position = store.position {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        StatTile(symbol: "location.north.fill", label: "Latitude", value: Format.latitude(position.latitude))
                        StatTile(symbol: "location.fill", label: "Longitude", value: Format.longitude(position.longitude))
                    }
                    GridRow {
                        StatTile(symbol: "arrow.up.to.line", label: "Altitude", value: Format.altitude(position))
                        StatTile(symbol: "speedometer", label: "Speed", value: Format.speed(position), detail: Format.speedPerSecond(position))
                    }
                    GridRow {
                        StatTile(
                            symbol: Format.sunlightSymbol(position.visibility),
                            label: "Sunlight",
                            value: Format.sunlight(position.visibility),
                            detail: Format.sunlightDetail(position.visibility),
                            tint: position.isSunlit ? Theme.accent : Theme.eclipse
                        )
                        StatTile(symbol: "circle.dashed", label: "Footprint", value: Format.footprint(position))
                    }
                }
            } else if case let .failed(message) = store.livePhase {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption)
            } else {
                ProgressView()
                    .controlSize(.small)
            }

            Card(title: "Below the ISS") {
                BelowView(showsTitle: false)
            }
        }
    }
}

struct StatTile: View {
    let symbol: String
    let label: String
    let value: String
    var detail: String?
    var tint: Color = Theme.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(label.uppercased(), systemImage: symbol)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let detail {
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// The next passes over the example's world cities, at least 10° above the horizon.
struct PassList: View {
    let limit: Int
    var title = "Next passes"
    let select: (Pass) -> Void
    @Environment(TrackerStore.self) private var store

    init(limit: Int, title: String = "Next passes", select: @escaping (Pass) -> Void) {
        self.limit = limit
        self.title = title
        self.select = select
    }

    var body: some View {
        Card(title: title, trailing: "\(Cities.all.count) cities · 6 h · ≥ 10°") {
            switch store.trackPhase {
            case .idle, .loading:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading 6 hours of track…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption)
            case .loaded:
                let passes = store.passes.filter { $0.id != store.selectedPassID || title == "Next passes" }.prefix(limit)
                if passes.isEmpty {
                    Text("No passes over these cities in the next 6 hours.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 2) {
                        ForEach(Array(passes)) { pass in
                            Button {
                                select(pass)
                            } label: {
                                PassRow(pass: pass, isSelected: pass.id == store.selectedPassID)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}

struct PassRow: View {
    let pass: Pass
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(pass.observer.countryCode.flatMap(CoordinateInfo.flag(forCountryCode:)) ?? "🌐")
                .font(.system(size: 18))
            VStack(alignment: .leading, spacing: 1) {
                Text(pass.observer.name)
                    .font(.system(size: 12.5, weight: .semibold))
                Text("\(Format.dayAndTime(pass.start, zone: pass.observer.timeZone)) local · \(Format.minutes(pass.duration))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 4)
            if pass.isNakedEyeVisible {
                Image(systemName: "eye.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.pass)
                    .help("Visible to the naked eye: the ISS is sunlit and the sky is dark")
            }
            Text(Format.degrees(pass.maxElevation))
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(pass.maxElevation >= 45 ? Theme.pass : .primary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(isSelected ? Theme.pass.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .contentShape(Rectangle())
    }
}

/// The selected pass: when, how high, from where to where, and whether it can be seen.
struct PassDetail: View {
    @Environment(TrackerStore.self) private var store

    var body: some View {
        if let pass = store.selectedPass {
            let zone = pass.observer.timeZone
            Card(title: "Selected pass", trailing: "Starts in \(Format.minutes(pass.start.timeIntervalSinceNow))") {
                HStack(spacing: 10) {
                    Text(pass.observer.countryCode.flatMap(CoordinateInfo.flag(forCountryCode:)) ?? "🌐")
                        .font(.system(size: 30))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pass.observer.name)
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        Text(Format.countryName(pass.observer.countryCode) ?? "")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        StatTile(symbol: "clock", label: "Local time", value: "\(Format.clock(pass.start, zone: zone, seconds: false))–\(Format.clock(pass.end, zone: zone, seconds: false))", detail: zone.map { $0.identifier })
                        StatTile(symbol: "timer", label: "Duration", value: Format.minutes(pass.duration), detail: "above 10°")
                    }
                    GridRow {
                        StatTile(symbol: "angle", label: "Max elevation", value: Format.degrees(pass.maxElevation), detail: "toward \(LookAngle.compassDirection(pass.peakAzimuth))", tint: Theme.pass)
                        StatTile(symbol: "arrow.triangle.turn.up.right.diamond", label: "Path", value: pass.directionDescription, detail: "rise → set")
                    }
                }
                Label(visibilityText(pass), systemImage: pass.isNakedEyeVisible ? "eye.fill" : "eye.slash")
                    .font(.system(size: 11.5))
                    .foregroundStyle(pass.isNakedEyeVisible ? Theme.pass : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Card(title: "Selected pass") {
                Text(store.trackPhase == .loaded ? "Pick a pass in the Live tab." : "Finding passes…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func visibilityText(_ pass: Pass) -> String {
        let sun = pass.sunElevationAtPeak.map { "the Sun is \(Format.degrees($0)) at \(pass.observer.name)" } ?? "the Sun's position is unknown"
        if pass.isNakedEyeVisible {
            return "Visible to the naked eye: the ISS is sunlit and \(sun)."
        }
        return pass.isSunlitAtPeak
            ? "Not visible to the naked eye: \(sun), the sky is too bright."
            : "Not visible to the naked eye: the ISS is in Earth's shadow."
    }
}

/// Orbital elements from the current TLE.
struct OrbitSection: View {
    @Environment(TrackerStore.self) private var store

    var body: some View {
        Card(title: "Orbit", trailing: store.tle?.header) {
            switch store.tlePhase {
            case .idle, .loading:
                ProgressView().controlSize(.small)
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption)
            case .loaded:
                if let elements = store.tle?.elements {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                        GridRow {
                            StatTile(symbol: "rotate.3d", label: "Inclination", value: String(format: "%.2f°", elements.inclination))
                            StatTile(symbol: "arrow.clockwise", label: "Period", value: String(format: "%.1f min", elements.period / 60), detail: String(format: "%.2f orbits/day", elements.meanMotion))
                        }
                        GridRow {
                            StatTile(symbol: "arrow.down.to.line", label: "Perigee", value: "\(Format.whole(elements.perigeeAltitude)) km")
                            StatTile(symbol: "arrow.up.to.line", label: "Apogee", value: "\(Format.whole(elements.apogeeAltitude)) km")
                        }
                    }
                    if let revolutions = elements.revolutionNumber {
                        Text("Orbit \(Format.whole(Double(revolutions))) at the epoch, \(Format.utcDateTime(elements.epoch))")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("The element set could not be read.")
                        .font(.caption)
                }
            }
        }
    }
}
