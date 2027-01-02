import Foundation

/// Trajets inventés, sur des routes inventées au milieu de l'océan. Aucun lieu réel.
public enum DemoTrajets {
    public struct Jeu: Sendable {
        public var trajet: Trajet
        public var points: [PointGPS]
        public var energies: [PointEnergie]
    }

    static let maison = Position(1, -30)
    /// En mètres depuis la maison : est, nord, vitesse du tronçon en km/h, attente au bout en secondes.
    private typealias Etape = (x: Double, y: Double, kmh: Double, pause: Double)
    private static let travail: [Etape] = [
        (120, 40, 30, 0), (180, 420, 50, 14), (760, 610, 50, 0), (980, 1240, 50, 22), (1900, 1500, 80, 0), (2700, 2500, 80, 0), (3100, 4100, 90, 0),
        (4600, 5000, 110, 0), (7200, 5300, 110, 0), (8600, 6200, 90, 0), (8900, 7100, 50, 31), (9500, 7300, 50, 0), (9650, 7700, 30, 0),
    ]
    private static let piscine: [Etape] = [
        (-90, -60, 30, 0), (-140, -520, 50, 18), (-900, -700, 50, 0), (-1500, -1500, 70, 0), (-1400, -2300, 70, 0), (-2300, -2900, 50, 12), (-2500, -3300, 30, 0),
    ]
    private static let balade: [Etape] = [
        (100, -50, 30, 0), (900, -300, 50, 0), (2500, -1500, 80, 0), (3300, -3900, 80, 0), (6200, -5200, 90, 0), (7900, -4100, 70, 0), (9800, -5600, 90, 0),
        (12600, -5900, 110, 0), (15800, -7600, 110, 0), (17400, -9800, 80, 0), (17000, -11200, 50, 25), (17600, -11900, 50, 0),
    ]

    public static let lieux = [Lieu(nom: "Maison", position: maison), Lieu(nom: "Travail", position: lieu(travail.last!)), Lieu(nom: "Piscine", position: lieu(piscine.last!))]

    private static func lieu(_ e: Etape) -> Position { lieu(e.x, e.y) }
    private static func lieu(_ x: Double, _ y: Double) -> Position { Position(maison.latitude + y / 111_195, maison.longitude + x / 111_178) }

    public static func creer(maintenant: Date = Date(), calendrier: Calendar = .current, aConfirmer: Bool = false) -> [Jeu] {
        let aller = route(travail, fort: 980), nage = route(piscine), loin = route(balade, fort: 17000)
        let jour = calendrier.startOfDay(for: maintenant)
        func a(_ j: Int, _ h: Double) -> Date { calendrier.date(byAdding: .day, value: j, to: jour)!.addingTimeInterval(h * 3600) }
        // Tous passés, quelle que soit l'heure où la démo s'ouvre.
        var plan: [(Date, [(t: Double, x: Double, y: Double, v: Double)], retour: Bool, boitier: Bool, Trajet.Usage, Trajet.Verdict)] = []
        for j in [-1, -2, -5, -6, -8, -12, -13, -15, -19, -22, -33, -36, -40] {
            plan.append((a(j, 8.05 + Double(-j % 3) * 0.05), aller, false, j != -5, .pro, .confirme))
            plan.append((a(j, 17.6 + Double(-j % 4) * 0.1), aller, true, j != -5, .pro, .confirme))
        }
        for j in [-3, -10, -17, -38] { plan.append((a(j, 10.2), nage, false, true, .perso, .confirme)); plan.append((a(j, 11.9), nage, true, true, .perso, .confirme)) }
        plan += [(a(-9, 14.1), loin, false, true, .perso, .confirme), (a(-9, 18.3), loin, true, true, .perso, .confirme)]
        if aConfirmer { plan.append((a(0, 0.1) - 3600 * 5, nage, false, false, .perso, .aConfirmer)) }
        var charge = 84.0
        return plan.sorted { $0.0 < $1.0 }.map { debut, r, retour, boitier, usage, verdict in
            // Le retour reprend la même route à l'envers.
            let fin = r.last!.t
            let p = (retour ? r.reversed().map { (t: fin - $0.t, x: $0.x, y: $0.y, v: $0.v) } : r)
                .map { q in PointGPS(date: debut + q.t, position: lieu(q.x, q.y), vitesse: q.v, altitude: 210 + 24 * sin(q.x / 2100) + 13 * cos(q.y / 1700), precision: 5) }
            var e: [PointEnergie] = []
            if charge < 30 { charge = 86 }
            if boitier {
                var avant = p[0]
                for q in p {
                    let t = max(0.5, q.date.timeIntervalSince(avant.date)), v = q.vitesse ?? 0
                    let pente = ((q.altitude ?? 0) - (avant.altitude ?? 0)) / t
                    let force = 1600 * (v - (avant.vitesse ?? 0)) / t * v + 1600 * 9.81 * (0.011 * v + pente) + 0.4 * v * v * v
                    let kw = min(95, max(-48, force > 0 ? force / 880 : force / 1000 * 0.68)) + 1.3
                    charge -= kw * t / 3600 / 46 * 100
                    if e.isEmpty || q.date.timeIntervalSince(e.last!.date) >= 2 {
                        e.append(PointEnergie(date: q.date, puissance: kw, charge: (charge * 2).rounded() / 2, energie: charge * 0.46, temperature: 19, tension: 14.4))
                    }
                    avant = q
                }
            }
            var t = Trajet(debut: debut, fin: debut + fin, origine: .automatique, verdict: verdict, usage: usage, depart: p.first!.position, arrivee: p.last!.position)
            t.resumer(p, e)
            return Jeu(trajet: t, points: p, energies: e)
        }
    }

    /// Conduit le long de la route, une position toutes les deux secondes : accélère, freine avant un virage ou un arrêt.
    /// `fort` : l'arrêt, repéré par son abscisse, où le conducteur freine fort.
    private static func route(_ etapes: [Etape], fort: Double? = nil) -> [(t: Double, x: Double, y: Double, v: Double)] {
        var ligne: [Etape] = [(0, 0, 30, 0)] + etapes
        // Arrondit les angles, sauf là où l'on s'arrête.
        for _ in 0..<3 {
            var douce: [Etape] = [ligne[0]]
            for i in 1..<ligne.count {
                let (a, b) = (ligne[i - 1], ligne[i])
                if a.pause == 0, i > 1 { douce.append((a.x * 0.75 + b.x * 0.25, a.y * 0.75 + b.y * 0.25, b.kmh, 0)) }
                if b.pause > 0 || i == ligne.count - 1 { douce.append(b) } else { douce.append((a.x * 0.25 + b.x * 0.75, a.y * 0.25 + b.y * 0.75, b.kmh, 0)) }
            }
            ligne = douce
        }
        // La vitesse permise à chaque sommet, puis en remontant, celle qui laisse le temps de freiner.
        var permise = ligne.indices.map { ligne[$0].pause > 0 ? 0 : min(ligne[$0].kmh, ligne[min($0 + 1, ligne.count - 1)].kmh) / 3.6 }
        permise[permise.count - 1] = 0
        let longueur = (1..<ligne.count).map { hypot(ligne[$0].x - ligne[$0 - 1].x, ligne[$0].y - ligne[$0 - 1].y) }
        func freinage(_ i: Int) -> Double { ligne[i].x == fort ? 4.6 : 1.3 }
        for i in (0..<longueur.count).reversed() { permise[i] = permise[i] == 0 ? 0 : min(permise[i], (permise[i + 1] * permise[i + 1] + 2 * freinage(i + 1) * longueur[i]).squareRoot()) }
        var r: [(t: Double, x: Double, y: Double, v: Double)] = [(0, 0, 0, 0)]
        var t = 0.0, v = 0.0, n = 0
        for i in longueur.indices {
            let (a, b) = (ligne[i], ligne[i + 1])
            var s = 0.0
            while s < longueur[i] {
                n += 1
                let frein = (permise[i + 1] * permise[i + 1] + 2 * freinage(i + 1) * (longueur[i] - s)).squareRoot()
                v = max(0.8, min(v + 0.9, b.kmh / 3.6 * (1 + 0.03 * sin(Double(n) / 17) + 0.015 * sin(Double(n) / 41)), frein))
                s += v / 2
                t += 0.5
                if n % 4 == 0 { let k = min(1, s / longueur[i]); r.append((t, a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k, v)) }
            }
            if b.pause > 0 {
                v = 0
                for _ in 0..<Int(b.pause / 5) + 1 { t += 5; r.append((t, b.x, b.y, 0)) }
            }
        }
        r.append((t + 1, ligne.last!.x, ligne.last!.y, 0))
        return r
    }
}
