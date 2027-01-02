import Foundation

/// Les derniers échanges avec le boîtier, à partager quand quelque chose coince.
public struct Journal: Codable, Sendable {
    public struct Ligne: Codable, Sendable { public var date: Date; public var texte: String }
    public private(set) var lignes: [Ligne] = []
    public static let max = 800

    public init() {}

    public mutating func noter(_ t: String, date: Date = Date()) {
        lignes.append(Ligne(date: date, texte: Self.masquer(t.split(whereSeparator: \.isNewline).joined(separator: " | "))))
        if lignes.count > Self.max { lignes.removeFirst(lignes.count - Self.max) }
    }

    /// Un numéro de série de véhicule fait 17 caractères. L'app n'en demande jamais, mais un boîtier bavard ne doit pas en laisser un ici.
    /// La voiture le diffuse aussi, en octets, dans quelques trames jamais demandées : un boîtier qui ignore ses filtres pourrait les rendre. Les identifiants Bluetooth sont masqués de même.
    static func masquer(_ t: String) -> String {
        t.replacingOccurrences(of: "\\b[A-HJ-NPR-Z0-9]{17}\\b", with: "[numéro masqué]", options: .regularExpression)
            .replacingOccurrences(of: "(^|[^0-9A-Fa-f] ?)(\(CommandeELM.tramesInterdites.joined(separator: "|"))) ?([0-9A-Fa-f]{2} ?)+", with: "$1$2 [masqué] ", options: .regularExpression)
            .replacingOccurrences(of: "[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}", with: "[identifiant masqué]", options: .regularExpression)
    }

    public func texte() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return lignes.map { "\(f.string(from: $0.date))  \($0.texte)" }.joined(separator: "\n")
    }
}
