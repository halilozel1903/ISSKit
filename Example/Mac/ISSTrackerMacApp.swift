import ISSKit
import SwiftUI

/// ISS Tracker for the Mac: the International Space Station live on Apple Maps with its
/// footprint and ground track, a sidebar of live stats, and the next passes over world cities.
@main
struct ISSTrackerMacApp: App {
    @State private var store = TrackerStore(plan: .mac, observers: Cities.all, follows: ScreenshotScene.current == nil)
    private let scene = ScreenshotScene.current

    var body: some Scene {
        WindowGroup("ISS Tracker") {
            MacRootView(scene: scene)
                .environment(store)
                .frame(minWidth: 900, minHeight: 620)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .background {
                    if let scene {
                        ScreenshotWindow(scene: scene)
                    }
                }
        }
        .defaultSize(width: 1440, height: 900)
    }
}
