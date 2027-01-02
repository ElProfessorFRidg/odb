import Foundation
import Testing
@testable import VoltaCoeur

struct TrajetsTests {
    @Test func trajetNormalSansBoitier() throws {
        let t = Telephone()
        t.trajet()
        t.seGarer()
        #expect(t.trajets.count == 1 && t.e.enCours == nil && !t.gps)
        let r = try #require(t.trajets.first)
        #expect(r.verdict == .confirme && !r.finManquee && r.origine == .automatique)
        // Le GPS ne s'est allumé qu'après la sortie de la zone : ces mètres ne sont pas inventés.
        let debut = Telephone.parking.distance(r.depart!)
        #expect(debut < 600 && r.debutManque == (debut > 200))
        #expect(abs(r.bilan.distance + debut - t.vraie) < t.vraie * 0.02)
        #expect(abs(r.bilan.vitesseMax * 3.6 - 110) < 2)
        #expect((20...40).contains(r.bilan.tempsArret))
        #expect(r.bilan.coupures == 0 && r.bilan.energie == nil && r.bilan.consommation == nil)
        #expect(t.e.detecteur.voiture == r.arrivee)
        // La marche après la voiture n'est pas dans le tracé.
        #expect(t.points(r).allSatisfy { $0.date <= r.fin! })
        #expect(t.points(r).last!.distance(PointGPS(date: .now, position: r.arrivee!, precision: 0)) < 1)
    }

    @Test func gpsCoupeEntreDeuxTrajets() {
        let t = Telephone()
        t.trajet()
        t.seGarer(marche: 300, attente: 3600)
        let avant = t.gpsAllume
        t.activite(.marche)
        t.aPied(1800)
        t.activite(.immobile)
        t.arreter(20_000)
        #expect(t.gpsAllume == avant)
        #expect(t.trajets.count == 1)
    }

    @Test func leBoitierEviteLeDebutManque() throws {
        let t = Telephone()
        t.boitier = true
        t.envoyer(.boitier(allumee: true))
        #expect(t.gps)
        t.arreter(20)
        t.trajet()
        t.seGarer()
        let r = try #require(t.trajets.first)
        #expect(t.trajets.count == 1 && !r.debutManque && r.verdict == .confirme)
        #expect(abs(r.bilan.distance - t.vraie) < t.vraie * 0.01)
        let e = try #require(r.bilan.energie)
        // 0,4 kW par m/s : 0,4 kJ par mètre, soit 11,1 kWh pour 100 km.
        #expect(e.complete && e.recuperee == 0)
        #expect(abs(try #require(r.bilan.consommation) - 11.11) < 0.5)
        #expect(e.chargeDepart == 80 && e.chargeArrivee == 80)
    }

    @Test func boitierPerduEnRoute() throws {
        let t = Telephone()
        t.boitier = true
        t.envoyer(.boitier(allumee: true))
        t.arreter(5)
        t.rouler(70, 300)
        t.boitier = nil
        t.virage(90)
        t.rouler(70, 300)
        t.seGarer()
        let r = try #require(t.trajets.first)
        #expect(t.trajets.count == 1 && r.verdict == .confirme)
        #expect(abs(r.bilan.distance - t.vraie) < t.vraie * 0.01)
        // Des kWh pour la moitié du trajet : pas de consommation moyenne, pas de charge à l'arrivée.
        let e = try #require(r.bilan.energie)
        #expect(e.couverture < 0.6 && e.chargeDepart == 80 && e.chargeArrivee == nil && r.bilan.consommation == nil)
    }

    @Test func recuperation() throws {
        let d = Date(timeIntervalSinceReferenceDate: 0)
        let p = [20.0, 20, -10, -10].enumerated().map { PointEnergie(date: d + Double($0.offset) * 10, puissance: $0.element) }
        let b = try #require(BilanEnergie(p, de: d, a: d + 30))
        // 200 kJ, puis 66,7 kJ avant le passage à zéro, 16,7 kJ après, et 100 kJ.
        #expect(abs(b.utilisee * 3600 - 266.667) < 0.001)
        #expect(abs(b.recuperee * 3600 - 116.667) < 0.001)
        #expect(b.complete)
    }

    @Test(arguments: [false, true]) func bouchon(sansActivite: Bool) throws {
        let t = Telephone()
        t.sansActivite = sansActivite
        t.rouler(20, 12); t.virage(90); t.rouler(60, 120)
        for i in 0..<12 { t.arreter(i == 6 ? 420 : 50); t.rouler(i % 3 == 0 ? 7 : 14, 20) }
        t.rouler(70, 200)
        t.virage(90)
        t.seGarer()
        #expect(t.trajets.count == 1)
        let r = try #require(t.trajets.first)
        #expect((800...1100).contains(r.bilan.tempsArret))
        #expect(abs(r.bilan.distance + Telephone.parking.distance(r.depart!) - t.vraie) < t.vraie * 0.03)
    }

    @Test func tunnel() throws {
        let t = Telephone()
        t.rouler(20, 12); t.virage(90); t.rouler(80, 200)
        let avant = t.vraie
        t.capte = false
        t.rouler(80, 120, virage: 0.5)
        t.capte = true
        let sous = t.vraie - avant
        t.rouler(80, 200)
        t.virage(90)
        t.seGarer()
        #expect(t.trajets.count == 1)
        let r = try #require(t.trajets.first)
        #expect(r.bilan.coupures == 1 && abs(r.bilan.tempsSansGPS - 120) <= 2)
        // La distance du tunnel n'est pas ajoutée : l'app dit seulement qu'elle fait au moins la ligne droite.
        #expect(r.bilan.distanceSansGPS < sous && r.bilan.distanceSansGPS > sous * 0.9)
        #expect(abs(r.bilan.distance + Telephone.parking.distance(r.depart!) - (t.vraie - sous)) < t.vraie * 0.02)
        #expect(abs(r.vitesseMoyenne! * 3.6 - 77) < 5)
        #expect(t.points(r).filter(\.coupure).count == 1)
    }

    @Test func parkingSouterrain() throws {
        let t = Telephone()
        t.trajet()
        t.rouler(30, 20)
        t.capte = false
        t.rouler(10, 60)
        t.seGarer(marche: 240)
        #expect(t.trajets.count == 1)
        #expect(t.trajets.first?.finManquee == true && !t.gps)
    }

    @Test func gpsImprecis() throws {
        let t = Telephone()
        (t.precision, t.aberrants) = (28, 13)
        t.trajet()
        t.seGarer()
        #expect(t.trajets.count == 1)
        let r = try #require(t.trajets.first)
        #expect(abs(r.bilan.distance + Telephone.parking.distance(r.depart!) - t.vraie) < t.vraie * 0.06)
        #expect(r.bilan.vitesseMax * 3.6 < 115)
        #expect(t.points(r).allSatisfy { p in t.points(r).filter { $0.distance(p) < 300 }.count > 3 })
    }

    @Test func pauseCourte() throws {
        let t = Telephone()
        t.rouler(20, 12); t.virage(90); t.rouler(60, 200)
        t.arreter(5)
        let arret = t.position
        t.aPied(55, vers: 90)
        t.activite(.immobile); t.arreter(20)
        t.aPied(55, vers: 270)
        t.rouler(60, 200)
        t.virage(90)
        t.seGarer()
        #expect(t.trajets.count == 1)
        let r = try #require(t.trajets.first)
        #expect((120...160).contains(r.bilan.tempsArret))
        // Les pas jusqu'au magasin ne sont pas une route.
        #expect(!t.points(r).contains { p in abs(p.position.distance(arret) - 50) < 15 && (p.vitesse ?? 9) < 2 })
        #expect(abs(r.bilan.distance + Telephone.parking.distance(r.depart!) - t.vraie) < t.vraie * 0.02)
    }

    @Test func deuxTrajetsProches() throws {
        let t = Telephone()
        t.trajet()
        t.aPied(120, vers: 90); t.activite(.immobile); t.arreter(420); t.aPied(120, vers: 270)
        t.trajet()
        t.seGarer()
        #expect(t.trajets.count == 2)
        let (a, b) = (t.trajets[0], t.trajets[1])
        #expect(a.fin! < b.debut && a.verdict == .confirme && b.verdict == .confirme)
        #expect(a.arrivee!.distance(b.depart!) < 600)
    }

    @Test func minuit() throws {
        let t = Telephone()
        let jour = utc.startOfDay(for: t.maintenant).addingTimeInterval(J)
        t.maintenant = jour.addingTimeInterval(-300)
        t.trajet()
        t.seGarer()
        let r = try #require(t.trajets.first)
        #expect(t.trajets.count == 1 && r.debut < jour && r.fin! > jour)
        #expect(abs(r.duree - r.fin!.timeIntervalSince(r.debut)) < 0.01 && r.bilan.distance > 7000)
    }

    // MARK: Ce qui n'est pas la voiture

    @Test func aPiedNiAVelo() {
        for (kmh, a) in [(5.0, Activite.marche), (11, .course), (24, .velo)] {
            let t = Telephone()
            t.activite(a)
            t.vitesse = kmh / 3.6
            for _ in 0..<2400 { t.cap += 0.3; t.arreterSansFreiner() }
            #expect(t.trajets.isEmpty && t.e.enCours == nil, "\(a)")
        }
    }

    @Test func veloSansActivite() {
        let t = Telephone()
        t.sansActivite = true
        t.vitesse = 24 / 3.6
        for _ in 0..<2400 { t.arreterSansFreiner() }
        #expect(t.trajets.isEmpty && t.e.enCours == nil)
    }

    @Test func trainRapide() {
        let t = Telephone()
        t.position = Position(1.05, -30)
        t.rouler(290, 1800)
        t.seGarer()
        #expect(t.trajets.isEmpty && t.e.enCours == nil)
        #expect(t.e.detecteur.voiture == Telephone.parking)
    }

    @Test func trainRegionalEtBusAConfirmer() {
        let train = Telephone()
        train.position = Position(1.05, -30)
        for _ in 0..<3 { train.rouler(125, 400, virage: 0.05); train.arreter(60) }
        train.seGarer()
        #expect(train.trajets.map(\.verdict) == [.aConfirmer])

        // L'arrêt de bus est à 350 m de la voiture garée, rejoint à pied.
        let bus = Telephone()
        bus.aPied(270)
        bus.activite(.immobile); bus.arreter(200)
        bus.bus(9)
        bus.virage(90)
        bus.bus(3)
        bus.seGarer()
        #expect(bus.trajets.allSatisfy { $0.verdict == .aConfirmer })
        #expect(bus.e.detecteur.voiture == Telephone.parking, "La voiture n'a pas bougé")
    }

    /// La voiture est garée devant la gare ou l'arrêt de bus : le lieu de départ ne suffit plus.
    @Test func trainEtBusPrisJusteACoteDeLaVoiture() {
        let train = Telephone()
        for _ in 0..<3 { train.rouler(125, 400, virage: 0.05); train.arreter(60) }
        train.seGarer()
        #expect(train.trajets.map(\.verdict) == [.aConfirmer])
        let bus = Telephone()
        bus.bus(5); bus.virage(90); bus.bus(5)
        bus.seGarer()
        #expect(bus.trajets.map(\.verdict) == [.aConfirmer])
        #expect(bus.e.detecteur.voiture == Telephone.parking && train.e.detecteur.voiture == Telephone.parking)
    }

    @Test func premierTrajetSansVoitureConnue() throws {
        let t = Telephone(garee: false)
        t.trajet()
        t.seGarer()
        let r = try #require(t.trajets.first)
        #expect(r.verdict == .aConfirmer && t.e.detecteur.voiture == nil)
        t.e.garer(r.arrivee)
        t.trajet()
        t.seGarer()
        #expect(t.trajets.map(\.verdict) == [.aConfirmer, .confirme])
    }

    @Test func activiteRefusee() throws {
        let t = Telephone()
        t.sansActivite = true
        t.trajet()
        t.seGarer()
        #expect(t.trajets.map(\.verdict) == [.aConfirmer])
        #expect(t.e.enCours == nil && !t.gps)
    }

    @Test func manoeuvreDansLeParking() {
        let t = Telephone()
        t.boitier = true
        t.envoyer(.boitier(allumee: true))
        t.rouler(15, 20); t.arreter(5); t.rouler(10, 10)
        t.seGarer()
        #expect(t.trajets.isEmpty && t.e.enCours == nil && !t.gps)
    }

    @Test func chargeALaMaison() {
        let t = Telephone()
        t.boitier = true
        t.envoyer(.boitier(allumee: true))
        t.activite(.immobile)
        t.arreter(3600)
        #expect(t.trajets.isEmpty && !t.gps && t.gpsAllume < 200)
    }

    // MARK: Raccourcis

    /// iPhone plein en pleine route : l'app le dit, et rien ne se perd une fois la place revenue.
    @Test func disquePlein() throws {
        let t = Telephone()
        t.boitier = true
        t.rouler(50, 120)
        let pages = try #require(try t.base.lignes("PRAGMA page_count").first?.first?.nombre)
        _ = try t.base.lignes("PRAGMA max_page_count = \(Int(pages))")
        t.rouler(70, 300)
        #expect(t.e.erreur != nil)
        _ = try t.base.lignes("PRAGMA max_page_count = 1000000")
        t.rouler(50, 60)
        #expect(t.e.erreur == nil)
        t.arreter(5)
        t.seGarer()
        let r = try #require(t.trajets.first), p = t.points(r)
        #expect(t.trajets.count == 1 && zip(p, p.dropFirst()).allSatisfy { $1.date.timeIntervalSince($0.date) < 3 }, "Des points manquent")
        #expect(abs(r.bilan.distance - t.vraie) < t.vraie * 0.03 && r.bilan.energie?.complete == true)
    }

    @Test func raccourcis() throws {
        let t = Telephone(garee: false)
        t.sansActivite = true
        t.envoyer(.demarrer(.raccourci))
        #expect(t.gps && t.e.enCours != nil)
        t.arreter(60)
        #expect(t.e.detecteur.attendLeDepart)
        t.trajet()
        t.envoyer(.terminer)
        let r = try #require(t.trajets.first)
        #expect(!t.gps && r.origine == .raccourci && r.verdict == .confirme && !r.debutManque)
        #expect(abs(r.bilan.distance - t.vraie) < t.vraie * 0.01)
        // L'attente avant de rouler n'est pas du trajet.
        #expect(r.duree < 620)
    }

    @Test func raccourciEnRouteEtSansRouler() {
        let t = Telephone()
        t.rouler(20, 12); t.virage(90); t.rouler(60, 200)
        #expect(t.e.enCours != nil)
        t.envoyer(.demarrer(.raccourci))
        t.rouler(60, 100)
        t.seGarer()
        #expect(t.trajets.count == 1)
        t.envoyer(.demarrer(.raccourci))
        t.arreter(1200)
        #expect(t.trajets.count == 1 && t.e.enCours == nil && !t.gps)
    }

    // MARK: App tuée

    @Test func tueeEnRoutePuisRelancee() throws {
        let t = Telephone()
        t.rouler(20, 12); t.virage(90); t.rouler(80, 300)
        let id = try #require(t.e.enCours?.id)
        t.tuer()
        let avant = t.vraie
        t.rouler(80, 240)
        let perdus = t.vraie - avant
        t.relancer()
        #expect(t.e.enCours?.id == id && t.gps)
        t.rouler(80, 300)
        t.virage(90)
        t.seGarer()
        #expect(t.trajets.count == 1)
        let r = try #require(t.trajets.first)
        #expect(r.id == id && r.bilan.coupures == 1)
        #expect(abs(r.bilan.distanceSansGPS - perdus) < 150)
        #expect(abs(r.bilan.distance + Telephone.parking.distance(r.depart!) + r.bilan.distanceSansGPS - t.vraie) < t.vraie * 0.02)
    }

    @Test func tueeEnRouteEtRelanceeLeLendemain() throws {
        let t = Telephone()
        t.rouler(20, 12); t.virage(90); t.rouler(80, 300)
        let arret = t.maintenant
        t.tuer()
        t.rouler(80, 300)
        t.seGarer(attente: 40_000)
        t.relancer()
        #expect(t.e.enCours == nil)
        // Le réveil lance une vérification de trois minutes, pas plus.
        t.arreter(200)
        #expect(!t.gps)
        let r = try #require(t.trajets.first)
        #expect(t.trajets.count == 1 && r.finManquee)
        #expect(r.fin! <= arret && arret.timeIntervalSince(r.fin!) < 8)
        t.e.garer(t.position)
        t.trajet()
        t.seGarer()
        #expect(t.trajets.count == 2)
    }

    @Test func tueeALArret() throws {
        let t = Telephone()
        t.trajet()
        let fin = t.maintenant
        t.aPied(60)
        t.tuer()
        t.activite(.immobile)
        t.arreter(7200)
        t.relancer()
        let r = try #require(t.trajets.first)
        #expect(t.trajets.count == 1 && !r.finManquee && abs(r.fin!.timeIntervalSince(fin)) < 5)
    }

    @Test func detecteurPerduTrajetGarde() throws {
        let t = Telephone()
        t.rouler(20, 12); t.virage(90); t.rouler(80, 300)
        try t.base.ecrire("detecteur", "illisible")
        let b = t.base!
        let e = Enregistreur(b)
        #expect(e.enCours == nil)
        let r = try #require(try b.trajets().first)
        #expect(r.bilan.distance > 5000 && r.finManquee && r.verdict == .aConfirmer)
        #expect(try b.trajetsEnCours().isEmpty)
    }

    // MARK: Toujours vrai

    /// Mille journées au hasard : jamais deux trajets à la fois, jamais d'heure à l'envers, jamais de GPS oublié.
    @Test func auHasard() {
        var g = SystemRandomNumberGenerator.fixe(7)
        for _ in 0..<40 {
            let t = Telephone(garee: Bool.random(using: &g))
            t.sansActivite = Int.random(in: 0..<4, using: &g) == 0
            for _ in 0..<12 {
                switch Int.random(in: 0..<11, using: &g) {
                case 0: t.rouler(.random(in: 5...130, using: &g), .random(in: 5...300, using: &g), virage: .random(in: -3...3, using: &g))
                case 1: t.arreter(.random(in: 0...700, using: &g))
                case 2: t.aPied(.random(in: 5...400, using: &g))
                case 3: t.capte.toggle()
                case 4: t.boitier = [nil, true, false].randomElement(using: &g)!
                case 5: t.envoyer(.demarrer(.raccourci))
                case 6: t.envoyer(.terminer)
                case 7: t.envoyer(.carplay(.random(using: &g)))
                case 8: t.tuer(); t.arreter(.random(in: 0...2000, using: &g)); t.relancer()
                case 9: t.trajet()
                default: t.seGarer(attente: .random(in: 10...900, using: &g))
                }
            }
            t.capte = true
            t.boitier = nil
            t.envoyer(.carplay(false))
            t.seGarer(marche: 200, attente: 5000)
            #expect(t.e.enCours == nil && !t.gps)
            #expect(try! t.base.trajetsEnCours().isEmpty)
            let l = t.trajets
            for (a, b) in zip(l, l.dropFirst()) { #expect(a.fin! <= b.debut) }
            for r in l {
                let p = t.points(r)
                #expect(r.fin! >= r.debut && p.count > 1 && r.bilan.distance + r.bilan.distanceSansGPS >= 290)
                #expect(r.bilan.tempsArret <= r.duree + 1 && p.first!.date >= r.debut.addingTimeInterval(-0.01) && p.last!.date <= r.fin!.addingTimeInterval(0.01))
                #expect(r.bilan == BilanTrajet(p, energies: try! t.base.energies(r.id)))
            }
        }
    }
}

extension Telephone {
    /// Garde la vitesse et l'activité posées à la main.
    func arreterSansFreiner() { let v = vitesse; vitesse = v; uneSeconde() }
}

extension SystemRandomNumberGenerator {
    struct Fixe: RandomNumberGenerator {
        var g: UInt64
        mutating func next() -> UInt64 { g ^= g << 13; g ^= g >> 7; g ^= g << 17; return g }
    }
    static func fixe(_ g: UInt64) -> Fixe { Fixe(g: g) }
}

struct BaseTrajetsTests {
    func fichier() -> String { FileManager.default.temporaryDirectory.appendingPathComponent("volta-\(UUID()).sqlite").path }

    /// La base de la version 0.1.1 déjà installée, ouverte par celle-ci.
    @Test func migrationDepuisLaVersionInstallee() throws {
        let f = fichier()
        defer { for s in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: f + s) } }
        let m = Demo.faible.mesures(maintenant: T0, calendrier: utc), a = Alerte(date: T0, type: .faible, valeur: 12.1)
        var c = Carnet()
        c.remplacer(le: T0)
        try {
            let b = try Base(f, migrations: Array(Base.migrations.prefix(1)))
            try b.enregistrer(m)
            try b.enregistrer([a])
            try b.ecrire("carnet", c)
            try b.ecrire("seuils", Seuils())
        }()
        for _ in 0..<2 {
            let b = try Base(f)
            #expect(Set(try b.toutes()) == Set(m))
            #expect(try b.alertes() == [a])
            #expect(b.lire("carnet", Carnet.self) == c && b.lire("seuils", Seuils.self) == Seuils())
            try b.enregistrer(Trajet(debut: T0, fin: T0 + 60), points: [PointGPS(date: T0, position: Position(1, -30), precision: 5)])
        }
        #expect(try Base(f).trajets().count == 2)
    }

    @Test func pointsFidelesEtSuppressionAnnulable() throws {
        let b = try Base()
        let p = [PointGPS(date: T0, position: Position(1.2345678, -30.7654321), vitesse: 13.89, altitude: -4.25, precision: 4.75),
                 PointGPS(date: T0 + 60.5, position: Position(-1, 30), precision: 9, coupure: true)]
        let e = [PointEnergie(date: T0 + 1, puissance: -12.5, charge: 71.2, tension: 14.4)]
        let t = Trajet(debut: T0, fin: T0 + 61, usage: .pro)
        try b.enregistrer(t, points: p, energies: e)
        #expect(try b.trajets() == [t] && b.points(t.id) == p && b.energies(t.id) == e)
        try b.supprimerTrajet(t.id)
        #expect(try b.trajets().isEmpty)
        try b.supprimerTrajet(t.id, false)
        #expect(try b.trajets() == [t] && b.points(t.id) == p)
        try b.supprimerTrajet(t.id)
        try b.purgerTrajets()
        try b.supprimerTrajet(t.id, false)
        #expect(try b.trajets().isEmpty && b.points(t.id).isEmpty)
    }

    @Test func conservationEtToutEffacer() throws {
        let b = try Base()
        try b.enregistrer([v12(12.5, 0)])
        for j in 0..<5 { try b.enregistrer(Trajet(debut: T0 - Double(j) * J, fin: T0 - Double(j) * J + 60), points: [PointGPS(date: T0, position: Position(1, -30), precision: 5)]) }
        try b.enregistrer(Trajet(debut: T0 - 9 * J))
        try b.purgerTrajets(avant: T0 - 2.5 * J)
        #expect(try b.trajets().count == 3 && b.trajetsEnCours().count == 1)
        try b.effacerTousLesTrajets()
        #expect(try b.trajets().isEmpty && b.trajetsEnCours().isEmpty && b.toutes().count == 1)
    }

    @Test func remplacerEnUneFois() throws {
        let b = try Base()
        let t = (0..<2).map { Trajet(debut: T0 + Double($0) * 100, fin: T0 + Double($0) * 100 + 60) }
        for x in t { try b.enregistrer(x, points: [PointGPS(date: x.debut, position: Position(1, -30), precision: 5)]) }
        let un = Trajet(debut: T0, fin: T0 + 160)
        try b.remplacer(t.map(\.id), par: [(un, try t.flatMap { try b.points($0.id) }, [])])
        #expect(try b.trajets() == [un] && b.points(un.id).count == 2 && b.points(t[0].id).isEmpty)
    }
}

struct PresentationTrajetsTests {
    @Test func textes() {
        #expect(Textes.distance(846) == "850\u{00A0}m" && Textes.distance(12_449) == "12,4\u{00A0}km" && Textes.distance(143_200) == "143\u{00A0}km")
        #expect(Textes.duree(1990) == "33\u{00A0}min" && Textes.duree(3900) == "1\u{00A0}h\u{00A0}05" && Textes.duree(3599) == "1\u{00A0}h\u{00A0}00")
        #expect(Textes.vitesse(13.9) == "50\u{00A0}km/h" && Textes.consommation(nil) == "–" && Textes.consommation(15) == "15,0")
    }

    @Test func vignetteFaiteDeVraisPoints() {
        var pts = (0..<2000).map { i in PointGPS(date: T0 + Double(i), position: Position(1 + sin(Double(i) / 200) / 100, -30 + Double(i) / 50_000), vitesse: 9, precision: 5) }
        pts[900].coupure = true
        let v = Trace.vignette(pts), vrais = Set(pts.map(\.position))
        #expect(v.count == 2 && v.joined().count <= 55 && v.joined().count > 8 && v.joined().allSatisfy(vrais.contains))
        #expect(v[0].first == pts[0].position && v[0].last == pts[899].position && v[1].first == pts[900].position && v[1].last == pts[1999].position)
        // Rien ne s'écarte de la ligne de plus que demandé, et une ligne droite tient en deux points.
        #expect(Trace.alleger((0..<99).map { Position(1, -30 + Double($0) / 1000) }, ecart: 1) == [0, 98])
        #expect(Trace.vignette([]).isEmpty && Trace.vignette([pts[0]]).isEmpty)
    }

    @Test func demoCredible() throws {
        let j = DemoTrajets.creer(maintenant: T0, calendrier: utc)
        #expect(j.count > 30)
        for x in j {
            let t = x.trajet, b = t.bilan
            #expect(t.fin! < T0 && b.distance > 4000 && b.distance < 40_000 && b.vitesseMax < 33 && b.coupures == 0)
            if !x.energies.isEmpty { #expect((9...24).contains(try #require(b.consommation)), "\(b)") }
        }
        for (a, b) in zip(j, j.dropFirst()) { #expect(a.trajet.fin! < b.trajet.debut) }
        // Un arrêt appuyé à l’aller, pour montrer le repère. Pas un de plus.
        #expect(j.allSatisfy { (0...1).contains($0.trajet.bilan.freinages!) } && j.contains { $0.trajet.bilan.freinages == 1 })
        #expect(j.compactMap(\.trajet.bilan.energie?.part).allSatisfy { (0.02...0.45).contains($0) })
        #expect(DemoTrajets.lieux.lieu(en: j[0].trajet.depart)?.nom == "Maison")
        #expect(DemoTrajets.lieux.lieu(en: Position(0, 0)) == nil)
    }
}
