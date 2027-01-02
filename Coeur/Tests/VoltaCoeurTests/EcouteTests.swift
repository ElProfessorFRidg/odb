import Foundation
import Testing
@testable import VoltaCoeur

private actor Notes {
    var lectures: [LecteurDirect.Lecture] = []
    func noter(_ l: LecteurDirect.Lecture) { lectures.append(l) }
}

struct EcouteTests {
    private func ecouter(_ s: Simulateur, tours: Int) async throws -> ([LecteurDirect.Lecture], LecteurEcoute) {
        try await s.connecter()
        var l = LecteurEcoute()
        let c = Notes()
        try await l.preparer(s)
        for _ in 0..<tours { try await l.tourner(s) { await c.noter($0) } }
        return (await c.lectures, l)
    }

    // MARK: Rien ne part

    /// Le cœur de la promesse : pas une question, pas une adresse, seulement des réglages du boîtier.
    @Test(arguments: Simulateur.Scenario.allCases.filter { $0 != .deconnexion }) func rienNEstDemandeALaVoiture(_ s: Simulateur.Scenario) async throws {
        let b = Simulateur(s)
        _ = try await ecouter(b, tours: 30)
        _ = try await LecteurEcoute.relever(b)
        let recues = await b.recues
        #expect(recues.count > 60)
        #expect(recues.allSatisfy { $0.hasPrefix("AT") && CommandeELM(ecoute: $0) != nil })
        #expect(!recues.contains { $0.hasPrefix("ATSH") || $0.hasPrefix("ATFC") })
        // Le silence est imposé avant la première écoute.
        #expect(recues.firstIndex(of: "ATCSM1")! < recues.firstIndex(of: "ATMA")!)
    }

    @Test(arguments: ["22D410", "0100", "3E00", "1003", "ATSH6B4", "ATSH6AD", "ATFCSH6B4", "ATCSM0", "ATCRA694", "ATCRA7E8", "ATCRA", "ATMA\r22D410", "ATMR38D", "ATCAF1", "ATPP21SV00", "", " "])
    func laListeDeLEcouteRefuse(_ t: String) { #expect(CommandeELM(ecoute: t) == nil) }

    /// L'écoute ne s'ouvre pas par l'autre liste non plus.
    @Test(arguments: ["ATMA", "ATCSM1", "ATCAF0", "ATS1", "ATCRA38D"]) func lesQuestionsNEcoutentPas(_ t: String) { #expect(CommandeELM(t) == nil && CommandeELM(ecoute: t) != nil) }

    @Test func unBoitierQuiRefuseLeSilenceNEcoutePas() async throws {
        let b = Bavard()
        var l = LecteurEcoute()
        await #expect(throws: ErreurELM.commandeInconnue) { try await l.preparer(b) }
        #expect(await b.ecoutes == 0)
    }

    // MARK: Ce qui est entendu

    @Test func chaqueTrameDonneUneValeurVraisemblable() async throws {
        let (l, lecteur) = try await ecouter(Simulateur(.conduite), tours: 200)
        #expect(Set(l.map(\.quoi)) == Set(Trame.e208.flatMap(\.valeurs).compactMap(\.direct)))
        let v = l.filter { $0.quoi == .vitesse }.map(\.valeur)
        #expect(v.max()! > 105 && v.max()! < 115 && v.min()! == 0)
        #expect(l.contains { $0.quoi == .pressionFrein && $0.valeur > 10 } && l.contains { $0.quoi == .acceleration && $0.valeur < -2 } && l.contains { $0.quoi == .freinage && $0.valeur == 1 })
        #expect(!lecteur.muet)
        // La puissance n'est pas diffusée : rien ne l'invente.
        #expect(!l.contains { $0.quoi == .courant || $0.quoi == .puissanceMoteur })
    }

    @Test(arguments: [Simulateur.Scenario.sansReponse, .silencieuse]) func voitureQuiNeDiffuseRien(_ s: Simulateur.Scenario) async throws {
        let (l, lecteur) = try await ecouter(Simulateur(s), tours: 12)
        #expect(l.isEmpty && lecteur.muet)
    }

    /// Les exemples publiés, et des octets inventés pour le reste.
    @Test func formulesDesTrames() {
        func v(_ i: String, _ h: String, _ n: Int = 0) -> Double? { ReponseELM.trame("\(i) \(h)\rSTOPPED", Trame.e208.first { $0.identifiant == i }!).flatMap { Trame.e208.first { $0.identifiant == i }!.valeurs[n].lire($0) } }
        #expect(v("5C3", "C5 00 09 CD 00 07 D0 00") == 394)
        #expect(v("552", "03 4E AA 49 00 00 A7 FE") == 167)
        #expect(v("38D", "27 10 00 00 AF 00 00 00") == 100 && v("38D", "27 10 00 00 AF 00 00 00", 1) == 0)
        #expect(v("208", "00 00 00 00 00 F6 00 00") == -20)
        #expect(v("3CD", "00 00 00 00 00 22 60 00", 2) == 0 && abs(v("3CD", "00 00 00 00 00 2D 11 00", 2)! - 17.1) < 1e-9 && v("3CD", "00 00 00 00 00 2D 11 00", 3) == 1)
        #expect(v("3CD", "FF EC FF 9C 00 22 60 00") == -1 && v("3CD", "FF EC FF 9C 00 22 60 00", 1) == -10)
        #expect(v("489", "03 00 00 00 00 00 00 00") == 3 && v("489", "0F 00 00 00 00 00 00 00") == nil)
        #expect(v("412", "20 00 00 00 00 00 00 00") == 1 && v("412", "DF 00 00 00 00 00 00 00") == 0)
        #expect(v("3AD", "00 00 00 09 00 00 00 00") == 1)
        #expect(v("3A8", "00 00 00 00 48 00") == 36)
        #expect(v("5B2", "00 00 62 80 00 02 00 00") == 9)
        // Une sonde absente n'est pas à −40 °C.
        #expect(v("5C1", "00 00 00 00 00 00 00 00") == nil)
    }

    @Test func seuleUneTrameEntiereCompte() {
        let t = Trame.e208.first { $0.identifiant == "38D" }!
        #expect(ReponseELM.trame("38D 27 10 00\rSTOPPED", t) == nil)
        #expect(ReponseELM.trame("38D 27 10 00 00 AF 00 00 00 00\r", t) == nil)
        #expect(ReponseELM.trame("30D 27 10 00 00 AF 00 00 00\r", t) == nil)
        #expect(ReponseELM.trame("38D 27 10\r38D2710000000AF0000\r38D 27 10 00 00 AF 00 00 00\rBUFFER FULL", t)?.first == 0x27)
        var m = TamponELM()
        #expect(m.ajouter("38D 27 10 00 00 A") == nil && !m.contient(t))
        #expect(m.ajouter("F 00 00 00\r") == nil && m.contient(t))
    }

    @Test func releveEnEcoute() async throws {
        let b = Simulateur(.conduite)
        try await b.connecter()
        let r = try await LecteurEcoute.relever(b)
        let v = Dictionary(uniqueKeysWithValues: r.mesures.map { ($0.grandeur, $0.valeur) })
        #expect(v == [.tension12V: 14.4, .charge: 72, .tensionPack: 398, .tension12VVoiture: 14.4, .temperatureExterieure: -3, .kilometrage: 42_470, .cableBranche: 0])
        #expect(r.complet)
        // Voiture éteinte : le boîtier seul.
        let e = Simulateur(.batterieFaible)
        try await e.connecter()
        #expect(try await LecteurEcoute.relever(e).mesures.map(\.valeur) == [12.1])
        #expect(await e.recues == ["ATRV"])
    }

    @Test func leTrajetGardeLaChargeSansInventerLEnergie() {
        var t = TableauDeBord()
        t.recevoir(.init(quoi: .charge, valeur: 64), T0)
        let p = PointEnergie(t, T0)
        #expect(p?.charge == 64 && p?.puissance == nil && p?.energie == nil)
    }

    @Test func ecranFerme() async throws {
        let s = Simulateur(.conduite)
        try await s.connecter()
        var l = LecteurEcoute()
        let c = Notes()
        try await l.preparer(s)
        for _ in 0..<5 { try await l.veiller(s) { await c.noter($0) } }
        #expect(Set(await c.lectures.map(\.quoi)) == [.charge, .tension12V] && !l.chargeMuette)
        let m = Simulateur(.silencieuse)
        try await m.connecter()
        try await l.preparer(m)
        for _ in 0..<3 { try await l.veiller(m) { _ in } }
        #expect(l.chargeMuette)
    }

    @Test func chaqueLectureDitCeQuElleDonne() {
        #expect(ModeLecture.ecoute.donne.isStrictSubset(of: ModeLecture.freins.donne) && ModeLecture.freins.donne.count == Direct.allCases.count)
        #expect(ModeLecture.ecoute.donne.contains(.pressionFrein) && !ModeLecture.traction.donne.contains(.pressionFrein) && !ModeLecture.ecoute.donne.contains(.courant))
    }

    @Test func tramesCoherentes() {
        #expect(Set(Trame.e208.map(\.identifiant)).count == Trame.e208.count)
        for t in Trame.e208 {
            #expect(t.octets <= 8 && !t.valeurs.isEmpty)
            for v in t.valeurs { #expect(v.direct != nil || Grandeur(rawValue: v.quoi) != nil); #expect(v.octet * 8 + 7 - (v.bit ?? 7) + v.taille <= t.octets * 8) }
        }
        let i = Set(Trame.e208.map(\.identifiant))
        #expect(Set(LecteurEcoute.rapides + LecteurEcoute.lentes + LecteurEcoute.rares).isSubset(of: i))
    }
}

/// Un boîtier bon marché qui ne connaît pas le silence.
private actor Bavard: Boitier {
    nonisolated let source = Source.demo
    var ecoutes = 0
    func connecter() {}
    func deconnecter() {}
    func envoyer(_ c: CommandeELM) -> String { c.texte == "ATCSM1" ? "?" : "OK" }
    func ecouter(_ t: Trame?, delai: TimeInterval) -> String { ecoutes += 1; return "" }
}

struct FreinsTests {
    /// Il faut le profil avec freins pour que l'adresse de l'ABS existe. Sans lui, le refus reste entier.
    @Test func lABSNEstJoignableQueSurDemande() {
        let c = Profil.e208Freins.calculateurs.last!
        #expect(c == .init(nom: "ABS", requete: "6AD", reponse: "68D"))
        #expect(CommandeELM("ATSH6AD") == nil && CommandeELM("ATCRA68D") == nil && CommandeELM("22D444") == nil)
        #expect(CommandeELM.selectionner(c).map(\.texte) == ["ATFCSD300000", "ATFCSM1"])
        #expect(CommandeELM.selectionner(c, profil: .e208Freins).count == 5)
        #expect(ModeLecture.ecoute.profil.calculateurs.count == 4 && ModeLecture.traction.profil.calculateurs.count == 4 && ModeLecture.freins.profil.calculateurs.count == 5)
    }

    @Test func memeAvecLesFreinsSeulesLesLecturesPassent() {
        for s in 0...0xFF where s != 0x22 { #expect(CommandeELM(String(format: "%02XD40C", s), profil: .e208Freins) == nil) }
        let permis = Set((0...0xFFFF).map { String(format: "%04X", $0) }.filter { CommandeELM("22" + $0, profil: .e208Freins) != nil })
        #expect(permis == Set(Profil.e208.donnees.map(\.identifiant) + Code.e208.map(\.identifiant) + Code.freins.map(\.identifiant)))
        #expect(Code.freins.count == 30 && Code.freins.allSatisfy { $0.calculateur == "ABS" && $0.source != nil })
        for a in ["6B5", "74A", "6B6", "752", "75F", "7DF", "7E0"] { #expect(CommandeELM("ATSH" + a, profil: .e208Freins) == nil) }
        for d in ["F190", "F18C", "F187"] { #expect(CommandeELM("22" + d, profil: .e208Freins) == nil) }
    }

    @Test func leTableauDeBordLitAussiLesFreins() async throws {
        let s = Simulateur(.conduite)
        try await s.connecter()
        var l = LecteurDirect(profil: ModeLecture.freins.profil)
        let c = Notes()
        try await l.preparer(s)
        for _ in 0..<120 { try await l.tourner(s) { await c.noter($0) } }
        let lues = await c.lectures
        #expect(Set(lues.map(\.quoi)) == Set(Direct.allCases))
        #expect(lues.contains { $0.quoi == .pressionFrein && $0.valeur > 10 } && lues.contains { $0.quoi == .acceleration && $0.valeur < -2 })
        #expect(await s.recues.allSatisfy { CommandeELM($0, profil: .e208Freins) != nil })
    }

    @Test func formulesDesFreins() {
        func v(_ d: Direct, _ o: [UInt8]) -> Double? { d.code.valeur(o) }
        // Les réponses publiées par PSA-RE et Esco sur une Mokka-e garée.
        #expect(abs(v(.acceleration, [0x08, 0x09])! - 0.18) < 1e-9 && abs(v(.acceleration, [0xF8, 0x09])! - 0.18) < 1e-9)
        #expect(abs(v(.lateral, [0x7A])! + 0.5) < 1e-9 && v(.lacet, [0x7F]) == 0)
        #expect(v(.pressionFrein, [0x00]) == 0 && v(.pressionFrein, [0xFF]) == nil)
        #expect(v(.roueAVG, [0x27, 0x10]) == 100)
        #expect(Direct.freinage.code.texte([0xFD]) == "Par le conducteur")
        func t(_ id: String, _ o: [UInt8]) -> String { Code.freins.first { $0.id == "ABS " + id }!.texte(o) }
        #expect(t("D435", [0x07]) == "Bien gonflé" && t("D405", [0x91]) == "14,5 V" && t("D479", [0x6F]) == "555 hPa" && t("D412", [0x02, 0x61]) == "6\u{202F}090 km")
    }

    @Test func releveCompletAvecLesFreins() async throws {
        let s = Simulateur()
        try await s.connecter()
        let r = try await Lecteur(profil: .e208Freins).releverTout(s, .frein)
        #expect(r.lectures.count == Code.tous.count && r.lectures.allSatisfy { $0.code != nil && $0.brut != nil })
    }
}
