import Foundation

public struct GrosseBatterie: Sendable {
    public var seuils: Seuils
    public init(seuils: Seuils = Seuils()) { self.seuils = seuils }

    /// Santé calculée par la voiture : médiane des 30 derniers jours.
    public func sante(_ mesures: [Mesure], maintenant: Date = Date()) -> Double? {
        Statistiques.mediane(mesures.filter {
            $0.grandeur == .sante && $0.date <= maintenant && maintenant.timeIntervalSince($0.date) <= 30 * 86400
        }.map(\.valeur))
    }

    /// Points de santé perdus par 10 000 km, à partir de 1 000 km de données.
    public func perte(_ mesures: [Mesure]) -> Double? {
        let km = Dictionary(mesures.filter { $0.grandeur == .kilometrage && $0.releve != nil }.map { ($0.releve!, $0.valeur) },
                            uniquingKeysWith: { a, _ in a })
        // Une valeur par tranche de 100 km : assez pour la pente, et borné pour les longs historiques.
        var tranches: [Int: [(x: Double, y: Double)]] = [:]
        for m in mesures where m.grandeur == .sante {
            if let r = m.releve, let k = km[r] { tranches[Int(k / 100), default: []].append((k, m.valeur)) }
        }
        let p = tranches.values.map { t in
            (x: Statistiques.mediane(t.map(\.x))!, y: Statistiques.mediane(t.map(\.y))!)
        }.sorted { $0.x < $1.x }
        guard let a = p.first, let b = p.last, b.x - a.x >= seuils.kmMinimum, let pente = Statistiques.pente(p) else { return nil }
        return -pente * 10_000
    }

    /// Écart entre cellules en mV du dernier relevé fait presque sans courant.
    public func ecartCellules(_ mesures: [Mesure]) -> (date: Date, ecart: Double)? {
        let groupes = Dictionary(grouping: mesures.filter {
            $0.releve != nil && [.celluleMin, .celluleMax, .courantPack].contains($0.grandeur)
        }) { $0.releve! }
        return groupes.values.compactMap { g -> (date: Date, ecart: Double)? in
            func v(_ x: Grandeur) -> Mesure? { g.first { $0.grandeur == x } }
            guard let bas = v(.celluleMin), let haut = v(.celluleMax), let i = v(.courantPack),
                  abs(i.valeur) <= seuils.courantCellules else { return nil }
            return (haut.date, haut.valeur - bas.valeur)
        }.max { $0.date < $1.date }
    }
}
