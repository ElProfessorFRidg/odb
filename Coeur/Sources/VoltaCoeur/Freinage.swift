import Foundation

/// Un freinage fort, vu par la vitesse du GPS.
public struct Freinage: Codable, Hashable, Sendable, Identifiable {
    public var date: Date
    public var position: Position
    /// En mètres par seconde, au début et au plus bas.
    public var avant, apres: Double
    /// La plus forte décélération tenue pendant deux secondes, en m/s².
    public var force: Double
    public var id: Date { date }

    /// À partir de là, les objets glissent des sièges. La récupération seule reste bien en dessous.
    static let seuil = 3.5
    /// 20 km/h : plus lentement, c'est une manœuvre.
    static let depart = 5.6

    public static func reperer(_ points: [PointGPS]) -> [Freinage] {
        var g = Guetteur()
        return points.reduce(into: []) { r, p in
            switch g.ajouter(p) {
            case .rien: break
            case .nouveau(let f): r.append(f)
            case .suite(let f): r[r.count - 1] = f
            }
        }
    }

    /// Regarde passer les points un par un.
    struct Guetteur: Codable, Sendable {
        enum Vu { case rien, nouveau(Freinage), suite(Freinage) }
        private struct Lecture: Codable { var date: Date; var position: Position; var vitesse: Double }
        private var brutes: [Lecture] = []
        private var lisses: [Lecture] = []
        private var enCours: Freinage?
        private var fin = Date.distantPast

        mutating func ajouter(_ p: PointGPS) -> Vu {
            guard !p.coupure, p.precision <= 25, let v = p.vitesse else {
                // Une vitesse lue juste après un trou ne se compare pas à celle d'avant.
                (brutes, lisses) = ([], [])
                return .rien
            }
            brutes = brutes.suffix(2) + [Lecture(date: p.date, position: p.position, vitesse: v)]
            guard brutes.count == 3 else { return .rien }
            // La médiane de trois : une valeur folle isolée ne devient pas un freinage.
            let m = Lecture(date: brutes[1].date, position: brutes[1].position, vitesse: brutes.map(\.vitesse).sorted()[1])
            lisses = lisses.filter { m.date.timeIntervalSince($0.date) <= 3.2 } + [m]
            let pires = lisses.filter { m.date.timeIntervalSince($0.date) >= 1.5 }.map { (de: $0, force: ($0.vitesse - m.vitesse) / m.date.timeIntervalSince($0.date)) }
            guard let pire = pires.max(by: { $0.force < $1.force }), pire.force >= Freinage.seuil else { return .rien }
            defer { fin = m.date }
            if var f = enCours, m.date.timeIntervalSince(fin) <= 3 {
                (f.apres, f.force) = (min(f.apres, m.vitesse), max(f.force, pire.force))
                enCours = f
                return .suite(f)
            }
            guard pire.de.vitesse >= Freinage.depart else { return .rien }
            let f = Freinage(date: pire.de.date, position: pire.de.position, avant: pire.de.vitesse, apres: m.vitesse, force: pire.force)
            enCours = f
            return .nouveau(f)
        }
    }
}
