import Foundation

public struct Position: Codable, Hashable, Sendable {
    public var latitude, longitude: Double
    public init(_ latitude: Double, _ longitude: Double) { (self.latitude, self.longitude) = (latitude, longitude) }

    /// Distance en mètres, sur une sphère : à l'échelle d'un trajet, l'écart avec l'ellipsoïde reste sous 0,5 %.
    public func distance(_ b: Position) -> Double {
        let r = Double.pi / 180
        let a = pow(sin((b.latitude - latitude) * r / 2), 2)
            + cos(latitude * r) * cos(b.latitude * r) * pow(sin((b.longitude - longitude) * r / 2), 2)
        return 2 * 6_371_008.8 * asin(min(1, a.squareRoot()))
    }

    /// Direction vers `b`, en degrés depuis le nord.
    public func cap(vers b: Position) -> Double {
        let r = Double.pi / 180, dl = (b.longitude - longitude) * r
        let y = sin(dl) * cos(b.latitude * r)
        let x = cos(latitude * r) * sin(b.latitude * r) - sin(latitude * r) * cos(b.latitude * r) * cos(dl)
        return atan2(y, x) / r
    }
}

/// Une position reçue du GPS. Aucune n'est calculée par l'app.
public struct PointGPS: Hashable, Sendable {
    public var date: Date
    public var position: Position
    /// En mètres par seconde.
    public var vitesse: Double?
    public var altitude: Double?
    /// Rayon d'incertitude, en mètres.
    public var precision: Double
    /// Le GPS s'était tu avant ce point : rien ne le relie au précédent.
    public var coupure: Bool

    public init(date: Date, position: Position, vitesse: Double? = nil, altitude: Double? = nil, precision: Double, coupure: Bool = false) {
        (self.date, self.position, self.vitesse, self.altitude, self.precision, self.coupure) = (date, position, vitesse, altitude, precision, coupure)
    }

    public func distance(_ b: PointGPS) -> Double { position.distance(b.position) }
}

/// Un tableau plutôt qu'un dictionnaire : une heure de route fait 3 600 points.
extension PointGPS: Codable {
    public init(from d: Decoder) throws {
        var c = try d.unkeyedContainer()
        let t = try c.decode(Double.self), la = try c.decode(Double.self), lo = try c.decode(Double.self)
        let v = try c.decode(Double?.self), a = try c.decode(Double?.self), p = try c.decode(Double.self)
        self.init(date: Date(timeIntervalSinceReferenceDate: t), position: Position(la, lo), vitesse: v, altitude: a, precision: p,
                  coupure: try c.decode(Int.self) == 1)
    }

    public func encode(to e: Encoder) throws {
        var c = e.unkeyedContainer()
        try c.encode(date.timeIntervalSinceReferenceDate)
        try c.encode(position.latitude)
        try c.encode(position.longitude)
        try c.encode(vitesse)
        try c.encode(altitude)
        try c.encode(precision)
        try c.encode(coupure ? 1 : 0)
    }
}

/// Ce que le boîtier a dit pendant le trajet. Chaque valeur peut manquer.
public struct PointEnergie: Codable, Hashable, Sendable {
    public var date: Date
    /// En kW. Négative quand la voiture récupère.
    public var puissance: Double?
    public var charge, energie, temperature, tension: Double?

    public init(date: Date, puissance: Double? = nil, charge: Double? = nil, energie: Double? = nil, temperature: Double? = nil, tension: Double? = nil) {
        (self.date, self.puissance, self.charge) = (date, puissance, charge)
        (self.energie, self.temperature, self.tension) = (energie, temperature, tension)
    }

    /// Le boîtier répond, la voiture est éteinte : il ne reste que la tension de repos.
    public var eteinte: Bool { puissance == nil && charge == nil && tension ?? 99 < Seuils().enCharge }

    public init(date: Date, _ v: [Grandeur: Double]) {
        var p: Double?
        if let u = v[.tensionPack], let i = v[.courantPack] { p = u * i / 1000 }
        self.init(date: date, puissance: p, charge: v[.charge], energie: v[.energie], temperature: v[.temperature], tension: v[.tension12VVoiture] ?? v[.tension12V])
    }
}

public struct Trajet: Codable, Identifiable, Hashable, Sendable {
    public enum Origine: String, Codable, Sendable { case automatique, raccourci, manuel }
    /// `aConfirmer` : peut-être un bus, un train ou une autre voiture.
    public enum Verdict: String, Codable, Sendable { case confirme, aConfirmer }
    public enum Usage: String, Codable, CaseIterable, Sendable { case perso, pro }

    public var id: UUID
    public var debut: Date
    /// Absente tant que le trajet est en cours.
    public var fin: Date?
    public var origine: Origine
    public var verdict: Verdict
    /// L'enregistrement a commencé alors que la voiture roulait déjà.
    public var debutManque: Bool
    /// Le dernier point a été pris en roulant : l'arrivée exacte n'est pas connue.
    public var finManquee: Bool
    public var usage: Usage
    public var depart, arrivee: Position?
    public var bilan: BilanTrajet
    /// La forme du trajet, allégée. Vide tant qu'il est en cours.
    public var trace: [[Position]] = []

    public init(id: UUID = UUID(), debut: Date, fin: Date? = nil, origine: Origine = .automatique, verdict: Verdict = .aConfirmer, debutManque: Bool = false,
                finManquee: Bool = false, usage: Usage = .perso, depart: Position? = nil, arrivee: Position? = nil, bilan: BilanTrajet = BilanTrajet()) {
        (self.id, self.debut, self.fin, self.origine, self.verdict) = (id, debut, fin, origine, verdict)
        (self.debutManque, self.finManquee, self.usage) = (debutManque, finManquee, usage)
        (self.depart, self.arrivee, self.bilan) = (depart, arrivee, bilan)
    }

    public var enCours: Bool { fin == nil }
    public var duree: TimeInterval { (fin ?? debut).timeIntervalSince(debut) }
    /// Celle que l'on retrouve en soustrayant les deux heures affichées, et qui s'additionne dans les totaux.
    /// Sous 5 minutes, à la seconde : une minute de trop ou de moins contredirait la vitesse moyenne.
    public var dureeAffichee: TimeInterval { dureeAffichee(a: fin ?? debut) }
    public func dureeAffichee(a date: Date) -> TimeInterval {
        func minute(_ d: Date) -> Double { (d.timeIntervalSince1970 / 60).rounded(.down) }
        let t = date.timeIntervalSince(debut)
        return t < 300 ? max(0, t.rounded()) : (minute(date) - minute(debut)) * 60
    }
    /// Arrêts compris, hors passages sans GPS : leur distance n'est pas connue. En mètres par seconde.
    public var vitesseMoyenne: Double? {
        let t = duree - bilan.tempsSansGPS
        return t > 0 ? bilan.distance / t : nil
    }
}
