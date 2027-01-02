import Foundation

/// Écarte les points faux. Il ne corrige ni ne déplace jamais un point : il le garde ou il le jette.
public struct FiltreGPS: Codable, Sendable {
    public static let precisionMax = 50.0
    /// Au-delà, le GPS s'est tu : le segment n'est pas compté.
    public static let trou: TimeInterval = 10
    /// 250 km/h. Aucun véhicule utile ici ne va plus vite, sauf un TGV, écarté ensuite.
    static let vitesseMax = 70.0

    private var dernier: PointGPS?
    private var suspects: [PointGPS] = []
    public private(set) var ecartes = 0

    public init(depuis p: PointGPS? = nil) { dernier = p }

    public mutating func garder(_ recu: PointGPS) -> PointGPS? {
        var p = recu
        if let v = p.vitesse, v < 0 || v > 90 { p.vitesse = nil }
        guard p.precision >= 0, p.precision <= Self.precisionMax, abs(p.position.latitude) <= 90, abs(p.position.longitude) <= 180,
              p.position.latitude.isFinite, p.position.longitude.isFinite else { ecartes += 1; return nil }
        guard let d = dernier else { dernier = p; return p }
        let t = p.date.timeIntervalSince(d.date)
        // Répété, en retard, ou deux fois dans la même demi-seconde.
        guard t >= 0.5 else { ecartes += 1; return nil }
        if Self.possible(d, p) {
            suspects = []
            p.coupure = p.coupure || (t > Self.trou && d.distance(p) > 60)
            dernier = p
            return p
        }
        // Trois points de suite d'accord entre eux : c'est le dernier point gardé qui était faux.
        if let s = suspects.last, !Self.possible(s, p) { suspects = [] }
        suspects.append(p)
        guard suspects.count >= 3 else { ecartes += 1; return nil }
        suspects = []
        p.coupure = true
        dernier = p
        return p
    }

    /// Le saut entre deux points est-il compatible avec la vitesse lue ?
    static func possible(_ a: PointGPS, _ b: PointGPS) -> Bool {
        let t = b.date.timeIntervalSince(a.date), flou = a.precision + b.precision
        guard t > 0 else { return false }
        guard t <= trou, let va = a.vitesse, let vb = b.vitesse else { return a.distance(b) <= vitesseMax * t + flou }
        return a.distance(b) <= min(vitesseMax, max(va, vb) * 1.5 + 10) * t + flou
    }
}
