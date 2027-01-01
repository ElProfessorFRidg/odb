import Foundation

/// Écart entre un multimètre et le boîtier, ajouté aux tensions 12 V lues ensuite. La valeur brute reste intacte.
public struct Etalonnage: Codable, Equatable, Sendable {
    public var decalage: Double
    public var date: Date

    /// `nil` au-delà d'un volt : c'est une erreur de mesure, pas un étalonnage.
    public init?(multimetre: Double, boitier: Double, date: Date = Date()) {
        let d = ((multimetre - boitier) * 100).rounded() / 100
        guard abs(d) <= 1 else { return nil }
        (decalage, self.date) = (d, date)
    }

    public func appliquer(_ m: Mesure) -> Mesure {
        guard m.grandeur == .tension12V, m.source != .manuel, m.source != .csv else { return m }
        var n = m
        n.valeur = ((m.valeur + decalage) * 1000).rounded() / 1000
        return n
    }
}
