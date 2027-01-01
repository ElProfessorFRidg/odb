import Foundation

enum Statistiques {
    static func mediane(_ v: [Double]) -> Double? {
        guard !v.isEmpty else { return nil }
        let t = v.sorted(), m = t.count / 2
        return t.count % 2 == 1 ? t[m] : (t[m - 1] + t[m]) / 2
    }

    /// Pente de Theil-Sen : la médiane des pentes entre toutes les paires, peu sensible aux valeurs isolées.
    static func pente(_ p: [(x: Double, y: Double)]) -> Double? {
        var pentes: [Double] = []
        for i in p.indices {
            for j in p.indices.dropFirst(i + 1) where p[j].x != p[i].x {
                pentes.append((p[j].y - p[i].y) / (p[j].x - p[i].x))
            }
        }
        return mediane(pentes)
    }
}
