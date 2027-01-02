import AVFAudio
import CoreLocation
import CoreMotion
import Observation
import SwiftUI
import UIKit
import VoltaCoeur

/// Le choix de l'utilisateur. Rien n'est demandé à iOS tant que les trajets sont coupés.
struct ReglagesTrajets: Codable, Equatable {
    enum Conservation: Int, Codable, CaseIterable {
        case toujours = 0, troisAns = 36, unAn = 12, troisMois = 3
        var nom: String {
            switch self {
            case .toujours: "Toujours"
            case .troisAns: "3 ans"
            case .unAn: "1 an"
            case .troisMois: "3 mois"
            }
        }
        var limite: Date? { self == .toujours ? nil : Calendar.current.date(byAdding: .month, value: -rawValue, to: Date()) }
    }
    var actifs = false
    var conservation = Conservation.toujours
    /// Trois au maximum, la première en très grand.
    var enDirect = ValeurDirect.parDefaut

    init() {}

    /// Un réglage ajouté par une nouvelle version manque dans les anciens : les autres doivent rester.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        actifs = try c.decodeIfPresent(Bool.self, forKey: .actifs) ?? false
        conservation = (try? c.decodeIfPresent(Conservation.self, forKey: .conservation)) ?? .toujours
        enDirect = (try? c.decodeIfPresent([ValeurDirect].self, forKey: .enDirect)) ?? ValeurDirect.parDefaut
    }
}

/// Fait le lien entre iOS et le détecteur : réveils économes, GPS, activité, boîtier. Toute décision est prise dans le cœur, qui est testé.
@MainActor @Observable
final class Suivi: NSObject {
    enum Acces { case aDemander, refuse, enUtilisation, approximatif, toujours }

    private let magasin: Magasin
    private let liaison: Liaison
    private let enregistreur: Enregistreur
    /// Absent en démo : elle ne touche ni au GPS ni aux autorisations.
    @ObservationIgnored private var gestionnaire: CLLocationManager?
    @ObservationIgnored private let capteur = CMMotionActivityManager()
    @ObservationIgnored private var session: Any?
    @ObservationIgnored private var battement: Task<Void, Never>?
    @ObservationIgnored private var gpsDepuis = Date.distantPast
    @ObservationIgnored private let direct = EnDirect()
    @ObservationIgnored private var derniereLecture: PointEnergie?

    private(set) var reglages = ReglagesTrajets()
    private(set) var acces = Acces.aDemander
    private(set) var mouvementRefuse = false
    private(set) var gps = false
    private(set) var enCours: Trajet?
    private(set) var vitesse: Double?
    @ObservationIgnored private var dateVitesse: Date?
    /// Le plus récent en premier.
    private(set) var trajets: [Trajet] = []
    private(set) var lieux: [Lieu] = []
    /// Le dernier changement du carnet, tant qu'il peut se reprendre.
    private(set) var reprise: Reprise?
    private(set) var communes: Communes?

    struct Reprise: Identifiable {
        let id = UUID()
        let texte: String
        let annuler: () -> Void
        var oublier: () -> Void = {}
    }

    var base: Base { magasin.base }

    init(_ magasin: Magasin, _ liaison: Liaison) {
        (self.magasin, self.liaison) = (magasin, liaison)
        var r = Detecteur.Reglages()
        if let a = magasin.options.arret { (r.arretAPied, r.arret, r.arretEnVoiture, r.arretAllumee) = (a, a, a, a) }
        enregistreur = Enregistreur(magasin.base, reglages: r)
        super.init()
        if magasin.demo {
            reglages.actifs = magasin.options.demo != .vide
            acces = .toujours
            if reglages.actifs { inventer() }
        } else {
            reglages = magasin.base.lire("trajets") ?? ReglagesTrajets()
            try? magasin.base.purgerTrajets(avant: reglages.conservation.limite)
        }
        relire()
        enCours = enregistreur.enCours
        liaison.surVoiture = { [weak self] in self?.envoyer(.boitier(allumee: $0)) }
        liaison.surEnergie = { [weak self] in
            self?.enregistreur.energie($0)
            if !$0.eteinte { self?.derniereLecture = $0 }
        }
        liaison.surReleve = { [weak self] in self?.publier() }
        if reglages.actifs, !magasin.demo { demarrer() }
        if reglages.actifs || !trajets.isEmpty { chargerCommunes() }
        completer()
        if !magasin.demo {
            direct.reprendre(enCours)
            publier()
        }
    }

    /// Les trajets d'une version plus ancienne n'ont pas leurs freinages.
    private func completer() {
        guard trajets.contains(where: { $0.bilan.freinages == nil }) else { return }
        let b = base
        Task { if await Task.detached(priority: .utility, operation: { (try? b.compterFreinages()) ?? false }).value { relire() } }
    }

    private func chargerCommunes() {
        guard communes == nil, let u = Bundle.main.url(forResource: "communes", withExtension: "txt") else { return }
        Task {
            let c = await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: u)).map { Communes($0) } }.value
            withAnimation(.smooth) { communes = c }
        }
    }

    var actif: Bool { reglages.actifs }
    /// Ce qui empêche un trajet de démarrer tout seul.
    var bloque: Bool { actif && acces != .toujours }
    var attendLeDepart: Bool { enregistreur.detecteur.attendLeDepart }
    /// La base n'a pas pu écrire, le plus souvent parce que l'iPhone est plein.
    private(set) var erreur: String?

    /// Le carnet de la démo, et au besoin un trajet qui roule encore.
    private func inventer() {
        for j in DemoTrajets.creer(aConfirmer: magasin.options.trajet == .aConfirmer) { try? magasin.base.enregistrer(j.trajet, points: j.points, energies: j.energies) }
        for l in DemoTrajets.lieux { try? magasin.base.enregistrer(l) }
        guard magasin.options.trajet == .enCours, let j = DemoTrajets.creer().last(where: { !$0.energies.isEmpty }) else { return }
        let p = j.points.prefix(j.points.count * 2 / 3), ecart = Date().timeIntervalSince(p.last!.date)
        enregistreur.recevoir(.demarrer(.raccourci), p[0].date + ecart)
        for var q in p {
            q.date += ecart
            enregistreur.recevoir(.position(q), q.date)
        }
        vitesse = p.last?.vitesse
    }

    private func relire() {
        trajets = (try? magasin.base.trajets()) ?? []
        lieux = (try? magasin.base.lieux()) ?? []
    }

    // MARK: Autorisations

    /// Demandées ici, au moment où l'utilisateur active les trajets. L'une après l'autre : iOS n'en montre qu'une à la fois.
    func activer() async {
        reglages.actifs = true
        try? magasin.base.ecrire("trajets", reglages)
        guard !magasin.demo else { return }
        chargerCommunes()
        demarrer()
        guard let g = gestionnaire else { return }
        if g.authorizationStatus == .notDetermined {
            g.requestWhenInUseAuthorization()
            while g.authorizationStatus == .notDetermined { try? await Task.sleep(for: .milliseconds(300)) }
        }
        if g.authorizationStatus == .authorizedWhenInUse {
            g.requestAlwaysAuthorization()
            await finDeQuestion()
        }
        if CMMotionActivityManager.isActivityAvailable(), CMMotionActivityManager.authorizationStatus() == .notDetermined {
            _ = await lireActivites(depuis: Date().addingTimeInterval(-60))
        }
        actualiser()
        demarrer()
    }

    /// Une question d'iOS rend l'app inactive : on attend qu'elle redevienne active.
    private func finDeQuestion() async {
        try? await Task.sleep(for: .seconds(1))
        while UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .milliseconds(300)) }
    }

    func desactiver() {
        if enCours != nil { terminer() }
        reglages.actifs = false
        try? magasin.base.ecrire("trajets", reglages)
        arreter()
        publier()
    }

    func garder(_ c: ReglagesTrajets.Conservation) {
        reglages.conservation = c
        try? magasin.base.ecrire("trajets", reglages)
        try? magasin.base.purgerTrajets(avant: c.limite)
        reprise = nil
        relire()
    }

    /// L'utilisateur a pu changer une autorisation dans les réglages d'iOS.
    func actualiser() {
        guard let g = gestionnaire else { return }
        acces = switch g.authorizationStatus {
        case .notDetermined: .aDemander
        case .authorizedAlways: g.accuracyAuthorization == .fullAccuracy ? .toujours : .approximatif
        case .authorizedWhenInUse: g.accuracyAuthorization == .fullAccuracy ? .enUtilisation : .approximatif
        default: .refuse
        }
        mouvementRefuse = [.denied, .restricted].contains(CMMotionActivityManager.authorizationStatus())
    }

    // MARK: Réveils

    private func demarrer() {
        if gestionnaire == nil {
            let g = CLLocationManager()
            g.delegate = self
            g.activityType = .automotiveNavigation
            g.desiredAccuracy = kCLLocationAccuracyBest
            g.pausesLocationUpdatesAutomatically = false
            gestionnaire = g
        }
        actualiser()
        guard acces == .toujours || acces == .enUtilisation else { return }
        if #available(iOS 18, *), acces == .toujours, session == nil { session = CLServiceSession(authorization: .always) }
        surveiller()
        if enregistreur.detecteur.gpsUtile, !gps { reprendre() }
    }

    private func arreter() {
        guard let g = gestionnaire else { return }
        allumer(false)
        g.stopMonitoringSignificantLocationChanges()
        g.stopMonitoringVisits()
        g.monitoredRegions.forEach(g.stopMonitoring)
        session = nil
        gestionnaire = nil
    }

    /// Entre deux trajets, iOS ne réveille l'app que si l'iPhone quitte la voiture garée, ou se déplace vraiment. Le GPS reste coupé.
    private func surveiller() {
        guard let g = gestionnaire, acces == .toujours else { return }
        g.startMonitoringSignificantLocationChanges()
        g.startMonitoringVisits()
        let zones = enregistreur.detecteur.zones.map { CLCircularRegion(center: $0.coordonnees, radius: 120, identifier: "volta \($0.latitude) \($0.longitude)") }
        let voulues = Set(zones.map(\.identifier))
        for r in g.monitoredRegions where !voulues.contains(r.identifier) { g.stopMonitoring(for: r) }
        let posees = Set(g.monitoredRegions.map(\.identifier))
        for z in zones where !posees.contains(z.identifier) {
            (z.notifyOnExit, z.notifyOnEntry) = (true, false)
            g.startMonitoring(for: z)
        }
    }

    /// À l'ouverture, une seule position suffit à voir si un trajet a commencé sans réveiller l'app.
    func premierPlan(_ oui: Bool) {
        guard oui else { sauver(); publier(); return }
        guard actif, let g = gestionnaire else { return }
        demarrer()
        publier()
        montrer(permis: true)
        if !gps, acces == .toujours || acces == .enUtilisation { g.requestLocation() }
    }

    /// iOS a relancé l'app pendant un trajet : elle relit ce que l'iPhone a noté entre-temps, puis continue ou termine.
    private func reprendre() {
        brievement { [self] in
            await rattraper(depuis: enregistreur.detecteur.dernierPoint?.date ?? Date().addingTimeInterval(-900))
            envoyer(.battement)
            if enregistreur.detecteur.gpsUtile { allumer(true) }
        }
    }

    private func reveiller() {
        guard actif, !gps else { return }
        brievement { [self] in
            await rattraper(depuis: Date().addingTimeInterval(-900))
            envoyer(.reveil)
        }
    }

    /// Le temps de décider, même si iOS voulait déjà suspendre l'app.
    private func brievement(_ f: @escaping @MainActor () async -> Void) {
        Task {
            var fond = UIBackgroundTaskIdentifier.invalid
            @MainActor func finir() {
                if fond != .invalid { UIApplication.shared.endBackgroundTask(fond) }
                fond = .invalid
            }
            fond = UIApplication.shared.beginBackgroundTask { finir() }
            await f()
            finir()
        }
    }

    // MARK: Activité

    private func rattraper(depuis d: Date) async {
        for (a, date) in await lireActivites(depuis: d) { envoyer(.activite(a), date) }
    }

    /// iOS garde sept jours d'activité, même app fermée. C'est aussi cette lecture qui demande l'autorisation la première fois.
    private func lireActivites(depuis d: Date) async -> [(Activite, Date)] {
        guard CMMotionActivityManager.isActivityAvailable() else { return [] }
        return await withCheckedContinuation { k in
            capteur.queryActivityStarting(from: d, to: Date(), to: .main) { l, _ in
                k.resume(returning: (l ?? []).compactMap { a in Self.traduire(a).map { ($0, a.startDate) } })
            }
        }
    }

    private nonisolated static func traduire(_ a: CMMotionActivity) -> Activite? {
        guard a.confidence != .low else { return nil }
        // À un feu, « en voiture » et « immobile » sont vrais en même temps : la voiture l'emporte.
        return a.automotive ? .voiture : a.cycling ? .velo : a.running ? .course : a.walking ? .marche : a.stationary ? .immobile : .inconnue
    }

    // MARK: GPS

    private func allumer(_ oui: Bool) {
        guard gps != oui else { return }
        gps = oui
        (vitesse, dateVitesse) = (nil, nil)
        liaison.suivre(oui)
        battement?.cancel()
        guard let g = gestionnaire else { return }
        g.allowsBackgroundLocationUpdates = oui
        guard oui else {
            g.stopUpdatingLocation()
            // Les prochains réveils se mesurent depuis ici.
            if let p = g.location { try? magasin.base.ecrire("ancre", Position(p.coordinate)) }
            capteur.stopActivityUpdates()
            surveiller()
            return
        }
        gpsDepuis = Date()
        g.startUpdatingLocation()
        if CMMotionActivityManager.isActivityAvailable() {
            capteur.startActivityUpdates(to: .main) { [weak self] a in
                guard let a, let t = Self.traduire(a) else { return }
                MainActor.assumeIsolated { self?.envoyer(.activite(t), a.startDate) }
            }
        }
        battement = Task { [weak self] in
            while !Task.isCancelled {
                self?.battre()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    private func battre() {
        // Dans un tunnel, la dernière vitesse ne dit plus rien.
        if let d = dateVitesse, Date().timeIntervalSince(d) > 30 { (vitesse, dateVitesse) = (nil, nil) }
        envoyer(.carplay(AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .carAudio }))
        envoyer(.battement)
    }

    // MARK: Trajets

    private func envoyer(_ e: Detecteur.Evenement, _ date: Date = Date()) {
        guard actif else { return }
        for o in enregistreur.recevoir(e, date) {
            switch o {
            case .gps(let oui): allumer(oui)
            case .debut: break
            case .abandon: direct.finir(nil)
            case .fin(let t):
                direct.finir(t)
                withAnimation(.snappy) { trajets = ([t] + trajets).sorted { $0.debut > $1.debut } }
                surveiller()
            }
        }
        if erreur != enregistreur.erreur { withAnimation(.snappy) { erreur = enregistreur.erreur } }
        let t = enregistreur.enCours
        if t?.id != enCours?.id {
            withAnimation(.snappy) { enCours = t }
            publier()
        } else { enCours = t }
        montrer()
    }

    /// L'activité en direct. iOS ne la laisse commencer que si l'app est ouverte, ou depuis l'action Raccourcis.
    private func montrer(permis: Bool? = nil) {
        guard !magasin.demo, let t = enCours else { return }
        let permis = permis ?? (UIApplication.shared.applicationState == .active)
        let l = derniereLecture.flatMap { Date().timeIntervalSince($0.date) < 30 ? $0 : nil }
        direct.montrer(TrajetEnDirect.ContentState(debut: t.debut, enAttente: attendLeDepart, vitesse: vitesse.map { ($0 * 3.6).rounded() }, distance: (t.bilan.distance / 100).rounded() * 100,
                                                   puissance: l?.puissance?.rounded(), charge: l?.charge?.rounded()), reglages.enDirect, permis: permis)
    }

    func afficher(_ v: [ValeurDirect]) {
        reglages.enDirect = v
        try? base.ecrire("trajets", reglages)
    }

    /// Le widget ne lit pas la base : l'app lui laisse un résumé, si la signature permet de partager un dossier.
    func publier() {
        guard !magasin.demo else { return }
        let c = magasin.derniere(.charge), a = Affichage12V(magasin.bilan)
        // « En charge » ne vaut que quelques minutes : le widget ne le dit pas.
        let repos = a == .inconnu || a == .enCharge ? nil : magasin.bilan.derniereAuRepos?.date
        Resume(charge: c?.valeur, dateCharge: c?.date, mot12V: repos == nil ? nil : a.mot, finMot: repos?.addingTimeInterval(magasin.seuils.joursInconnu), trajetEnCours: enCours != nil, actif: actif).ecrire()
    }

    func terminer() { envoyer(.terminer) }

    /// L'action Raccourcis et le bouton du widget. iOS lance l'app sans l'ouvrir.
    func demarrerDepuisUnRaccourci() throws {
        guard actif else { throw ErreurTrajet.inactifs }
        guard [.toujours, .enUtilisation].contains(acces) else { throw ErreurTrajet.position }
        envoyer(.demarrer(.raccourci))
        montrer(permis: true)
    }
    func sauver() { enregistreur.sauver() }

    /// « C'était la e-208 ? »
    func confirmer(_ t: Trajet, _ oui: Bool) {
        guard oui else { supprimer(t); return }
        var n = t
        n.verdict = .confirme
        modifier(n)
        // La voiture est garée là où s'arrête le dernier trajet reconnu.
        if trajets.first(where: { $0.verdict == .confirme })?.id == t.id { enregistreur.garer(t.arrivee); surveiller() }
    }

    func modifier(_ t: Trajet) {
        try? magasin.base.enregistrer(t)
        if let i = trajets.firstIndex(where: { $0.id == t.id }) { trajets[i] = t }
    }

    func supprimer(_ t: Trajet) {
        retenir(nil)
        try? base.supprimerTrajet(t.id)
        trajets.removeAll { $0.id == t.id }
        retenir(Reprise(texte: "Trajet supprimé", annuler: { [weak self] in try? self?.base.supprimerTrajet(t.id, false) }, oublier: { [weak self] in try? self?.base.effacerTrajet(t.id) }))
    }

    /// Un seul changement se reprend à la fois : le précédent devient définitif.
    private func retenir(_ r: Reprise?) {
        reprise?.oublier()
        reprise = r
    }

    func annuler() {
        reprise?.annuler()
        reprise = nil
        relire()
    }

    func oublierReprise() { retenir(nil) }

    private func remplacer(_ anciens: [TrajetComplet], par nouveaux: [TrajetComplet], _ texte: String) {
        func echanger(_ a: [TrajetComplet], _ b: [TrajetComplet]) throws { try base.remplacer(a.map(\.trajet.id), par: b.map { ($0.trajet, $0.points, $0.energies) }) }
        guard (try? echanger(anciens, nouveaux)) != nil else { return }
        relire()
        retenir(Reprise(texte: texte, annuler: { try? echanger(nouveaux, anciens) }))
    }

    func fusionner(_ a: Trajet, _ b: Trajet) {
        guard let x = try? base.complet(a), let y = try? base.complet(b) else { return }
        withAnimation(.snappy) { remplacer([x, y], par: [x.fusionner(y)], "Trajets fusionnés") }
    }

    func couper(_ c: TrajetComplet, a date: Date) {
        // « Pro » ou « Oui » ont pu être choisis depuis que les points ont été lus.
        var c = c
        c.trajet = trajets.first { $0.id == c.trajet.id } ?? c.trajet
        guard let parts = c.couper(a: date) else { return }
        withAnimation(.snappy) { remplacer([c], par: [parts.0, parts.1], "Trajet coupé") }
    }

    /// Les trajets juste avant et juste après, le même jour : les seuls qu'on a une raison de réunir.
    func voisins(_ t: Trajet) -> (avant: Trajet?, apres: Trajet?) {
        guard let i = trajets.firstIndex(where: { $0.id == t.id }) else { return (nil, nil) }
        func proche(_ a: Trajet, _ b: Trajet) -> Bool { b.debut.timeIntervalSince(a.fin ?? a.debut) < 6 * 3600 }
        return (i + 1 < trajets.count && proche(trajets[i + 1], t) ? trajets[i + 1] : nil, i > 0 && proche(t, trajets[i - 1]) ? trajets[i - 1] : nil)
    }

    func complet(_ t: Trajet) async -> TrajetComplet? {
        let b = base
        return await Task.detached(priority: .userInitiated) { try? b.complet(t) }.value
    }

    /// Ceux d'une sauvegarde qui ne sont pas déjà là.
    func importer(_ s: Sauvegarde) throws -> Int {
        let connus = Set(trajets.map(\.id)), nouveaux = (s.trajets ?? []).filter { !connus.contains($0.trajet.id) }
        try base.remplacer([], par: nouveaux.map { ($0.trajet, $0.points, $0.energies) })
        for l in s.lieux ?? [] { try base.enregistrer(l) }
        relire()
        if !trajets.isEmpty { chargerCommunes() }
        completer()
        return nouveaux.count
    }

    // MARK: Lieux

    /// Renomme le lieu qui contient cette position, ou en crée un. Un nom vide le retire.
    func nommer(_ p: Position, _ nom: String) {
        let n = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        var l = lieux.lieu(en: p) ?? Lieu(nom: n, position: p)
        l.nom = n
        if n.isEmpty { try? base.supprimerLieu(l.id) } else { try? base.enregistrer(l) }
        withAnimation(.snappy) { lieux = (try? base.lieux()) ?? [] }
    }

    func toutEffacer() {
        if enCours != nil { envoyer(.terminer) }
        // Le GPS peut chercher un trajet qui n'a pas encore commencé. Son arrêt note une dernière position : elle part aussi.
        allumer(false)
        try? magasin.base.effacerTousLesTrajets()
        enregistreur.oublier()
        try? magasin.base.oublier("ancre")
        reprise = nil
        relire()
        surveiller()
        publier()
    }

    /// Le nom choisi par l'utilisateur, sinon la commune, cherchée dans la liste de l'app.
    func nom(_ p: Position?) -> String? { lieux.lieu(en: p)?.nom ?? communes?.nom(p) }
}

extension Position {
    var coordonnees: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    init(_ c: CLLocationCoordinate2D) { self.init(c.latitude, c.longitude) }
}

// Le gestionnaire appelle sur la file principale, où il est créé.
extension Suivi: @preconcurrency CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ g: CLLocationManager) {
        actualiser()
        if actif, acces == .toujours || acces == .enUtilisation { demarrer() }
    }

    func locationManager(_ g: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        guard gps else {
            // iOS rend aussitôt la dernière position connue quand la surveillance démarre : sans vrai déplacement, rien à vérifier.
            guard let d = l.last else { return }
            let p = Position(d.coordinate), ancre: Position? = magasin.base.lire("ancre")
            let roule = d.speed > 4 && abs(d.timestamp.timeIntervalSinceNow) < 30
            guard roule || ancre.map({ $0.distance(p) > 200 }) ?? true else { return }
            try? magasin.base.ecrire("ancre", p)
            if roule || ancre != nil { reveiller() }
            return
        }
        // Une position gardée en mémoire par iOS daterait d'avant le départ.
        for x in l where x.timestamp >= gpsDepuis.addingTimeInterval(-3) {
            if x.speed >= 0 {
                (vitesse, dateVitesse) = (x.speed, x.timestamp)
                liaison.vitesseGPS(x.speed)
            }
            envoyer(.position(PointGPS(date: x.timestamp, position: Position(x.coordinate), vitesse: x.speed >= 0 ? x.speed : nil,
                                       altitude: x.verticalAccuracy > 0 ? x.altitude : nil, precision: x.horizontalAccuracy)), x.timestamp)
        }
    }

    func locationManager(_ g: CLLocationManager, didExitRegion r: CLRegion) { reveiller() }
    func locationManager(_ g: CLLocationManager, didVisit v: CLVisit) { if v.departureDate != .distantFuture { reveiller() } }
    /// Une erreur passagère n'arrête pas le trajet : le détecteur décide selon le silence.
    func locationManager(_ g: CLLocationManager, didFailWithError e: Error) {}
}
