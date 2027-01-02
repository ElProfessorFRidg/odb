import Foundation
@testable import VoltaCoeur

/// Un iPhone inventé, dans une voiture inventée, sur des routes inventées au milieu de l'océan.
/// Il se comporte comme iOS le documente : réveils rares GPS coupé, un point par seconde GPS allumé, activité reconnue en retard.
final class Telephone {
    static let parking = Position(1, -30)

    let fichier = FileManager.default.temporaryDirectory.appendingPathComponent("trajets-\(UUID()).sqlite").path
    private(set) var base: Base!
    private(set) var e: Enregistreur!
    var reglages = Detecteur.Reglages()

    var maintenant = Date(timeIntervalSinceReferenceDate: 820_000_000)
    var position = Telephone.parking
    var cap = 0.0
    var vitesse = 0.0
    var altitude = 100.0
    /// Ce que la voiture a vraiment parcouru, pour comparer.
    var vraie = 0.0

    var gps = false
    /// Faux sous un tunnel ou dans un parking souterrain.
    var capte = true
    var precision = 5.0
    /// Un point sur tant est envoyé très loin.
    var aberrants = 0
    /// CoreMotion refusé ou absent.
    var sansActivite = false
    /// `nil` : pas de boîtier. Sinon, la voiture est-elle allumée ?
    var boitier: Bool?
    var puissance: (Double) -> Double = { 0.4 * $0 }
    var charge = 80.0

    private(set) var gpsAllume = 0
    private var vivant = true
    private var derniereZone: [Position] = []
    private var ancre = Telephone.parking
    private var activites: [(Activite, Date)] = []
    private var transmises = 0
    private var graine: UInt64 = 208

    init(garee: Bool = true) {
        ouvrir()
        if garee { e.garer(Self.parking) }
    }

    deinit { for s in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: fichier + s) } }

    private func ouvrir() {
        base = try! Base(fichier)
        e = Enregistreur(base, reglages: reglages)
        gps = e.detecteur.gpsUtile
    }

    var trajets: [Trajet] { try! base.trajets().reversed() }
    func points(_ t: Trajet) -> [PointGPS] { try! base.points(t.id) }

    private func hasard() -> Double {
        graine = graine &* 6364136223846793005 &+ 1442695040888963407
        return Double(graine >> 40) / Double(1 << 24) * 2 - 1
    }

    func envoyer(_ ev: Detecteur.Evenement) {
        for o in e.recevoir(ev, maintenant) { if case .gps(let oui) = o { gps = oui } }
    }

    // MARK: Le monde

    func activite(_ a: Activite) { if activites.last?.0 != a { activites.append((a, maintenant)) } }

    private func transmettre(retard: TimeInterval) {
        guard !sansActivite else { return }
        while transmises < activites.count, maintenant.timeIntervalSince(activites[transmises].1) >= retard {
            for o in e.recevoir(.activite(activites[transmises].0), activites[transmises].1) { if case .gps(let oui) = o { gps = oui } }
            transmises += 1
        }
    }

    private func deplacer(_ m: Double) {
        let r = cap * .pi / 180, degre = 111_195.0
        position = Position(position.latitude + m * cos(r) / degre, position.longitude + m * sin(r) / degre / cos(position.latitude * .pi / 180))
    }

    /// Une seconde passe.
    func uneSeconde() { seconde() }

    private func seconde() {
        maintenant += 1
        deplacer(vitesse)
        guard vivant else { return }
        if gps {
            gpsAllume += 1
            transmettre(retard: 20)
            let s = Int(maintenant.timeIntervalSinceReferenceDate)
            if capte {
                var p = position
                if aberrants > 0, s % aberrants == 0 { p = Position(p.latitude + 0.05 * hasard(), p.longitude + 0.05) }
                let f = precision / 2.5 / 111_195
                envoyer(.position(PointGPS(date: maintenant, position: Position(p.latitude + hasard() * f, p.longitude + hasard() * f),
                                           vitesse: max(0, vitesse + hasard() * 0.3), altitude: altitude + hasard() * 2, precision: precision * (1 + 0.2 * hasard()))))
            }
            if s % 15 == 0 { envoyer(.battement) }
            if let boitier, s % 3 == 0 {
                envoyer(.boitier(allumee: boitier))
                if boitier { e.energie(PointEnergie(date: maintenant, puissance: puissance(vitesse), charge: charge, energie: charge * 0.46, temperature: 21, tension: 14.4)) }
            }
        } else {
            // Sortie d'une zone surveillée, ou déplacement de 500 m.
            let sortie = e.detecteur.zones.contains { z in z.distance(position) > 200 && derniereZone.contains { $0.distance(z) < 1 } }
            derniereZone = e.detecteur.zones.filter { $0.distance(position) <= 200 }
            if sortie || ancre.distance(position) > 500 {
                ancre = position
                transmettre(retard: 20)
                envoyer(.reveil)
            }
        }
    }

    // MARK: Gestes

    /// Accélère ou freine à 2 m/s², puis garde la vitesse.
    func rouler(_ kmh: Double, _ duree: Int, virage: Double = 0, pente: Double = 0) {
        activite(.voiture)
        let cible = kmh / 3.6
        for _ in 0..<duree {
            vitesse += min(2, max(-2, cible - vitesse))
            cap += virage
            altitude += vitesse * pente
            vraie += vitesse
            seconde()
        }
    }

    func arreter(_ duree: Int) {
        while vitesse > 0 { rouler(0, 1) }
        for _ in 0..<duree { seconde() }
    }

    func aPied(_ duree: Int, vers c: Double = 90) {
        let avant = (cap, vitesse)
        (cap, vitesse) = (c, 1.3)
        activite(.marche)
        for _ in 0..<duree { seconde() }
        (cap, vitesse) = (avant.0, 0)
    }

    /// Sort du parking, traverse un bourg, prend une route, et se gare. Environ 9 km.
    func trajet() {
        rouler(20, 12)
        virage(90)
        rouler(50, 90)
        arreter(25)
        rouler(50, 40)
        virage(-90)
        rouler(80, 240)
        rouler(110, 60)
        virage(90)
        rouler(50, 60)
        arreter(0)
    }

    func virage(_ angle: Double) { rouler(22, 5); rouler(22, 5, virage: angle / 5) }

    /// Descend de voiture et s'en va : l'iPhone ne bouge plus ensuite.
    func seGarer(marche: Int = 90, attente: Int = 900) {
        if boitier == true { boitier = false }
        aPied(marche)
        activite(.immobile)
        for _ in 0..<attente { seconde() }
    }

    func bus(_ haltes: Int) {
        for _ in 0..<haltes { rouler(40, 40); arreter(20) }
    }

    /// iOS tue l'app sans prévenir.
    func tuer() { vivant = false; (e, base) = (nil, nil) }

    /// iOS la relance : elle relit l'activité des derniers jours, puis reprend.
    func relancer() {
        vivant = true
        ouvrir()
        transmises = 0
        transmettre(retard: 0)
        envoyer(.reveil)
        ancre = position
    }
}
