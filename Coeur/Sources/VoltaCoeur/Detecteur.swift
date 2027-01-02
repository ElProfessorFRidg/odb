import Foundation

/// Ce que l'iPhone dit de celui qui le porte.
public enum Activite: String, Codable, Sendable {
    case voiture, velo, marche, course, immobile, inconnue
    var aPied: Bool { self == .marche || self == .course }
}

/// Décide quand un trajet commence et finit. Ne connaît ni iOS ni la base : il reçoit des faits datés, il rend des effets.
/// Son état entier s'enregistre, pour reprendre là où iOS a tué l'app.
public struct Detecteur: Codable, Sendable {
    public enum Evenement: Sendable {
        /// Un des réveils économes d'iOS : l'iPhone a bougé.
        case reveil
        case position(PointGPS)
        case activite(Activite)
        /// Le boîtier répond, et la 12 V dit si la voiture est allumée.
        case boitier(allumee: Bool)
        case carplay(Bool)
        case demarrer(Trajet.Origine)
        case terminer
        /// Le temps passe sans nouveau point.
        case battement
    }

    public enum Effet: Equatable, Sendable {
        case gps(Bool)
        /// Nouveau trajet, ou heure de départ précisée.
        case debut(Trajet)
        case points(UUID, [PointGPS])
        case fin(Trajet)
        /// Ce n'était pas la voiture : il n'en reste rien.
        case abandon(UUID)
    }

    public struct Reglages: Codable, Equatable, Sendable {
        /// Arrêt quand on s'éloigne à pied, ou que la voiture s'éteint. Plus long que des courses de deux minutes.
        public var arretAPied: TimeInterval = 240
        /// Arrêt sans autre indice.
        public var arret: TimeInterval = 600
        /// L'iPhone se croit toujours en voiture : un bouchon à l'arrêt complet.
        public var arretEnVoiture: TimeInterval = 900
        /// Le boîtier voit la voiture allumée.
        public var arretAllumee: TimeInterval = 1800
        /// Sans aucun point GPS en roulant : un parking souterrain, ou un très long tunnel.
        public var silence: TimeInterval = 900
        public var silenceEnVoiture: TimeInterval = 2700
        public var verification: TimeInterval = 180
        public var verificationMax: TimeInterval = 600
        /// Après un refus net, les réveils suivants sont ignorés un moment.
        public var sourdine: TimeInterval = 900
        /// Sous cette distance, ce n'est qu'une manœuvre.
        public var distanceMin = 300.0
        public init() {}
    }

    private enum Indice: String, Codable { case raccourci, boitier, carplay, activite }
    /// Un seul suffit à reconnaître la voiture.
    private static let surs: Set<Indice> = [.raccourci, .boitier, .carplay]
    /// Le trajet part-il de là où la voiture était garée ?
    private enum Parking: String, Codable { case oui, probable, non, inconnu }

    private struct Arret: Codable {
        var depuis: Date
        var point: PointGPS
        var attente: [PointGPS] = []
        var relance: [PointGPS] = []
    }

    private struct Route: Codable {
        var trajet: Trajet
        var cumul = Cumul()
        var aRoule = false
        /// Le dernier point enregistré, et l'heure du dernier point reçu.
        var dernier: PointGPS?
        var vu: Date
        var arret: Arret?
        var indices: Set<Indice> = []
        var parking = Parking.inconnu
        var tropViteDepuis: Date?
        var tropVite = false
        /// Arrêts courts, comme ceux d'un bus.
        var haltes = 0
    }

    private enum Etat: Codable {
        case repos
        case verification(depuis: Date, points: [PointGPS])
        case route(Route)
    }

    public var reglages = Reglages()
    /// Là où le dernier trajet confirmé s'est arrêté.
    public var voiture: Position?
    public private(set) var derniereFin: Position?
    private var etat = Etat.repos
    private var filtre = FiltreGPS()
    private var activites: [Periode] = []
    private var allumee: (oui: Bool, date: Date)? {
        get { allumeeOui.flatMap { o in allumeeDate.map { (o, $0) } } }
        set { (allumeeOui, allumeeDate) = (newValue?.oui, newValue?.date) }
    }
    private var allumeeOui: Bool?
    private var allumeeDate: Date?
    private var carplay = false
    private var carplayFin: Date?
    private var sourd: Date?

    private struct Periode: Codable { var activite: Activite; var debut: Date }

    /// Au-dessus, c'est un véhicule. En dessous, peut-être quelqu'un à pied.
    static let roule = 2.5
    /// 160 km/h : la e-208 est bridée à 150.
    static let tropVite = 44.5

    public init(reglages: Reglages = Reglages()) { self.reglages = reglages }

    // MARK: Lecture

    public var enCours: Trajet? {
        guard case .route(let r) = etat else { return nil }
        var t = r.trajet
        t.bilan = r.cumul.bilan
        return t
    }
    public var dernierPoint: PointGPS? { if case .route(let r) = etat { r.arret?.attente.last ?? r.dernier } else { nil } }
    /// Le trajet est commencé, mais la voiture n'a pas encore bougé.
    public var attendLeDepart: Bool { if case .route(let r) = etat { !r.aRoule } else { false } }
    public var aLArret: Bool { if case .route(let r) = etat { !r.aRoule || r.arret != nil } else { true } }
    public var gpsUtile: Bool { if case .repos = etat { false } else { true } }
    /// Ce qu'iOS surveille entre deux trajets : la voiture garée, et l'endroit du dernier arrêt.
    public var zones: [Position] {
        guard let v = voiture else { return [derniereFin].compactMap { $0 } }
        guard let d = derniereFin, d.distance(v) > 100 else { return [v] }
        return [v, d]
    }

    // MARK: Entrée

    public mutating func recevoir(_ e: Evenement, _ date: Date) -> [Effet] {
        switch e {
        case .reveil: return reveiller(date)
        case .activite(let a): noter(a, date); return passer(date)
        case .boitier(let oui):
            let neuve = oui && !(allumee?.oui == true && date.timeIntervalSince(allumee!.date) < 3600)
            allumee = (oui, date)
            if oui, case .route(var r) = etat { r.indices.insert(.boitier); etat = .route(r) }
            return neuve ? reveiller(date, sur: true) : passer(date)
        case .carplay(let oui):
            guard carplay != oui else { return [] }
            carplay = oui
            carplayFin = oui ? nil : date
            if oui, case .route(var r) = etat { r.indices.insert(.carplay); etat = .route(r) }
            return oui ? reveiller(date, sur: true) : passer(date)
        case .demarrer(let origine): return demarrer(origine, date)
        case .terminer:
            guard case .route(let r) = etat else { return [] }
            return finir(r, le: r.arret?.depuis ?? r.dernier?.date ?? date, en: r.arret?.point ?? r.dernier, manquee: false)
        case .position(let p):
            guard gpsUtile, let p = filtre.garder(p) else { return [] }
            if case .verification(let depuis, let points) = etat { return verifier(depuis, points + [p], p.date) }
            guard case .route(let r) = etat else { return [] }
            return rouler(r, p)
        case .battement: return passer(date)
        }
    }

    /// Le dernier trajet vient d'être reconnu : la voiture est là où il s'est arrêté.
    public mutating func garer(_ p: Position?) { if let p { voiture = p } }

    // MARK: Activité

    private mutating func noter(_ a: Activite, _ date: Date) {
        if let d = activites.last, d.debut > date || d.activite == a { return }
        activites.append(Periode(activite: a, debut: date))
        if activites.count > 89 { activites.removeFirst(activites.count - 89) }
        guard a == .voiture, case .route(var r) = etat else { return }
        r.indices.insert(.activite)
        etat = .route(r)
    }

    private var activite: Activite? { activites.last?.activite }

    private func temps(_ ok: (Activite) -> Bool, de debut: Date, a fin: Date) -> TimeInterval {
        var t = 0.0
        for (i, p) in activites.enumerated() where ok(p.activite) {
            let s = i + 1 < activites.count ? activites[i + 1].debut : fin
            t += max(0, min(s, fin).timeIntervalSince(max(p.debut, debut)))
        }
        return t
    }

    private func allumeeRecemment(_ date: Date) -> Bool { allumee.map { $0.oui && date.timeIntervalSince($0.date) < 90 } ?? false }

    // MARK: Départ

    private mutating func reveiller(_ date: Date, sur: Bool = false) -> [Effet] {
        guard case .repos = etat else { return passer(date) }
        if !sur {
            if let s = sourd, date < s { return [] }
            if let p = activites.last, p.activite.aPied || p.activite == .velo, date.timeIntervalSince(p.debut) > 45 { return [] }
        }
        filtre = FiltreGPS()
        etat = .verification(depuis: date, points: [])
        return [.gps(true)]
    }

    private mutating func demarrer(_ origine: Trajet.Origine, _ date: Date) -> [Effet] {
        switch etat {
        case .route(var r):
            r.indices.insert(.raccourci)
            etat = .route(r)
            return []
        case .verification(_, let points): return partir(origine, date, points)
        case .repos:
            filtre = FiltreGPS()
            return [.gps(true)] + partir(origine, date, [])
        }
    }

    private mutating func verifier(_ depuis: Date, _ points: [PointGPS], _ date: Date) -> [Effet] {
        etat = .verification(depuis: depuis, points: points)
        func rapides(_ v: Double, _ dans: Int = 10) -> Int { points.suffix(dans).count { ($0.vitesse ?? 0) >= v } }
        if !allumeeRecemment(date), rapides(Self.tropVite, 20) >= 20 { return renoncer(sourdine: date) }
        let part = allumeeRecemment(date) || carplay ? rapides(3) >= 3
            : activite == .voiture ? rapides(4) >= 5
            // Sans l'activité, seule une vitesse hors de portée d'un vélo suffit.
            : activite == nil || activite == .inconnue || activite == .immobile ? rapides(9.5) >= 5 : false
        if part { return partir(.automatique, date, points) }
        return passer(date)
    }

    private mutating func renoncer(sourdine date: Date? = nil) -> [Effet] {
        etat = .repos
        if let date { sourd = date.addingTimeInterval(reglages.sourdine) }
        return [.gps(false)]
    }

    private mutating func partir(_ origine: Trajet.Origine, _ date: Date, _ points: [PointGPS]) -> [Effet] {
        var r = Route(trajet: Trajet(debut: date, origine: origine), vu: date)
        if origine != .automatique { r.indices.insert(.raccourci) }
        if allumeeRecemment(date) { r.indices.insert(.boitier) }
        if carplay { r.indices.insert(.carplay) }
        if activite == .voiture { r.indices.insert(.activite) }
        etat = .route(r)
        var effets: [Effet] = [.debut(r.trajet)]
        for p in points {
            guard case .route(let r) = etat else { break }
            effets += rouler(r, p)
        }
        return effets
    }

    /// La voiture bouge : le trajet commence au dernier point où elle ne bougeait pas.
    private mutating func bouger(_ r: inout Route, _ p: PointGPS) -> [PointGPS] {
        let immobile = r.dernier.flatMap { ($0.vitesse ?? 0) < Self.roule && p.date.timeIntervalSince($0.date) < 30 ? $0 : nil }
        let depart = immobile ?? p
        r.aRoule = true
        r.trajet.debut = depart.date
        r.trajet.depart = depart.position
        let ecart = voiture?.distance(depart.position)
        let dejaEnRoute = activites.last.map { $0.activite == .voiture && depart.date.timeIntervalSince($0.debut) > 30 } ?? false
        let pres = ecart.map { $0 <= 200 } ?? false
        r.trajet.debutManque = !pres && (immobile == nil || dejaEnRoute)
        r.parking = ecart.map { $0 <= 200 ? .oui : r.trajet.debutManque && $0 <= 2000 ? .probable : .non } ?? .inconnu
        r.dernier = nil
        return immobile.map { [$0, p] } ?? [p]
    }

    // MARK: En route

    private mutating func rouler(_ route: Route, _ p: PointGPS) -> [Effet] {
        var r = route
        r.vu = p.date
        let v = p.vitesse ?? r.dernier.map { $0.distance(p) / max(1, p.date.timeIntervalSince($0.date)) } ?? 0
        // L'activité arrive avec du retard : au-dessus de 16 km/h, ce n'est plus quelqu'un à pied.
        let aPied = activite?.aPied ?? false && v < 4.5
        guard r.aRoule else {
            guard v >= Self.roule, !aPied else { r.dernier = p; etat = .route(r); return passer(p.date) }
            let premiers = bouger(&r, p)
            let effets = [.debut(r.trajet)] + garder(&r, premiers)
            etat = .route(r)
            return effets
        }

        if v > Self.tropVite { r.tropViteDepuis = r.tropViteDepuis ?? p.date } else { r.tropViteDepuis = nil }
        if let t = r.tropViteDepuis, p.date.timeIntervalSince(t) >= 20, !r.indices.contains(.boitier) {
            if r.indices.isDisjoint(with: Self.surs) { return abandonner(r, p.date) }
            r.tropVite = true
        }

        var effets: [Effet] = []
        if var a = r.arret {
            a.relance = v >= Self.roule && !aPied ? a.relance + [p] : []
            let marche = temps(\.aPied, de: a.depuis, a: p.date) >= 20
            if v >= 5 && !aPied || a.relance.count >= 3 {
                let t = p.date.timeIntervalSince(a.depuis)
                if (8...75).contains(t) { r.haltes += 1 }
                // Ce qui a été fait à pied n'est pas un bout de route.
                effets += garder(&r, marche ? a.relance : a.attente + a.relance)
                r.arret = nil
            } else if a.relance.isEmpty, activite == .voiture, !marche, a.point.distance(p) > 60 {
                // Bouchon au pas : la voiture avance, même sous la vitesse d'un piéton.
                effets += garder(&r, a.attente + [p])
                r.arret = Arret(depuis: p.date, point: p)
            } else {
                if a.relance.isEmpty, p.date.timeIntervalSince(a.attente.last?.date ?? a.depuis) >= 10 || a.point.distance(p) > 15 { a.attente.append(p) }
                r.arret = a
            }
        } else {
            effets += garder(&r, [p])
            if v < Cumul.arret || aPied { r.arret = Arret(depuis: p.date, point: p) }
        }
        etat = .route(r)
        return effets + passer(p.date)
    }

    private func garder(_ r: inout Route, _ points: [PointGPS]) -> [Effet] {
        guard let d = points.last else { return [] }
        points.forEach { r.cumul.ajouter($0) }
        r.dernier = d
        return [.points(r.trajet.id, points)]
    }

    // MARK: Arrivée

    /// Ce que le temps qui passe change, à chaque point comme entre deux.
    private mutating func passer(_ date: Date) -> [Effet] {
        switch etat {
        case .repos: return []
        case .verification(let depuis, let points):
            let t = date.timeIntervalSince(depuis)
            if temps({ $0.aPied || $0 == .velo }, de: depuis, a: date) >= 45 { return renoncer() }
            let vehicule = points.last { ($0.vitesse ?? 0) >= 4 }.map { date.timeIntervalSince($0.date) < 60 } ?? false
            return t > (vehicule ? reglages.verificationMax : reglages.verification) ? renoncer() : []
        case .route(let r):
            guard r.aRoule else { return date.timeIntervalSince(r.trajet.debut) > reglages.arretEnVoiture ? abandonner(r) : [] }
            let velo = temps({ $0 == .velo }, de: r.trajet.debut, a: date)
            if velo >= 60, velo > temps({ $0 == .voiture }, de: r.trajet.debut, a: date), r.indices.isDisjoint(with: Self.surs) {
                return abandonner(r, date)
            }
            if let a = r.arret {
                return date.timeIntervalSince(a.depuis) >= patience(a.depuis, date) ? finir(r, le: a.depuis, en: a.point, manquee: false) : []
            }
            guard let d = r.dernier else { return [] }
            let silence = date.timeIntervalSince(r.vu)
            guard silence > FiltreGPS.trou else { return [] }
            let marche = temps(\.aPied, de: r.vu, a: date)
            let max = activite == .voiture ? reglages.silenceEnVoiture : reglages.silence
            return silence >= max || marche >= 45 && silence >= 180 ? finir(r, le: d.date, en: d, manquee: true) : []
        }
    }

    /// Combien de temps un arrêt peut durer sans couper le trajet.
    private func patience(_ depuis: Date, _ date: Date) -> TimeInterval {
        if temps(\.aPied, de: depuis, a: date) >= 45 { return reglages.arretAPied }
        if allumeeRecemment(date) { return reglages.arretAllumee }
        if let a = allumee, !a.oui, a.date >= depuis { return reglages.arretAPied }
        if let c = carplayFin, c >= depuis { return reglages.arretAPied }
        return activite == .voiture ? reglages.arretEnVoiture : reglages.arret
    }

    private mutating func finir(_ r: Route, le fin: Date, en p: PointGPS?, manquee: Bool) -> [Effet] {
        guard r.aRoule, let p, r.cumul.bilan.distance + r.cumul.bilan.distanceSansGPS >= reglages.distanceMin else { return abandonner(r) }
        var t = r.trajet
        t.fin = max(fin, t.debut)
        t.arrivee = p.position
        t.finManquee = manquee && (p.vitesse ?? 0) >= Self.roule
        t.bilan = r.cumul.bilan
        t.verdict = doute(r) ? .aConfirmer : .confirme
        derniereFin = p.position
        if t.verdict == .confirme { voiture = p.position }
        etat = .repos
        return [.fin(t), .gps(false)]
    }

    private func doute(_ r: Route) -> Bool {
        if !r.indices.isDisjoint(with: Self.surs) { return r.tropVite && !r.indices.contains(.boitier) }
        // Le trajet ne part pas de la voiture, ou rien ne dit que c'est un véhicule à moteur.
        if r.parking == .non || r.parking == .inconnu || !r.indices.contains(.activite) { return true }
        let d = r.cumul.bilan.distance
        // Aucun virage serré : des rails. Des haltes régulières : une ligne de bus.
        return d > 4000 && r.cumul.viragesSerres == 0 || r.haltes >= 6 && d / Double(r.haltes) < 650
    }

    private mutating func abandonner(_ r: Route, _ sourdine: Date? = nil) -> [Effet] { [.abandon(r.trajet.id)] + renoncer(sourdine: sourdine) }
}
