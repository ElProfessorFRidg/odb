import SwiftUI
import UIKit
import VoltaCoeur

// Ce que l'app et son extension ont en commun.

/// Espacements, rayons et tailles de blocs : la suite de Fibonacci.
enum F {
    static let xxs: CGFloat = 5
    static let xs: CGFloat = 8
    static let s: CGFloat = 13
    static let m: CGFloat = 21
    static let l: CGFloat = 34
    static let xl: CGFloat = 55
    static let xxl: CGFloat = 89
    static let graphe: CGFloat = 233
}

extension Color {
    init(_ t: Teinte) {
        self.init(uiColor: UIColor { c in
            let h = c.userInterfaceStyle == .dark ? t.sombre : t.clair
            return UIColor(red: CGFloat(h >> 16 & 0xFF) / 255, green: CGFloat(h >> 8 & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        })
    }

    /// Une couleur qui ne dépend pas du thème.
    init(_ h: UInt32) { self.init(red: Double(h >> 16 & 0xFF) / 255, green: Double(h >> 8 & 0xFF) / 255, blue: Double(h & 0xFF) / 255) }
}

extension Font {
    /// Titres et nombres : larges et très gras, à chiffres de largeur fixe.
    static func large(_ s: Font.TextStyle) -> Font { .system(s, weight: .heavy).width(.expanded).monospacedDigit() }
    static func large(_ taille: CGFloat) -> Font { .system(size: taille, weight: .heavy).width(.expanded).monospacedDigit() }
}

/// Un nombre large et gras, suivi de son unité plus petite.
struct Valeur: View {
    let texte: String
    var police = Font.large(.title3)
    var unite = Font.large(.footnote)
    var douce = Color(Palette.texteDoux)

    var body: some View {
        let (n, u) = Self.couper(texte)
        Text("\(Text(n).font(police))\(Text(u.isEmpty ? "" : "\u{00A0}" + u).font(unite).foregroundStyle(douce))")
            .lineLimit(1).minimumScaleFactor(0.55)
    }

    /// « 93,1 % » donne « 93,1 » et « % », « – km/h » donne « – » et « km/h ». « À surveiller » reste entier.
    static func couper(_ t: String) -> (String, String) {
        guard let i = t.lastIndex(where: { $0 == " " || $0 == "\u{00A0}" }), t[..<i].contains(where: \.isNumber) || t[..<i] == "–", !t[i...].contains(where: \.isNumber) else { return (t, "") }
        return (String(t[..<i]), String(t[t.index(after: i)...]))
    }
}
