import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import Testing
@testable import VoltaCoeur

/// Totaux, retouches, exports et sauvegarde des trajets. Toutes les routes sont inventées, au milieu de l'océan.
struct CarnetTrajetsTests {
    /// Une ligne droite vers l'est, puis un arrêt, puis la suite.
    private func route(_ debut: Date = T0, metres: Double = 6000, pause: Int = 0, depart: Position = Position(1, -30), energie: Bool = true) -> TrajetComplet {
        var p: [PointGPS] = [], t = debut, x = 0.0
        func poser(_ v: Double) { p.append(PointGPS(date: t, position: Position(depart.latitude, depart.longitude + x / 111_178), vitesse: v, altitude: 100, precision: 5)) }
        poser(0)
        while x < metres {
            t += 1; x += 15; poser(15)
            if x == metres / 2 { for _ in 0..<pause { t += 1; poser(0) } }
        }
        t += 1; poser(0)
        let e = energie ? stride(from: 0, through: t.timeIntervalSince(debut), by: 2).map { PointEnergie(date: debut + $0, puissance: 8.1, charge: 70, energie: 32, temperature: 15, tension: 14.4) } : []
        var r = Trajet(debut: debut, fin: t, verdict: .confirme, depart: p[0].position, arrivee: p.last!.position)
        r.resumer(p, e)
        return TrajetComplet(r, p, e)
    }

    private func nom(_ p: Position?) -> String? { nil }

    // MARK: Énergie et arrêts

    /// Deux minutes et demie de courses, contact coupé : le reste du trajet a été lu, sa consommation reste vraie.
    @Test func unArretNonLuNEffacePasLEnergie() throws {
        let plein = route(metres: 12_000, pause: 150), debut = plein.trajet.debut
        let arret = plein.points.filter { $0.vitesse == 0 }.dropFirst().dropLast().map(\.date)
        let lues = plein.energies.filter { !(arret[0]...arret.last!).contains($0.date) }
        let b = BilanTrajet(plein.points, energies: lues), e = try #require(b.energie)
        #expect(e.complete && e.couverture < 1 && b.consommation != nil && e.part != nil, "\(e.couverture)")
        // Un quart d'heure non lu : le chauffage a pu tourner. Sauf si le boîtier a vu la voiture éteinte.
        let long = route(metres: 12_000, pause: 900), pause = long.points.filter { $0.vitesse == 0 }.dropFirst().dropLast().map(\.date)
        let trouees = long.energies.filter { !(pause[0]...pause.last!).contains($0.date) }
        #expect(BilanTrajet(long.points, energies: trouees).consommation == nil)
        let eteinte = PointEnergie(date: pause[20], tension: 12.6)
        #expect(eteinte.eteinte && BilanTrajet(long.points, energies: trouees + [eteinte]).consommation != nil)
        // La même absence en roulant manque vraiment.
        let route = plein.energies.filter { !(debut + 20...debut + 170).contains($0.date) }
        #expect(BilanTrajet(plein.points, energies: route).consommation == nil)
    }

    /// Réunis, deux trajets lus en entier gardent leur énergie : rien n'a été dépensé entre les deux.
    @Test func fusionnerGardeLEnergie() throws {
        let a = route(), b = route(T0 + 3600, depart: a.points.last!.position), f = a.fusionner(b).trajet.bilan
        let e = try #require(f.energie), x = a.trajet.bilan.energie!, y = b.trajet.bilan.energie!
        #expect(e.complete && abs(e.utilisee - x.utilisee - y.utilisee) < 1e-6)
        #expect(abs((f.consommation ?? 0) - (a.trajet.bilan.consommation ?? 1)) < 0.2)
        // Repartie d'ailleurs, la voiture a roulé sans être lue.
        let loin = route(T0 + 3600, depart: Position(1, -29))
        #expect(a.fusionner(loin).trajet.bilan.consommation == nil)
    }

    /// Les heures affichées, la durée et les totaux disent la même chose.
    @Test func dureesEtHeuresSAccordent() {
        var a = Trajet(debut: T0 + 50, fin: T0 + 50 + 13 * 60 + 20), b = Trajet(debut: T0 + 3605, fin: T0 + 3600 + 13 * 60 + 40)
        (a.verdict, b.verdict) = (.confirme, .confirme)
        #expect(a.dureeAffichee == 14 * 60 && b.dureeAffichee == 13 * 60)
        var t = Total(debut: T0)
        [a, b].forEach { t.ajouter($0) }
        #expect(t.duree == a.dureeAffichee + b.dureeAffichee)
        // Court, il se dit à la seconde : 1,4 km en « 1 min » contredirait 64 km/h de moyenne.
        #expect(Trajet(debut: T0 + 50, fin: T0 + 129).dureeAffichee == 79)
        #expect([0, 45, 79, 120, 299, 300, 3900].map(Textes.dureeTrajet) == ["0 s", "45 s", "1 min 19 s", "2 min", "4 min 59 s", "5 min", "1 h 05"].map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") })
        #expect(Textes.couper(Textes.dureeTrajet(79)) == ("1\u{00A0}min\u{00A0}19", "s"))
    }

    /// L'axe d'une courbe ne répète jamais la même heure, même pour un trajet d'une minute et demie.
    @Test func heuresDeLAxe() {
        let gmt = TimeZone(secondsFromGMT: 0)!, inde = TimeZone(secondsFromGMT: 19_800)!
        func heures(_ debut: Double, _ duree: Double, _ z: TimeZone) -> [Double] { Textes.heuresRondes(T0 + debut...T0 + debut + duree, z).map { ($0.timeIntervalSince(T0) / 60) } }
        let reste = T0.timeIntervalSince1970.truncatingRemainder(dividingBy: 43_200) / 60
        for d in [40.0, 104, 240, 780, 3600, 7200, 40_000] {
            for z in [gmt, inde] {
                let h = heures(17, d, z)
                #expect((1...5).contains(h.count) && Set(h).count == h.count, "\(d) s : \(h)")
                #expect(h.allSatisfy { $0 * 60 >= 17 && $0 * 60 <= 17 + d })
            }
        }
        #expect(heures(17, 104, gmt) == [1, 2])
        #expect(heures(17, 780, gmt).allSatisfy { ($0 + reste).truncatingRemainder(dividingBy: 5) == 0 })
        // Trop court pour une minute ronde : l'heure du départ.
        #expect(heures(10, 30, gmt).count == 1)
    }

    // MARK: Totaux

    @Test func totauxParSemaineMoisAnnee() {
        var c = utc
        c.firstWeekday = 2
        func jour(_ a: Int, _ m: Int, _ j: Int, _ h: Int = 12) -> Date { c.date(from: DateComponents(year: a, month: m, day: j, hour: h))! }
        var pro = route(jour(2026, 12, 31, 23)).trajet
        pro.usage = .pro
        let l = [route(jour(2027, 1, 2)).trajet, pro, route(jour(2026, 12, 27), energie: false).trajet, route(jour(2025, 6, 1)).trajet]
        let maintenant = jour(2027, 1, 2, 20)
        let semaines = Total.derniers(8, .semaine, l, maintenant: maintenant, calendrier: c)
        #expect(semaines.map(\.nombre) == [0, 0, 0, 0, 0, 0, 1, 2])
        #expect(semaines.last!.debut == jour(2026, 12, 28, 0))
        #expect(abs(semaines.last!.distancePro - 6000) < 30)
        #expect(semaines[6].consommation == nil && abs(semaines[7].consommation! - 15) < 0.5)
        let mois = Total.derniers(12, .mois, l, maintenant: maintenant, calendrier: c)
        #expect(mois.count == 12 && mois.suffix(2).map(\.nombre) == [2, 1])
        // Un trajet mesuré sur deux : la moyenne ne porte que sur lui.
        #expect(abs(mois[10].distance - 12_000) < 60 && abs(mois[10].distanceMesuree - 6000) < 30 && abs(mois[10].consommation! - 15) < 0.5)
        #expect(Total.derniers(3, .annee, l, maintenant: maintenant, calendrier: c).map(\.nombre) == [1, 2, 1])
        #expect(Total.derniers(4, .mois, [], maintenant: maintenant, calendrier: c).map(\.distance) == [0, 0, 0, 0])
    }

    // MARK: Fusion et découpe

    @Test func couperPuisFusionner() throws {
        let c = route(pause: 300)
        let milieu = try #require(c.coupeProbable)
        let (a, b) = try #require(c.couper(a: milieu))
        // Les cinq minutes d'arrêt ne sont dans aucun des deux.
        #expect(abs(a.trajet.duree - 201) <= 1 && abs(b.trajet.duree - 201) <= 1)
        #expect(b.trajet.debut.timeIntervalSince(a.trajet.fin!) == 299)
        #expect(abs(a.trajet.bilan.distance - 3000) < 20 && abs(b.trajet.bilan.distance - 3000) < 20)
        #expect(a.trajet.arrivee == b.trajet.depart && a.trajet.depart == c.trajet.depart && b.trajet.arrivee == c.trajet.arrivee)
        #expect(a.trajet.bilan.consommation != nil && Set([a.trajet.id, b.trajet.id, c.trajet.id]).count == 3)

        let f = b.fusionner(a)
        #expect(f.trajet.debut == c.trajet.debut && f.trajet.fin == c.trajet.fin && f.trajet.bilan.coupures == 0)
        #expect(abs(f.trajet.bilan.distance - c.trajet.bilan.distance) < 20 && abs(f.trajet.bilan.tempsArret - 300) < 5)
    }

    @Test func fusionSansInventerDeRoute() {
        let a = route(), b = route(T0 + 3600, depart: Position(1, -29.9))
        let f = a.fusionner(b)
        // 5 km séparent les deux : ils sont signalés, jamais ajoutés à la distance.
        #expect(f.points.count == a.points.count + b.points.count && f.trajet.bilan.coupures == 1)
        #expect(abs(f.trajet.bilan.distance - 12_000) < 60 && f.trajet.bilan.distanceSansGPS > 5000)
        #expect(f.trajet.bilan.consommation == nil)
        var doute = b
        doute.trajet.verdict = .aConfirmer
        #expect(f.trajet.verdict == .confirme && a.fusionner(doute).trajet.verdict == .aConfirmer)
    }

    @Test func coupeImpossibleAuxBords() {
        let c = route()
        #expect(c.couper(a: T0 - 10) == nil && c.couper(a: T0) == nil && c.couper(a: c.trajet.fin!) == nil)
        #expect(c.couper(a: T0 + 100) != nil)
    }

    @Test func aucuneCoupeProposeeAuDepartNiALArrivee() {
        // Contact mis bien avant de partir, puis une longue attente une fois garé : rien à couper là.
        var c = route()
        func attente(_ debut: TimeInterval, _ p: PointGPS) -> [PointGPS] { (0..<300).map { i in var q = p; (q.date, q.vitesse, q.coupure) = (p.date + debut + Double(i), 0, false); return q } }
        c.points = attente(-300, c.points.first!) + c.points + attente(1, c.points.last!)
        #expect(c.coupeProbable == nil)
    }

    @Test func retouchesDansLaBase() throws {
        let b = try Base(), c = route(pause: 300)
        try b.enregistrer(c.trajet, points: c.points, energies: c.energies)
        let lu = try b.complet(c.trajet)
        let (x, y) = try #require(lu.couper(a: lu.coupeProbable!))
        try b.remplacer([c.trajet.id], par: [x, y].map { ($0.trajet, $0.points, $0.energies) })
        #expect(try b.trajets().map(\.id) == [y.trajet.id, x.trajet.id] && b.points(c.trajet.id).isEmpty)
        // L'annulation remet exactement l'original.
        try b.remplacer([x.trajet.id, y.trajet.id], par: [(lu.trajet, lu.points, lu.energies)])
        #expect(try b.trajets() == [c.trajet] && b.complet(c.trajet).points.count == c.points.count)
    }

    // MARK: Tracé

    @Test func allures() {
        #expect([0, 29, 30, 49.9, 50, 79, 80, 109, 110, 130].map { Allure($0 / 3.6) } == [.zone30, .zone30, .ville, .ville, .route, .route, .voieRapide, .voieRapide, .autoroute, .autoroute])
        let k = PresentationTests()
        for a in Allure.allCases { #expect(k.contraste(a.encre.sombre, Palette.surface.sombre) >= 3 && k.contraste(a.encre.clair, Palette.surface.clair) >= 2) }
        var c = route(metres: 3000)
        // Deux points plus lents au milieu : trop court pour changer de couleur.
        for i in 60..<62 { c.points[i].vitesse = 5 }
        for i in 100..<150 { c.points[i].vitesse = 28 }
        let t = Trace.troncons(c.points)
        #expect(t.map(\.allure) == [.zone30, .route, .voieRapide, .route] || t.map(\.allure) == [.route, .voieRapide, .route])
        for (a, b) in zip(t, t.dropFirst()) { #expect(a.positions.last == b.positions.first) }
        c.points[120].coupure = true
        #expect(Trace.troncons(c.points).count == t.count + 1)
    }

    @Test func courbeGardeLeMaximum() {
        var c = route(metres: 30_000)
        for i in c.points.indices { c.points[i].vitesse = 15 + 10 * sin(Double(i) / 9) + Double(i % 7) / 5 }
        c.points[777].vitesse = 38
        c.points[1000].vitesse = nil
        let r = Trace.courbe(c.points)
        #expect(r.joined().count <= 377 && r.joined().compactMap(\.vitesse).max() == 38)
        #expect(Trace.courbe([]).isEmpty && Trace.courbe([c.points[0]]).isEmpty)
    }

    @Test func boutonLoinDuTrace() {
        func ligne(_ a: Position, _ b: Position) -> [Position] { (0...50).map { let k = Double($0) / 50; return Position(a.latitude + (b.latitude - a.latitude) * k, a.longitude + (b.longitude - a.longitude) * k) } }
        #expect(Trace.coinLibre(ligne(Position(1, -30), Position(0.9, -29.9))) == .hautDroite)
        #expect(Trace.coinLibre(ligne(Position(0.9, -30), Position(0.97, -29.9))) == .hautGauche)
        let croix = ligne(Position(0.9, -30), Position(0.97, -29.9)) + ligne(Position(0.97, -30), Position(0.94, -29.97))
        #expect(Trace.coinLibre(croix) == .basDroite)
        #expect(Trace.coinLibre([]) == .hautDroite && Trace.coinLibre([Position(1, -30)]) == .hautDroite)
    }

    @Test func majusculeAuDebutSeulement() { #expect(Textes.phrase("vendredi 1 janvier") == "Vendredi 1 janvier" && Textes.phrase("") == "") }

    // MARK: Exports

    @Test func masqueNeMontreNiLeDepartNiLArrivee() {
        for k in 0..<50 {
            let c = route(depart: Position(1 + Double(k) * 0.00037, -30 + Double(k) * 0.00053))
            let m = Masque.appliquer(c.points)
            #expect(!m.isEmpty && m.count < c.points.count)
            for p in m { #expect(p.position.distance(c.points[0].position) > 150 && p.position.distance(c.points.last!.position) > 150) }
            // Deux départs de la même case sont cachés par la même zone.
            #expect(Masque.centre(Position(1.0001, -30.0001)) == Masque.centre(Position(1.0039, -30.0039)))
        }
        // La route repasse devant la maison : le trou y est aussi, et il se voit.
        let a = route(), retour = route(T0 + 1000, metres: 9000, depart: Position(1, -30.03))
        let m = Masque.appliquer(a.points + retour.points.map { var p = $0; p.date += 1; return p })
        #expect(m.count(where: \.coupure) >= 1 && m.allSatisfy { $0.position.distance(a.points[0].position) > 150 })
        // Deux trajets réunis : l'arrêt du milieu est caché aussi.
        let suite = route(T0 + 7200, metres: 9000, depart: a.points.last!.position)
        let reuni = a.fusionner(suite), cache = Masque.appliquer(reuni.points), arret = a.points.last!.position
        #expect(!cache.isEmpty && cache.allSatisfy { $0.position.distance(arret) > 150 })
        #expect(cache.contains { $0.date < a.points.last!.date } && cache.contains { $0.date > suite.points[0].date })
        #expect(Masque.appliquer([]).isEmpty && Masque.appliquer(Array(a.points.prefix(20))).isEmpty)
    }

    @Test func csvDesTrajets() throws {
        var a = route().trajet
        a.usage = .pro
        a.debutManque = true
        let b = route(T0 + 86400, energie: false).trajet
        let noms: (Position?) -> String? = { _ in "=Maison; bleue" }
        let l = ExportTrajets.csv([b, a], masquer: false, calendrier: utc, nom: noms).components(separatedBy: "\r\n")
        #expect(l.count == 4 && l[0].hasPrefix("\u{FEFF}date;debut;fin;depart"))
        // De 12:00 à 12:06 : six minutes, même si la route en a pris 6 et 42 secondes.
        #expect(l[1].contains(";12:00;12:06;"))
        #expect(l[1].contains("\"'=Maison; bleue\"") && l[1].contains(";pro;6,0;6;") && l[1].hasSuffix(";début manqué"))
        #expect(l[2].contains(";perso;6,0;"))
        let masque = ExportTrajets.csv([a, b], masquer: true, calendrier: utc, nom: noms)
        #expect(!masque.contains("Maison") && masque.contains(";;;pro;"))
        let m = masque.components(separatedBy: "\r\n")
        let c = Dictionary(uniqueKeysWithValues: zip(m[0].dropFirst().components(separatedBy: ";"), m[2].components(separatedBy: ";")))
        // Sans boîtier, les colonnes d'énergie restent vides. Les freinages, eux, viennent du GPS.
        for x in ["kwh_utilises", "kwh_recuperes", "recupere_pourcent", "kwh_100km", "charge_depart", "charge_arrivee"] { #expect(c[x] == "") }
        #expect(c["usage"] == "perso" && c["distance_km"] == "6,0" && c["freinages_forts"] == "0" && c["remarque"] == "")
        for x in l.dropLast() where !x.contains("bleue") { #expect(x.count(where: { $0 == ";" }) == 20) }
    }

    @Test func gpxValide() throws {
        var a = route()
        a.points[200].coupure = true
        let noms: (Position?) -> String? = { _ in "Chez <A&B>" }
        let g = ExportTrajets.gpx([a, route(T0 + 9000)], masquer: false, nom: noms)
        let p = XMLParser(data: Data(g.utf8)), d = Compteur()
        p.delegate = d
        #expect(p.parse() && d.n["trk"] == 2 && d.n["trkseg"] == 3 && d.n["trkpt"] == a.points.count * 2 && d.n["time"] == a.points.count * 2)
        #expect(g.contains("Chez &lt;A&amp;B&gt; → Chez"))
        let m = ExportTrajets.gpx([a], masquer: true, nom: noms)
        #expect(!m.contains("Chez") && !m.contains("lon=\"-30.000000\"") && m.contains("<trkpt"))
        // Un trajet entièrement dans la zone cachée disparaît.
        #expect(!ExportTrajets.gpx([route(metres: 300)], masquer: true, nom: noms).contains("<trk>"))
    }

    private final class Compteur: NSObject, XMLParserDelegate {
        var n: [String: Int] = [:]
        func parser(_: XMLParser, didStartElement e: String, namespaceURI _: String?, qualifiedName _: String?, attributes _: [String: String]) { n[e, default: 0] += 1 }
    }

    // MARK: Communes

    @Test func communes() {
        let c = Communes(Data("Grandeville\t1000\t-30000\t500000\nPetibourg\t1000\t-29930\t900\nLigne cassée\t12\nAu sud\t-9950\t20000\t700\n".utf8))
        #expect(c.nombre == 3)
        // À 5,5 km du centre de la grande et 2,2 km de la petite : c'est encore la grande.
        #expect(c.nom(Position(1, -29.95)) == "Grandeville" && c.nom(Position(1, -29.929)) == "Petibourg")
        #expect(c.nom(Position(-9.96, 20.001)) == "Au sud")
        #expect(c.nom(Position(1, -29.8)) == nil && c.nom(nil) == nil && Communes(Data()).nom(Position(1, -30)) == nil)
    }

    /// La vraie liste, publique, telle qu'elle part dans l'app.
    @Test func listeDesCommunesLisible() throws {
        let f = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../App/Ressources/communes.txt")
        let d = try Data(contentsOf: f)
        let c = Communes(d)
        #expect(c.nombre == d.count(where: { $0 == 10 }) && c.nombre > 50_000)
        #expect(c.nom(Position(1, -30)) == nil)
    }

    // MARK: Sauvegarde

    @Test func sauvegardeAvecTrajets() throws {
        let c = route(), l = Lieu(nom: "Maison", position: Position(1, -30))
        let s = Sauvegarde(mesures: [], alertes: [], seuils: Seuils(), carnet: Carnet(), trajets: [c], lieux: [l])
        let lu = try Sauvegarde.lire(s.json())
        #expect(lu.trajets == [c] && lu.lieux == [l])
        // Une sauvegarde d'avant les trajets se relit toujours.
        let vieille = try Sauvegarde(mesures: [], alertes: [], seuils: Seuils(), carnet: Carnet()).json()
        #expect(!String(decoding: vieille, as: UTF8.self).contains("trajets"))
        #expect(try Sauvegarde.lire(vieille).trajets == nil)
    }
}
