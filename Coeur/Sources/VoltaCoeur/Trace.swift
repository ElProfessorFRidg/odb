import Foundation

/// Allège un tracé pour le dessiner. Les points gardés sont de vrais points : aucun n'est déplacé ni ajouté.
public enum Trace {
    /// Les indices à garder pour que la ligne ne s'écarte jamais de plus de `ecart` mètres (Douglas et Peucker).
    public static func alleger(_ p: [Position], ecart: Double) -> [Int] {
        guard let a = p.first else { return [] }
        // À l'échelle d'un trajet, un plan en mètres suffit.
        let k = cos(a.latitude * .pi / 180) * 111_195
        return alleger(p.map { (x: ($0.longitude - a.longitude) * k, y: ($0.latitude - a.latitude) * 111_195) }, ecart: ecart)
    }

    static func alleger(_ xy: [(x: Double, y: Double)], ecart: Double) -> [Int] {
        guard xy.count > 2 else { return Array(xy.indices) }
        var garde = [Bool](repeating: false, count: xy.count)
        (garde[0], garde[xy.count - 1]) = (true, true)
        var pile = [(0, xy.count - 1)]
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

/// Cinq allures, de la zone 30 à l'autoroute. Une seule teinte, de plus en plus vive.
public enum Allure: Int, CaseIterable, Sendable {
    case zone30, ville, route, voieRapide, autoroute

    /// En km/h, la vitesse où commence la suivante.
    public var limite: Double { [30, 50, 80, 110, .infinity][rawValue] }

    public init(_ v: Double) { self = Self.allCases.first { v * 3.6 < $0.limite } ?? .autoroute }

    /// Sur fond sombre la vitesse éclaircit, sur fond clair elle fonce.
    public var encre: Teinte {
        switch self {
        case .zone30: Teinte(0xF0A063, 0xB04A00)
        case .ville: Teinte(0xDB6F1E, 0xE06A12)
        case .route: Teinte(0xB04A00, 0xFF9440)
        case .voieRapide: Teinte(0x7A3000, 0xFFBE8A)
        case .autoroute: Teinte(0x471A00, 0xFFE8D6)
        }
    }
}

public struct Troncon: Sendable {
    public var allure: Allure
    public var positions: [Position]
}

extension Trace {
    /// Le tracé coupé à chaque changement d'allure. Une allure tenue moins de trois points ne compte pas : la carte ne scintille pas.
    public static func troncons(_ points: [PointGPS], ecart: Double = 3) -> [Troncon] {
        morceaux(points).filter { $0.count > 1 }.flatMap { m -> [Troncon] in
            var allures = m.map { Allure($0.vitesse ?? 0) }
            var i = 0
            while i < allures.count {
                var j = i
                while j < allures.count, allures[j] == allures[i] { j += 1 }
                if i > 0, j - i < 3 { for k in i..<j { allures[k] = allures[i - 1] } }
                i = j
            }
            var r: [Troncon] = []
            var debut = 0
            for k in 1...m.count where k == m.count || allures[k] != allures[debut] {
                // Le premier point du suivant ferme celui-ci : la ligne reste continue.
                let p = m[debut...min(k, m.count - 1)].map(\.position)
                if p.count > 1 { r.append(Troncon(allure: allures[debut], positions: alleger(p, ecart: ecart).map { p[$0] })) }
                debut = k
            }
            return r
        }
    }

    /// La courbe de vitesse en moins de points, sommets et creux compris.
    public static func courbe(_ points: [PointGPS], max: Int = 377) -> [[PointGPS]] {
        guard let a = points.first?.date, let b = points.last?.date, b > a else { return [] }
        let m = morceaux(points).map { $0.filter { $0.vitesse != nil } }.filter { !$0.isEmpty }
        let duree = b.timeIntervalSince(a)
        var ecart = 0.5
        while true {
            let r = m.map { s in alleger(s.map { (x: $0.date.timeIntervalSince(a) / duree * 300, y: $0.vitesse! * 3.6) }, ecart: ecart).map { s[$0] } }
            if r.map(\.count).reduce(0, +) <= Swift.max(max, 2 * m.count) { return r }
            ecart *= 1.5
        }
    }
}

extension Trace {
    public enum Coin: CaseIterable, Sendable { case hautDroite, hautGauche, basDroite }

    /// Le coin de la carte où un bouton ne cache pas le tracé. Le bas à gauche est pris par le nom de Plans.
    public static func coinLibre(_ p: [Position], largeur: Double = 366, hauteur: Double = 267, marge: Double = 1.34) -> Coin {
        guard let s = p.map(\.latitude).min(), let n = p.map(\.latitude).max(), let o = p.map(\.longitude).min(), let e = p.map(\.longitude).max() else { return .hautDroite }
        let k = cos((s + n) / 2 * .pi / 180)
        let echelle = min(largeur / max((e - o) * k * marge, 1e-9), hauteur / max((n - s) * marge, 1e-9))
        func proche(_ c: Coin) -> Double {
            let x = (c == .hautGauche ? -1 : 1) * (largeur / 2 - 36), y = (c == .basDroite ? -1 : 1) * (hauteur / 2 - 36)
            return p.map { hypot(($0.longitude - (o + e) / 2) * k * echelle - x, ($0.latitude - (s + n) / 2) * echelle - y) }.min()!
        }
        return Coin.allCases.first { proche($0) > 60 } ?? Coin.allCases.max { proche($0) < proche($1) }!
    }
}

extension Trajet {
    /// Tout ce qui se déduit des points enregistrés.
    public mutating func resumer(_ points: [PointGPS], _ energies: [PointEnergie]) {
        bilan = BilanTrajet(points, energies: energies)
        trace = Trace.vignette(points)
    }
}
