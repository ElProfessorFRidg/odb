import Foundation

/// Ce que montre le tableau de bord. La valeur est le code documenté qui la donne.
public enum Direct: String, CaseIterable, Codable, Sendable {
    case vitesse = "VCU D402", puissanceMoteur = "VCU D8D9", couple = "VCU D8D0", regime = "VCU D8CF"
    case accelerateur = "VCU D407", frein = "VCU D403", rapport = "VCU D4E7", mode = "VCU D819", freinParking = "VCU D8C5"
    case moteur = "VCU D8CD", convertisseur = "VCU D8CE", eauMoteur = "VCU D8D6", eauTraction = "VCU D8F9", eauChauffage = "VCU D8FB"
    case exterieur = "VCU D434", batterie12V = "VCU D496"
    case tension = "BMS D815", courant = "BMS D816", charge = "BMS D410", energie = "BMS D865", tension12V = "BMS D822"
    case batterie = "BMS D877", batterieMin = "BMS D87D", batterieMax = "BMS D817", rechargePermise = "BMS D871", puissancePermise = "BMS D873"
    case onduleur = "Moteur DC04", stator = "Moteur DC70", rotor = "Moteur DC71"
    case courant12V = "Chargeur D829", prise = "Chargeur D82B"
    case pressionFrein = "ABS D40C", freinage = "ABS D444", acceleration = "ABS D45A", lateral = "ABS D40E", lacet = "ABS D40B"
    case roueAVG = "ABS D402", roueAVD = "ABS D403", roueARG = "ABS D400", roueARD = "ABS D401"

    public var code: Code { Self.codes[self]! }
    private static let codes = Dictionary(uniqueKeysWithValues: allCases.map { d in (d, Code.tous.first { $0.id == d.rawValue }!) })

    /// Lues à chaque tour. La vitesse revient trois fois : c'est elle que l'œil suit.
    static let rapides: [Direct] = [.vitesse, .accelerateur, .frein, .puissanceMoteur, .vitesse, .couple, .regime, .vitesse]
    static let rapidesBMS: [Direct] = [.tension, .courant], rapidesABS: [Direct] = [.pressionFrein, .acceleration, .lateral]
    /// Un groupe par tour, à tour de rôle. Les quatre roues se lisent ensemble, sinon leurs vitesses ne se comparent pas.
    static let lentes: [String: [[Direct]]] = [
        "VCU": [[.rapport], [.mode], [.moteur], [.rapport], [.eauMoteur], [.freinParking], [.rapport], [.eauTraction], [.convertisseur], [.rapport], [.eauChauffage], [.exterieur], [.batterie12V]],
        "BMS": [[.charge], [.energie], [.batterie], [.tension12V], [.batterieMin], [.batterieMax], [.puissancePermise], [.rechargePermise]],
        "ailleurs": [[.onduleur], [.stator], [.courant12V], [.prise], [.rotor]],
        "ABS": [roues, [.freinage], roues, [.lacet]],
    ]
    private static let roues: [Direct] = [.roueAVG, .roueAVD, .roueARG, .roueARD]

    /// Au-delà, la valeur s'efface. Une température lue il y a 20 secondes dit encore vrai, pas une puissance.
    public var fraicheur: TimeInterval {
        (Self.rapides + Self.rapidesBMS + Self.rapidesABS + Self.roues + [.rapport]).contains(self) ? 15 : TableauDeBord.memoire
    }
}

/// Lit la voiture en continu pour le tableau de bord. Changer de calculateur coûte trois réglages : on y reste le plus longtemps possible.
public struct LecteurDirect: Sendable {
    public struct Lecture: Sendable, Equatable { public var quoi: Direct; public var valeur: Double }
    private let profil: Profil
    private var calculateur: String?
    private var tour = 0
    private var echecs: [Direct: Int] = [:]

    public init(profil: Profil = .e208) { self.profil = profil }

    public mutating func preparer(_ b: some Boitier) async throws {
        for c in CommandeELM.demarrage { _ = try await b.envoyer(c) }
        (calculateur, echecs) = (nil, [:])
    }

    /// Un autre calculateur a été interrogé entre deux tours.
    public mutating func oublierCalculateur() { calculateur = nil }

    /// Les premiers tours lisent tout : l'écran se remplit en quelques secondes.
    static let remplissage = 3

    /// Un tour complet : environ une seconde avec un boîtier Bluetooth. Chaque valeur est rendue dès qu'elle arrive.
    public mutating func tourner(_ b: some Boitier, _ recu: @Sendable (Lecture) async -> Void) async throws {
        func lentes(_ n: String, _ rang: Int) -> [Direct] {
            let g = Direct.lentes[n] ?? []
            if tour < Self.remplissage {
                let tous = g.reduce(into: [[Direct]]()) { if !$0.contains($1) { $0.append($1) } }
                let part = (tous.count + Self.remplissage - 1) / Self.remplissage
                return tous.dropFirst(tour * part).prefix(part).joined().filter(permis)
            }
            let l = g.map { $0.filter(permis) }.filter { !$0.isEmpty }
            return l.isEmpty ? [] : l[rang % l.count]
        }
        // La vitesse ferme la marche : même au remplissage, elle ne se fait jamais attendre.
        for d in (Direct.rapides.dropLast() + lentes("VCU", tour) + Direct.rapides.suffix(1)).filter(permis) { try await lire(d, b, recu) }
        for d in Direct.rapidesBMS.filter(permis) + lentes("BMS", tour) { try await lire(d, b, recu) }
        if tour < Self.remplissage || tour % 3 == 2 { for d in lentes("ailleurs", tour / 3) { try await lire(d, b, recu) } }
        for d in Direct.rapidesABS.filter(permis) + lentes("ABS", tour) { try await lire(d, b, recu) }
        tour += 1
    }

    /// Une donnée muette trois fois de suite n'existe pas sur cette voiture : la redemander ralentirait les autres.
    private func permis(_ d: Direct) -> Bool { echecs[d, default: 0] < 3 }

    /// Plus rien ne répond : la voiture dort.
    public var muet: Bool { !permis(.vitesse) && !permis(.tension) }

    private mutating func lire(_ d: Direct, _ b: some Boitier, _ recu: @Sendable (Lecture) async -> Void) async throws {
        let code = d.code
        guard let c = profil.calculateurs.first(where: { $0.nom == code.calculateur }), let commande = CommandeELM.lire(code, profil: profil) else { return }
        if calculateur != c.nom {
            // Le réglage du contrôle de flux reste valable d'un calculateur à l'autre : il n'est envoyé qu'une fois.
            for r in CommandeELM.selectionner(c, profil: profil).dropLast(calculateur == nil ? 0 : 2) { _ = try await b.envoyer(r) }
            calculateur = c.nom
        }
        do {
            let o = try ReponseELM.octets(try await b.envoyer(commande), identifiant: code.identifiant, reponse: c.reponse)
            guard let v = code.valeur(o) else { echecs[d, default: 0] += 1; return }
            echecs[d] = 0
            await recu(Lecture(quoi: d, valeur: v))
        } catch ErreurELM.deconnecte {
            throw ErreurELM.deconnecte
        } catch is ErreurELM { echecs[d, default: 0] += 1 }
    }
}

/// Les dernières valeurs lues, avec leur minute passée pour les courbes.
public struct TableauDeBord: Sendable {
    public struct Point: Hashable, Sendable { public var date: Date; public var valeur: Double }
    public static let memoire: TimeInterval = 60
    public private(set) var points: [Direct: [Point]] = [:]
    public private(set) var puissances: [Point] = []
    public private(set) var vitesseGPS: Point?

    public init() {}

    public mutating func recevoir(_ l: LecteurDirect.Lecture, _ date: Date = Date()) {
        Self.ajouter(Point(date: date, valeur: l.valeur), a: &points[l.quoi, default: []])
        if l.quoi == .courant, let u = lue(.tension, date) { Self.ajouter(Point(date: date, valeur: u * l.valeur / 1000), a: &puissances) }
    }

    /// Une autre façon de lire repart de zéro, sauf la vitesse : elle dit si la voiture roule.
    public mutating func recommencer() { (points, puissances) = (points.filter { $0.key == .vitesse }, []) }

    /// Le GPS prend le relais quand le boîtier se tait.
    public mutating func recevoirGPS(_ v: Double?, _ date: Date = Date()) { vitesseGPS = v.map { Point(date: date, valeur: $0 * 3.6) } }

    private static func ajouter(_ p: Point, a l: inout [Point]) {
        l.removeAll { p.date.timeIntervalSince($0.date) > memoire }
        l.append(p)
    }

    /// Une valeur trop vieille n'est plus « en direct ».
    public func lue(_ d: Direct, _ maintenant: Date = Date(), age: TimeInterval = memoire) -> Double? {
        points[d]?.last.flatMap { maintenant.timeIntervalSince($0.date) <= age ? $0.valeur : nil }
    }

    /// En km/h.
    public func vitesse(_ maintenant: Date = Date()) -> (valeur: Double, gps: Bool)? {
        if let v = lue(.vitesse, maintenant, age: 5) { return (v, false) }
        return vitesseGPS.flatMap { maintenant.timeIntervalSince($0.date) <= 5 ? ($0.valeur, true) : nil }
    }

    /// Batterie : tension fois courant, en kW. Négative quand elle se remplit.
    public func puissance(_ maintenant: Date = Date()) -> Double? { puissances.last.flatMap { maintenant.timeIntervalSince($0.date) <= 10 ? $0.valeur : nil } }

    /// Ce que la voiture consomme à cet instant, en kWh pour 100 km. Sans objet presque à l'arrêt.
    public func consommation(_ maintenant: Date = Date()) -> Double? {
        guard let p = puissance(maintenant), let v = vitesse(maintenant)?.valeur, v >= 10 else { return nil }
        return p / v * 100
    }
}

public enum Rapport: Int, CaseIterable, Sendable {
    case p, r, n, d
    public var lettre: String { ["P", "R", "N", "D"][rawValue] }
    public var nom: String { ["Parking", "Marche arrière", "Point mort", "Marche avant"][rawValue] }
}

public enum ModeConduite: Int, CaseIterable, Sendable {
    case sport = 2, normal = 6, eco = 7
    public var nom: String {
        switch self {
        case .sport: "Sport"
        case .normal: "Normal"
        case .eco: "Eco"
        }
    }
}

extension PointEnergie {
    /// Ce que le tableau de bord a lu sert aussi au trajet en cours.
    public init?(_ t: TableauDeBord, _ date: Date = Date()) {
        // En écoute seule, la voiture ne diffuse pas sa puissance : la charge suffit alors.
        let p = t.puissance(date), c = t.lue(.charge, date)
        guard p != nil || c != nil else { return nil }
        self.init(date: date, puissance: p, charge: c, energie: t.lue(.energie, date), temperature: t.lue(.batterie, date), tension: t.lue(.tension12V, date))
    }
}
