import Foundation

/// Les chiffres d'un trajet. Ils viennent tous des points reçus : ce qui manque est compté à part, jamais comblé.
public struct BilanTrajet: Codable, Hashable, Sendable {
    /// En mètres, sans les passages où le GPS s'est tu.
    public var distance = 0.0
    /// En ligne droite entre les deux bords de chaque coupure : la route a fait au moins ça.
    public var distanceSansGPS = 0.0
    public var tempsSansGPS: TimeInterval = 0
    public var coupures = 0
    public var tempsArret: TimeInterval = 0
    /// En mètres par seconde.
    public var vitesseMax = 0.0
    public var montee = 0.0
    public var descente = 0.0
    /// Absent des trajets enregistrés avant que l'app ne les compte.
    public var freinages: Int?
    public var energie: BilanEnergie?
    public init() {}

    public init(_ points: [PointGPS], energies: [PointEnergie] = []) {
        var c = Cumul()
        points.forEach { c.ajouter($0) }
        self = c.bilan
        if let a = points.first?.date, let b = points.last?.date { energie = BilanEnergie(energies, de: a, a: b) }
    }

    /// Nette, en kWh pour 100 km. Absente si le boîtier ou le GPS a manqué une partie du trajet.
    public var consommation: Double? {
        guard let e = energie, e.complete, distance >= 1000, distanceSansGPS <= distance * 0.02 else { return nil }
        return (e.utilisee - e.recuperee) / distance * 100_000
    }
}

public struct BilanEnergie: Codable, Hashable, Sendable {
    /// En kWh, tous deux positifs.
    public var utilisee = 0.0
    public var recuperee = 0.0
    /// Part du trajet où la puissance a été lue.
    public var couverture = 0.0
    public var chargeDepart, chargeArrivee: Double?
    public var temperature: Double?

    public var complete: Bool { couverture >= 0.95 }
    /// Ce qui est revenu dans la batterie, pour 1 kWh sorti. Absent si une partie du trajet n'a pas été lue.
    public var part: Double? { complete && utilisee >= 0.05 ? recuperee / utilisee : nil }

    /// Deux lectures plus éloignées ne disent rien de ce qui s'est passé entre elles.
    static let trou: TimeInterval = 15
    /// Une charge lue trop loin du départ ou de l'arrivée n'est ni l'une ni l'autre.
    static let marge: TimeInterval = 180

    public init?(_ points: [PointEnergie], de debut: Date, a fin: Date) {
        let p = points.filter { $0.date >= debut.addingTimeInterval(-Self.marge) && $0.date <= fin.addingTimeInterval(Self.marge) }.sorted { $0.date < $1.date }
        guard !p.isEmpty else { return nil }
        var couvert = 0.0
        let lues = p.filter { $0.puissance != nil && $0.date >= debut && $0.date <= fin }
        for (a, b) in zip(lues, lues.dropFirst()) {
            let t = b.date.timeIntervalSince(a.date), pa = a.puissance!, pb = b.puissance!
            guard t <= Self.trou else { continue }
            couvert += t
            let (plus, moins) = Self.aires(pa, pb, t / 3600)
            utilisee += plus
            recuperee += moins
        }
        couverture = fin > debut ? min(1, couvert / fin.timeIntervalSince(debut)) : 0
        chargeDepart = p.first { $0.charge != nil && $0.date <= debut.addingTimeInterval(Self.marge) }?.charge
        chargeArrivee = p.last { $0.charge != nil && $0.date >= fin.addingTimeInterval(-Self.marge) }?.charge
        let t = p.compactMap(\.temperature)
        temperature = t.isEmpty ? nil : t.reduce(0, +) / Double(t.count)
    }

    /// Aire au-dessus et au-dessous de zéro, entre deux puissances reliées par une droite.
    private static func aires(_ a: Double, _ b: Double, _ h: Double) -> (Double, Double) {
        if a >= 0, b >= 0 { return ((a + b) / 2 * h, 0) }
        if a <= 0, b <= 0 { return (0, -(a + b) / 2 * h) }
        let zero = a / (a - b) * h
        return a > 0 ? (a / 2 * zero, -b / 2 * (h - zero)) : (b / 2 * (h - zero), -a / 2 * zero)
    }
}

/// Additionne les points un par un : le trajet en cours et le trajet relu dans la base donnent les mêmes chiffres.
public struct Cumul: Codable, Sendable {
    public private(set) var bilan = BilanTrajet()
    /// Virages qu'un train ne peut pas prendre.
    public private(set) var viragesSerres = 0
    private var precedent, ancre: PointGPS?
    private var vitesses: [Double] = []
    private var altitude, palier: Double?
    private var traces: [PointGPS] = []
    /// Optionnel : un trajet commencé avec une version plus ancienne n'en a pas.
    private var guetteur: Freinage.Guetteur?

    /// Sous cette vitesse, le véhicule est à l'arrêt.
    static let arret = 0.8

    public init() {
        (bilan.freinages, guetteur) = (0, Freinage.Guetteur())
    }

    public mutating func ajouter(_ p: PointGPS) {
        defer { precedent = p }
        if case .nouveau = guetteur?.ajouter(p) { bilan.freinages? += 1 }
        guard let avant = precedent, let depuis = ancre else { ancre = p; noter(p); return }
        let t = p.date.timeIntervalSince(avant.date)
        if p.coupure {
            bilan.coupures += 1
            bilan.distanceSansGPS += avant.distance(p)
            bilan.tempsSansGPS += t
            (ancre, traces, vitesses, altitude, palier) = (p, [], [], nil, nil)
            noter(p)
            return
        }
        // Deux vitesses nulles, ou un long moment presque sur place.
        if max(avant.vitesse ?? 1, p.vitesse ?? 1) < Self.arret || t >= 5 && avant.distance(p) < t / 2 { bilan.tempsArret += t }
        // Un pas plus court que l'incertitude serait surtout du bruit, et un arrêt qui flotte n'est pas de la distance.
        let d = depuis.distance(p)
        if d >= max(5, p.precision), (p.vitesse ?? 1) >= Self.arret {
            bilan.distance += d
            ancre = p
            tourner(p)
        }
        noter(p)
    }

    private mutating func noter(_ p: PointGPS) {
        if let v = p.vitesse {
            // La médiane de trois lectures : une valeur folle isolée ne devient pas la vitesse maximale.
            vitesses = vitesses.suffix(2) + [v]
            if vitesses.count == 3 { bilan.vitesseMax = max(bilan.vitesseMax, vitesses.sorted()[1]) }
        }
        guard let a = p.altitude else { return }
        let lisse = altitude.map { $0 + (a - $0) * 0.2 } ?? a
        altitude = lisse
        guard let b = palier else { palier = lisse; return }
        // Quatre mètres de mieux avant de compter : le bruit du GPS n'est pas une côte.
        if lisse > b + 4 { bilan.montee += lisse - b; palier = lisse } else if lisse < b - 4 { bilan.descente += b - lisse; palier = lisse }
    }

    /// Un demi-tour de carrefour, un rond-point, une sortie de parking : plus de 50° en moins de 60 m.
    private mutating func tourner(_ p: PointGPS) {
        guard p.precision <= 25 else { return }
        traces.append(p)
        while let a = traces.first, a.distance(p) > 60, traces.count > 3 { traces.removeFirst() }
        guard traces.count >= 3, let a = traces.first, let b = traces.last, a.distance(traces[1]) >= 5 else { return }
        var angle = abs(traces[traces.count - 2].position.cap(vers: b.position) - a.position.cap(vers: traces[1].position))
        if angle > 180 { angle = 360 - angle }
        if angle > 50 { viragesSerres += 1; traces = [p] }
    }
}
