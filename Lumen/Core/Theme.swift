import SwiftUI

/// Ruhige, dunkle Oberfläche: nachtblauer Grund, warmes Weiß für Text,
/// ein einziger bernsteinfarbener Akzent für Fokus, Fortschritt und die Hauptaktion.
enum Theme {
    static let background = Color(red: 0.063, green: 0.082, blue: 0.122) // #10151F
    static let surface    = Color(red: 0.102, green: 0.133, blue: 0.188) // #1A2230
    static let text       = Color(red: 0.925, green: 0.914, blue: 0.886) // #ECE9E2
    static let muted      = Color(red: 0.557, green: 0.592, blue: 0.651) // #8E97A6
    static let accent     = Color(red: 0.910, green: 0.722, blue: 0.427) // #E8B86D

    /// Überschriften in einer Serifenschrift, alles andere in der Systemschrift.
    static func title(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .serif)
    }
}

extension View {
    func screenBackground() -> some View {
        background { Theme.background.ignoresSafeArea() }
    }
}
