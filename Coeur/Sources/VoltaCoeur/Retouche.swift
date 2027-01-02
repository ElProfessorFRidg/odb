import Foundation

/// Un trajet avec tout ce qui a été enregistré.
public struct TrajetComplet: Codable, Hashable, Sendable {
    public var trajet: Trajet
    public var points: [PointGPS]
    public var energies: [PointEnergie]

    public init(_ trajet: Trajet, _ points: [PointGPS], _ energies: [PointEnergie] = []) { (self.trajet, self.points, self.energies) = (trajet, points, energies) }

    /// Un seul trajet à partir de deux. Ce qui sépare leurs points reste vide : aucune route n'est inventée entre les deux.
    public func fusionner(_ autre: TrajetComplet) -> TrajetComplet {
        let (a, b) = trajet.debut <= autre.trajet.debut ? (self, autre) : (autre, self)
        var suite = b.points.filter { p in a.points.last.map { p.date > $0.date } ?? true }
        if let p = a.points.last, let q = suite.first, p.distance(q) > 60 { suite[0].coupure = true }
        let verdict: Trajet.Verdict = a.trajet.verdict == .confirme && b.trajet.verdict == .confirme ? .confirme : .aConfirmer
        var t = Trajet(debut: a.trajet.debut, fin: b.trajet.fin, origine: a.trajet.origine, verdict: verdict, debutManque: a.trajet.debutManque,
                       finManquee: b.trajet.finManquee, usage: a.trajet.usage, depart: a.trajet.depart, arrivee: b.trajet.arrivee)
        let r = (points: a.points + suite, energies: (a.energies + b.energies).sorted { $0.date < $1.date })
        t.resumer(r.points, r.energies)
        return TrajetComplet(t, r.points, r.energies)
    }

    /// Deux trajets à partir d'un. Coupé pendant un arrêt, le premier finit quand la voiture s'arrête et le second commence quand elle repart.
    public func couper(a date: Date) -> (TrajetComplet, TrajetComplet)? {
        guard let i = points.lastIndex(where: { $0.date <= date }) else { return nil }
        func immobile(_ p: PointGPS) -> Bool { (p.vitesse ?? 1) < Cumul.arret }
        var (fin, debut) = (i, i)
        if immobile(points[i]) {
            while fin > 0, immobile(points[fin - 1]), !points[fin].coupure { fin -= 1 }
            while debut + 1 < points.count, immobile(points[debut + 1]), !points[debut + 1].coupure { debut += 1 }
        }
        guard fin >= 1, debut + 1 < points.count else { return nil }
        var (p, q) = (Array(points[...fin]), Array(points[debut...]))
        q[0].coupure = false
        var (a, b) = (trajet, trajet)
        (a.id, b.id) = (UUID(), UUID())
        (a.fin, a.arrivee, a.finManquee) = (p[fin].date, p[fin].position, false)
        (b.debut, b.depart, b.debutManque) = (q[0].date, q[0].position, false)
        p[0].coupure = false
        let (ea, eb) = (energies.filter { $0.date <= a.fin! }, energies.filter { $0.date >= b.debut })
        a.resumer(p, ea)
        b.resumer(q, eb)
        return (TrajetComplet(a, p, ea), TrajetComplet(b, q, eb))
    }

    /// Le milieu du plus long arrêt en route, là où l'on voudra sans doute couper. Ni l'attente du départ, ni celle de l'arrivée.
    public var coupeProbable: Date? {
        var mieux: (TimeInterval, Date)?
        var arret: Date?
        var parti = false
        for p in points {
            if (p.vitesse ?? 1) < Cumul.arret {
                if parti, arret == nil { arret = p.date }
            } else {
                if let a = arret, p.date.timeIntervalSince(a) > mieux?.0 ?? 0 { mieux = (p.date.timeIntervalSince(a), a + p.date.timeIntervalSince(a) / 2) }
                (arret, parti) = (nil, true)
            }
        }
        return mieux?.1
    }
}

extension Base {
    public func complet(_ t: Trajet) throws -> TrajetComplet { TrajetComplet(t, try points(t.id), try energies(t.id)) }
}
