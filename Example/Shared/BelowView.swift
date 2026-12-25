import ISSKit
import SwiftUI

/// The country (with its flag) or the sea below the ISS, with the time zone and local time.
struct BelowView: View {
    var large = false
    /// Off where the container already has the title.
    var showsTitle = true
    @Environment(TrackerStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 12 : 6) {
            if showsTitle {
                Text("BELOW THE ISS")
                    .font(.system(size: large ? 18 : 10, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            switch store.below {
            case .unknown:
                ProgressView()
            case let .failed(message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: large ? 22 : 12))
                    .foregroundStyle(.secondary)
            case let .country(info):
                place(flag: info.flag ?? "🌐", name: Format.countryName(info.countryCode) ?? info.countryCode ?? "Unknown", info: info)
            case let .water(info):
                place(flag: "🌊", name: "Open water", info: info)
            }
        }
    }

    private func place(flag: String, name: String, info: CoordinateInfo?) -> some View {
        VStack(alignment: .leading, spacing: large ? 8 : 4) {
            HStack(spacing: large ? 16 : 8) {
                Text(flag)
                    .font(.system(size: large ? 52 : 26))
                Text(name)
                    .font(.system(size: large ? 38 : 17, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            if let info, let zone = info.timeZone {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(info.timeZoneID ?? Format.offset(of: zone))
                            .font(.system(size: large ? 24 : 12, weight: .semibold))
                        Text("\(Format.clock(context.date, zone: zone, seconds: false)) local · \(Format.offset(of: zone, at: context.date))")
                            .font(.system(size: large ? 22 : 11))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            } else {
                Text("No time zone here")
                    .font(.system(size: large ? 22 : 11))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
