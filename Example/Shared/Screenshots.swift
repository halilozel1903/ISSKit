import Foundation
import SwiftUI

/// Scenes used by CI to capture the README screenshots on the Mac and an Apple TV simulator.
/// Launch with `-screenshot <scene>`; normal launches are unaffected.
///
/// Every scene shows the ISS where it really is: the position, ground track, time zone lookup
/// and element set all come from the live Where the ISS at? API at the API's pace of about one
/// request a second, on real Apple Maps imagery. If a request fails, the scene never reports
/// ready and CI fails; there is no bundled or fallback data.
enum ScreenshotScene: String, CaseIterable, Sendable {
    /// Apple TV and Mac: the map following the ISS with its footprint, track and live HUD.
    case tracker
    /// Apple TV: the whole world with three orbits of ground track.
    case groundtrack
    /// Mac: the first upcoming pass over a world city, its track and the orbital elements.
    case details

    static var current: ScreenshotScene? {
        guard var name = argument(after: "-screenshot") else { return nil }
        for prefix in ["mac-", "tv-"] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
        }
        return ScreenshotScene(rawValue: name)
    }

    /// Where to write the ready marker: `-screenshot-ready-file <path>` (the Mac script passes
    /// one), or `tmp/screenshot-ready` in the app's container (what the Apple TV script watches).
    static var readyMarkerURL: URL {
        if let path = argument(after: "-screenshot-ready-file") {
            return URL(fileURLWithPath: path)
        }
        return URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("screenshot-ready")
    }

    static func argument(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else {
            return nil
        }
        return arguments[index + 1]
    }
}

/// Writes a progress line to standard error in screenshot scenes. Unlike `print`, it is not
/// buffered, so the CI log shows how far a scene got even when the app is killed.
func screenshotLog(_ message: @autoclosure () -> String) {
    guard ScreenshotScene.current != nil else { return }
    FileHandle.standardError.write(Data(("[screenshot] " + message() + "\n").utf8))
}

/// Called once a screenshot scene is on screen, on the Mac to render the window as a fallback.
@MainActor
enum ScreenshotReadiness {
    static var onReady: (@MainActor (ScreenshotScene) -> Void)?
}

extension View {
    /// Writes the ready marker once `isReady` is true: the live data has loaded and the map has
    /// finished rendering. Nothing is written when loading fails, so CI fails instead of
    /// committing a broken capture.
    func signalsScreenshotReady(_ scene: ScreenshotScene?, when isReady: Bool) -> some View {
        task(id: isReady) {
            guard let scene, isReady, ScreenshotScene.current == scene else { return }
            // Let the overlays draw and the HUD settle.
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            screenshotLog("\(scene.rawValue) is ready")
            do {
                try scene.rawValue.write(to: ScreenshotScene.readyMarkerURL, atomically: true, encoding: .utf8)
                print("Screenshot scene \(scene.rawValue) is ready")
            } catch {
                print("Could not write the ready marker: \(error)")
            }
            await MainActor.run {
                ScreenshotReadiness.onReady?(scene)
            }
        }
    }
}
