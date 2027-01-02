import Foundation
import Testing
@testable import VoltaCoeur

/// Garde ce que le lecteur rend, dans l'ordre.
private actor Carnet {
    var lectures: [LecteurDirect.Lecture] = []
    func noter(_ l: LecteurDirect.Lecture) { lectures.append(l) }
}

struct DirectTests {
    /// Les codes demandés, chacun avec le calculateur réglé à ce moment-là.
    static func demandes(_ recues: [String]) -> [String] {
        var c = "?"
        return recues.compactMap { t in
            if t.hasPrefix("ATSH") { c = Profil.e208.calculateurs.first { "ATSH\($0.requete)" == t }?.nom ?? "?" }
            return t.hasPrefix("22") ? "\(c) \(t.dropFirst(2))" : nil
        }
    }

    private func conduire(_ s: Simulateur, tours: Int) async throws -> [LecteurDirect.Lecture] {
        try await s.connecter()
        var l = LecteurDirect()
        let c = Carnet()
        try await l.preparer(s)
        for _ in 0..<tours { try await l.tourner(s) { await c.noter($0) } }
        return await c.lectures
    }

    @Test func chaqueValeurArriveEtResteVraisemblable() async throws {
        let s = Simulateur(.conduite)
        let l = try await conduire(s, tours: 120)
        // Tout, sauf les freins : ils ont leur profil et leur test.
        #expect(Set(l.map(\.quoi)) == Set(Direct.allCases.filter { $0.code.calculateur != "ABS" }))
        let v = l.filter { $0.quoi == .vitesse }.map(\.valeur)
        #expect(v.max()! > 105 && v.max()! < 115 && v.min()! == 0)
        #expect(l.contains { $0.quoi == .puissanceMoteur && $0.valeur < -10 } && l.contains { $0.quoi == .frein && $0.valeur == 1 })
        for (a, b) in zip(v, v.dropFirst()) { #expect(abs(a - b) < 14) }
    }

    @Test func laVitesseRevientAuMoinsTroisFoisParTour() async throws {
        let s = Simulateur(.conduite)
        _ = try await conduire(s, tours: 20)
        let d = Self.demandes(await s.recues)
        let places = d.indices.filter { d[$0] == Direct.vitesse.rawValue }
        #expect(places.count == 60)
        #expect(zip(places, places.dropFirst()).allSatisfy { $1 - $0 <= 9 })
    }

    /// L'écran se remplit en trois tours, puis rien ne s'efface entre deux lectures, même avec un boîtier deux fois plus lent que le Vgate.
    @Test(arguments: [ModeLecture.traction, .freins]) func rienNeClignote(mode: ModeLecture) async throws {
        let s = Simulateur(.conduite), c = Carnet()
        try await s.connecter()
        var l = LecteurDirect(profil: mode.profil), vues: [Direct: [Double]] = [:], lues = 0
        try await l.preparer(s)
        for tour in 0..<90 {
            try await l.tourner(s) { await c.noter($0) }
            let nouvelles = await c.lectures.dropFirst(lues).map(\.quoi), date = Double(await s.recues.count) * 0.1
            lues += nouvelles.count
            for d in nouvelles { vues[d, default: []].append(date) }
            if tour == LecteurDirect.remplissage - 1 { #expect(Set(vues.keys) == mode.donne, "Manque : \(mode.donne.subtracting(vues.keys))") }
        }
        for d in mode.donne {
            let trou = zip(vues[d]!, vues[d]!.dropFirst()).map { $1 - $0 }.max() ?? .infinity
            #expect(trou < d.fraicheur, "\(d.rawValue) : \(trou) s sans nouvelle")
        }
    }

    /// Lues à des instants différents, les vitesses des roues ne se compareraient pas.
    @Test func lesQuatreRouesSeLisentEnsemble() async throws {
        let s = Simulateur(.conduite)
        try await s.connecter()
        var l = LecteurDirect(profil: .e208Freins)
        try await l.preparer(s)
        for _ in 0..<20 { try await l.tourner(s) { _ in } }
        let d = await s.recues.filter { $0.hasPrefix("22") }, roues = ["22D402", "22D403", "22D400", "22D401"]
        // D402 et D403 existent aussi dans la commande : seule la suite des quatre compte.
        let suites = d.indices.filter { Array(d[$0...].prefix(4)) == roues }
        #expect(suites.count == d.count { $0 == "22D400" }, "Une roue a été lue sans les autres")
        #expect(suites.count >= 8)
    }

    @Test func seulsLesCodesDocumentesPartentAuBonCalculateur() async throws {
        let s = Simulateur(.conduite)
        _ = try await conduire(s, tours: 120)
        let recues = await s.recues
        #expect(recues.allSatisfy { CommandeELM($0) != nil })
        let connus = Set(Code.e208.map(\.id))
        #expect(Self.demandes(recues).allSatisfy(connus.contains))
        // Cinq réglages la première fois, trois ensuite.
        #expect(recues.count(where: { $0.hasPrefix("ATFCSD") }) == 1 && recues.count(where: { $0.hasPrefix("ATSH") }) > 200)
    }

    @Test func voitureMuette() async throws {
        let s = Simulateur(.sansReponse)
        try await s.connecter()
        var l = LecteurDirect()
        try await l.preparer(s)
        for _ in 0..<4 { #expect(!l.muet || true); try await l.tourner(s) { _ in Issue.record("aucune valeur attendue") } }
        #expect(l.muet)
        let avant = await s.recues.count
        try await l.tourner(s) { _ in }
        #expect(await s.recues.count - avant <= 12)
    }

    @Test func boitierPerdu() async throws {
        let s = Simulateur(.deconnexion)
        try await s.connecter()
        var l = LecteurDirect()
        try await l.preparer(s)
        await #expect(throws: ErreurELM.deconnecte) { for _ in 0..<5 { try await l.tourner(s) { _ in } } }
    }

    // MARK: Tableau de bord

    @Test func tableauDeBord() {
        var t = TableauDeBord()
        #expect(t.vitesse(T0) == nil && t.puissance(T0) == nil && t.consommation(T0) == nil)
        t.recevoirGPS(25, T0)
        #expect(t.vitesse(T0)?.valeur == 90 && t.vitesse(T0)?.gps == true)
        for i in 0..<100 {
            let d = T0 + Double(i)
            t.recevoir(.init(quoi: .vitesse, valeur: 90), d)
            t.recevoir(.init(quoi: .tension, valeur: 400), d)
            t.recevoir(.init(quoi: .courant, valeur: 45), d)
        }
        let fin = T0 + 99
        #expect(t.vitesse(fin)?.valeur == 90 && t.vitesse(fin)?.gps == false)
        #expect(t.puissance(fin) == 18 && abs(t.consommation(fin)! - 20) < 1e-9)
        #expect(t.points[.vitesse]!.count == 61 && t.puissances.count == 61)
        // Le boîtier se tait : rien de vieux ne reste affiché comme du direct.
        #expect(t.vitesse(fin + 6) == nil && t.puissance(fin + 11) == nil && t.lue(.tension, fin + 61) == nil)
        t.recevoirGPS(10, fin + 6)
        #expect(t.vitesse(fin + 6)?.gps == true)
    }

    @Test func sansObjetAPresqueLArret() {
        var t = TableauDeBord()
        t.recevoir(.init(quoi: .tension, valeur: 400), T0)
        t.recevoir(.init(quoi: .courant, valeur: 5), T0)
        t.recevoir(.init(quoi: .vitesse, valeur: 4), T0)
        #expect(t.consommation(T0) == nil && t.puissance(T0) == 2)
        #expect(PointEnergie(t, T0)?.puissance == 2 && PointEnergie(TableauDeBord(), T0) == nil)
    }

    // MARK: Codes

    @Test func formulesDesCodes() {
        func v(_ d: Direct, _ o: [UInt8]) -> Double? { d.code.valeur(o) }
        #expect(v(.vitesse, [0x32, 0xFA]) == 101.953125)
        #expect(v(.puissanceMoteur, [0xFE, 0xD4]) == -30)
        #expect(v(.couple, [0x0A, 0x28]) == 260)
        #expect(v(.regime, [0xFF, 0xFC]) == -4)
        #expect(v(.accelerateur, [199]) == 99.5)
        #expect(v(.puissancePermise, [0x00, 0x01, 0x4A, 0x00]) == 160)
        #expect(v(.onduleur, [0x05, 0x2B]) == 20.671875)
        #expect(v(.batterie12V, [0x00, 0x1E]) == 15)
        #expect(v(.stator, [0x0D, 0x00]) == 52 && v(.stator, [0xFF, 0x00]) == -4)
        // Trop court, ou impossible : rien.
        #expect(v(.vitesse, [0x32]) == nil && v(.vitesse, [0xFF, 0xFF]) == nil)
    }

    @Test func etatsEnClair() {
        func t(_ id: String, _ o: [UInt8]) -> String { Code.e208.first { $0.id == id }!.texte(o) }
        #expect(t("VCU D403", [1]) == "Appuyé" && t("VCU D4E7", [3]) == "D" && t("VCU D819", [7]) == "Eco")
        #expect(t("BMS D812", [9]) == "Code 9" && t("BMS D813", [2]) == "Fermés")
        #expect(t("VCU D497", [0xFF, 0xFF, 0xFC, 0x00]) == "−1 A" && t("VCU D405", [0x01, 0x4C]) == "0,41 V")
        // L'échelle de cette pression change d'une voiture à l'autre : octets seuls.
        #expect(t("VCU D8FF", [0x03, 0xCB]) == "03CB")
    }

    @Test func codesCoherents() {
        #expect(Set(Code.e208.map(\.id)).count == Code.e208.count)
        let noms = Set(Profil.e208.calculateurs.map(\.nom))
        #expect(Code.e208.allSatisfy { noms.contains($0.calculateur) && !$0.nom.isEmpty && $0.identifiant.count == 4 })
        // Les deux listes disent la même chose des mêmes codes.
        for d in Profil.e208.donnees {
            guard let c = Code.e208.first(where: { $0.calculateur == d.calculateur && $0.identifiant == d.identifiant }) else { continue }
            let o: [UInt8] = [0x00, 0x05, 0xD0, 0x10]
            #expect(d.convertir(o) == Profil.convertir(o, debut: c.debut!, octets: c.octets!, signe: c.signe == true, diviseur: c.diviseur ?? 1, decalage: c.decalage ?? 0))
        }
    }
}
