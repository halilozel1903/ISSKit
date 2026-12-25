import SwiftUI

enum Theme {
    /// The ground track ahead and the footprint.
    static let accent = Color(red: 1.0, green: 0.71, blue: 0.28)
    /// The ISS in Earth's shadow.
    static let eclipse = Color(red: 0.49, green: 0.55, blue: 1.0)
    /// A highlighted pass.
    static let pass = Color(red: 0.29, green: 0.87, blue: 0.5)
    static let live = Color(red: 1.0, green: 0.27, blue: 0.27)
    static let background = Color(red: 0.05, green: 0.06, blue: 0.09)
    static let surface = Color(red: 0.09, green: 0.10, blue: 0.14)
    static let card = Color.white.opacity(0.06)
}
