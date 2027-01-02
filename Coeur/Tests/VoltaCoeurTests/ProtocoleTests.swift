import Foundation
import Testing
@testable import VoltaCoeur

struct ListeBlancheTests {
    @Test func seulesLesLecturesDuProfilPassent() {
        for d in Profil.e208.donnees { #expect(CommandeELM("22\(d.identifiant)") != nil) }
        // Chaque service sur 8 bits, avec un identifiant pourtant permis : seul 0x22 passe.
        for s in 0...0xFF where s != 0x22 { #expect(CommandeELM(String(format: "%02XD410", s)) == nil) }
        // Chaque identifiant sur 16 bits : exactement ceux du profil.
        let permis = Set((0...0xFFFF).map { String(format: "%04X", $0) }.filter { CommandeELM("22" + $0) != nil })
        #expect(permis == Set(Profil.e208.donnees.map(\.identifiant) + Code.e208.map(\.identifiant)))
        // Un code de plus se voit ici : chacun doit avoir une source publiée.
        #expect(Code.e208.count == 271 && permis.count == 249)
    }

    /// Numéro de série de la voiture, du calculateur, date de fabrication, versions : jamais demandés.
    @Test(arguments: ["F190", "F18C", "F18B", "F193", "F195", "F187", "F197"])
    func aucunIdentifiantDeLaVoiture(_ did: String) { #expect(CommandeELM("22" + did) == nil) }

    /// Freins, direction, caméra, radar, boîtier de servitude : des propriétaires y ont vu des voyants s'allumer. L'app ne sait pas leur parler.
    @Test(arguments: ["6AD", "6B5", "74A", "6B6", "752", "75F", "7DF", "7E0"])
    func seulsLesCalculateursDeLaTractionSontJoints(_ adresse: String) {
        #expect(CommandeELM("ATSH" + adresse) == nil)
        #expect(Profil.e208.calculateurs.map(\.requete) == ["6B4", "6A2", "590", "6A6"])
    }

    @Test(arguments: ["14FFFFFF", "2701", "2ED4100000", "2FD410", "31010203", "22D410\r14FFFFFF", "22D41", "22D411", "22d410", " 22D410",
                      "ATSH7E0", "ATSH6B4\r", "ATCRA7E8", "ATMA", "ATPP0CSV23", "ATSP0", "ATBRD23", "", "?", "0100", "03", "04"])
    func refuse(_ t: String) { #expect(CommandeELM(t) == nil) }

    @Test func toutCeQuePartVersLaVoitureEstPermis() async throws {
        let s = Simulateur()
        try await s.connecter()
        _ = try await Lecteur().relever(s, complet: true)
        let recues = await s.recues
        #expect(recues.first == "ATRV")
        #expect(recues.allSatisfy { CommandeELM($0) != nil })
        #expect(CommandeELM.selectionner(Profil.e208.calculateurs[0]).count == 5)
    }
}

struct ReponseTests {
    func lire(_ t: String, _ did: String = "D410") throws -> [UInt8] { try ReponseELM.octets(t, identifiant: did, reponse: "694") }

    @Test func trameSimple() throws { #expect(try lire("6940562D4107C800000") == [0x7C, 0x80]) }
    @Test func avecEspaces() throws { #expect(try lire("694 05 62 D4 10 7C 80 00 00") == [0x7C, 0x80]) }
    @Test func autreCalculateurIgnore() throws { #expect(try lire("6820562D4101111\r6940562D4107C80") == [0x7C, 0x80]) }

    @Test func plusieursTrames() throws {
        let m: [UInt8] = [0x62, 0xD4, 0x10] + (1...20).map { UInt8($0) }
        let t = Simulateur.trames(m, entete: "694")
        #expect(try lire(t) == (1...20).map { UInt8($0) })
        let l = t.split(separator: "\r")
        #expect(throws: ErreurELM.illisible) { try lire([l[0], l[2], l[1]].joined(separator: "\r")) }
        #expect(throws: ErreurELM.illisible) { try lire(l.dropLast().joined(separator: "\r")) }
    }

    @Test(arguments: [("NO DATA", ErreurELM.aucuneDonnee), ("CAN ERROR", .erreurCAN), ("STOPPED", .interrompue), ("?", .commandeInconnue),
                      ("694037F223100000000", .refus(code: 0x31)), ("", .illisible), ("694FF", .illisible), ("69405", .illisible),
                      ("6940562D8607C80", .illisible), ("UNABLE TO CONNECT", .erreurCAN)])
    func erreurs(_ t: String, _ e: ErreurELM) { #expect(throws: e) { try lire(t) } }

    @Test func attenteDemandeeParLeCalculateur() throws {
        #expect(try lire("694037F227800000000\r6940562D4107C800000") == [0x7C, 0x80])
    }

    @Test func tension() throws {
        #expect(try ReponseELM.tension("12.5V") == 12.5)
        #expect(try ReponseELM.tension("ATRV\r14.4V\r") == 14.4)
        #expect(throws: ErreurELM.illisible) { try ReponseELM.tension("0.0V") }
        #expect(throws: ErreurELM.commandeInconnue) { try ReponseELM.tension("?") }
    }

    @Test func tampon() {
        var t = TamponELM()
        #expect(t.ajouter("12.") == nil)
        #expect(t.ajouter("5V\r\r>AT") == "12.5V")
        #expect(t.ajouter("\r>") == "AT")
    }
}

struct LecteurTests {
    func releve(_ s: Simulateur.Scenario, complet: Bool? = true) async throws -> (Releve, [String]) {
        let b = Simulateur(s)
        try await b.connecter()
        return (try await Lecteur().relever(b, complet: complet), await b.recues)
    }

    @Test(arguments: [Simulateur.Scenario.normal, .reponseCoupee]) func complet(_ s: Simulateur.Scenario) async throws {
        let (r, _) = try await releve(s)
        #expect(r.complet)
        #expect(r.mesures.count == 13)
        let v = Dictionary(uniqueKeysWithValues: r.mesures.map { ($0.grandeur, $0.valeur) })
        #expect(v[.charge] == 72)
        #expect(v[.sante] == 93)
        #expect(v[.courantPack] == 1)
        #expect(v[.kilometrage] == 42470)
        #expect(v[.temperatureExterieure] == -3)
        #expect(r.mesures.allSatisfy { $0.source == .demo && $0.releve == r.mesures[0].releve })
    }

    @Test func voitureEteinte() async throws {
        let (r, recues) = try await releve(.batterieFaible, complet: nil)
        #expect(recues == ["ATRV"])
        #expect(r.mesures.map(\.valeur) == [12.1])
    }

    @Test func voitureMuette() async throws {
        let (r, _) = try await releve(.sansReponse)
        #expect(r.mesures.count == 1)
        #expect(r.echecs.count == 12)
        #expect(r.echecs.allSatisfy { $0.erreur == .aucuneDonnee })
    }

    /// Voiture endormie : l'app le comprend en quatre questions, au lieu d'insister sur chaque calculateur.
    @Test func voitureMuetteVite() async throws {
        let (_, recues) = try await releve(.sansReponse)
        #expect(recues.count { $0.hasPrefix("22") } == 4)
    }

    /// Le tableau de bord s'ouvre sans attendre un relevé entier. Voiture éteinte, l'app vérifie quand même si elle répond.
    @Test func tableauDeBordSansAttendre() async throws {
        for (scenario, commandes) in [(Simulateur.Scenario.conduite, 1...1), (.normal, 2...99)] {
            let s = Simulateur(scenario)
            try await s.connecter()
            let r = try await Lecteur().relever(s, complet: true, rapide: true)
            #expect(r.mesures.first?.grandeur == .tension12V)
            #expect(commandes.contains(await s.recues.count), "\(scenario)")
        }
    }

    @Test func jamaisPlusLongQuePrevu() async throws {
        let s = Simulateur()
        try await s.connecter()
        let r = try await Lecteur().relever(s, complet: true, maximum: 0)
        #expect(r.mesures.map(\.grandeur) == [.tension12V] && r.echecs.count == 12 && r.echecs.allSatisfy { $0.erreur == .delaiDepasse })
        #expect(await !s.recues.contains { $0.hasPrefix("22") })
    }

    @Test func laTensionArriveDAbordEtLAnneauAvance() async throws {
        let s = Simulateur(), vus = Vus()
        try await s.connecter()
        let r = try await Lecteur().relever(s, complet: true, premiere: { await vus.noter("\($0.grandeur)", await s.recues.count) }, progression: { await vus.noter($0) })
        let premiere = await vus.premiere
        #expect(premiere?.0 == "tension12V" && premiere?.1 == 1)
        let p = await vus.parts
        #expect(p == p.sorted() && p.first! > 0 && abs(p.last! - 1) < 1e-9 && p.count > r.mesures.count + 6)
        // Le suivant ne redémarre pas le boîtier.
        let avant = await s.recues.count
        let t = try await Lecteur().relever(s, complet: true, chaud: true)
        let apres = await s.recues[avant...]
        #expect(t.mesures.map(\.valeur) == r.mesures.map(\.valeur) && !apres.contains("ATZ"))
    }

    @Test func deconnexionGardeCeQuiEstLu() async throws {
        let (r, _) = try await releve(.deconnexion)
        #expect(r.mesures.count == 5)
        #expect(r.echecs.count == 8)
    }

    @Test func suiteDuReleve() {
        #expect(Suite.apres(tension: 14.4, premierPlan: true) == .relireDans(60))
        #expect(Suite.apres(tension: 14.4, premierPlan: false) == .deconnecter(reprise: 900))
        #expect(Suite.apres(tension: 12.5, premierPlan: true) == .deconnecter(reprise: 900))
        #expect(900 <= Seuils().trouMax)
    }

    @Test func direct() async throws {
        let b = Simulateur(.conduite)
        try await b.connecter()
        try await Lecteur().preparerDirect(b)
        let a = try await Lecteur().lireDirect(b), c = try await Lecteur().lireDirect(b)
        #expect(Set(a.keys) == Set(Lecteur.direct))
        #expect(a[.courantPack] != c[.courantPack])
        #expect(await b.recues.allSatisfy { CommandeELM($0) != nil })
    }
}

private actor Vus {
    var premiere: (String, Int)?
    var parts: [Double] = []
    func noter(_ g: String, _ n: Int) { premiere = premiere ?? (g, n) }
    func noter(_ p: Double) { parts.append(p) }
}
