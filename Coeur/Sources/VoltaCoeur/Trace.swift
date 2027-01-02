import Foundation

/// Allège un tracé pour le dessiner. Les points gardés sont de vrais points : aucun n'est déplacé ni ajouté.
public enum Trace {
    /// Les indices à garder pour que la ligne ne s'écarte jamais de plus de `ecart` mètres (Douglas et Peucker).
    public static func alleger(_ p: [Position], ecart: Double) -> [Int] {
        guard p.count > 2 else { return Array(p.indices) }
        // À l'échelle d'un trajet, un plan en mètres suffit.
        let k = cos(p[0].latitude * .pi / 180) * 111_195
        let xy = p.map { (x: ($0.longitude - p[0].longitude) * k, y: ($0.latitude - p[0].latitude) * 111_195) }
        var garde = [Bool](repeating: false, count: p.count)
        (garde[0], garde[p.count - 1]) = (true, true)
        var pile = [(0, p.count - 1)]
        while let (a, b) = pile.popLast() {
            guard b - a > 1 else { continue }
            let (dx, dy) = (xy[b].x - xy[a].x, xy[b].y - xy[a].y), l2 = dx * dx + dy * dy
            var (loin, i) = (0.0, a)
            for j in a + 1..<b {
                let (x, y) = (xy[j].x - xy[a].x, xy[j].y - xy[a].y)
                let t = l2 > 0 ? min(1, max(0, (x * dx + y * dy) / l2)) : 0
                let d = hypot(x - t * dx, y - t * dy)
                if d > loin { (loin, i) = (d, j) }
            }
            if loin > ecart { garde[i] = true; pile += [(a, i), (i, b)] }
        }
        return garde.indices.filter { garde[$0] }
    }

    /// Les morceaux reliés entre eux : un passage sans GPS les sépare.
    public static func morceaux(_ points: [PointGPS]) -> [[PointGPS]] {
        points.reduce(into: []) { r, p in
            if p.coupure || r.isEmpty { r.append([p]) } else { r[r.count - 1].append(p) }
        }
    }

    /// La forme du trajet en quelques points, pour une vignette.
    public static func vignette(_ points: [PointGPS], max: Int = 55) -> [[Position]] {
        let m = morceaux(points).map { $0.map(\.position) }.filter { $0.count > 1 }
        var ecart = 5.0
        while true {
            let r = m.map { p in alleger(p, ecart: ecart).map { p[$0] } }
            if r.map(\.count).reduce(0, +) <= Swift.max(max, 2 * m.count) { return r }
            ecart *= 1.6
        }
    }
}

extension Trajet {
    /// Tout ce qui se déduit des points enregistrés.
    public mutating func resumer(_ points: [PointGPS], _ energies: [PointEnergie]) {
        bilan = BilanTrajet(points, energies: energies)
        trace = Trace.vignette(points)
    }
}
