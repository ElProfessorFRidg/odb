import Foundation
import Testing
@testable import VoltaCoeur

struct ReleveCompletTests {
    private func lire(_ s: Simulateur, _ m: ReleveComplet.Moment) async throws -> ReleveComplet { try await Lecteur().releverTout(s, m, maintenant: T0) }

    @Test func litChaqueCodeUneFoisEtAucunAutre() async throws {
        let s = Simulateur()
        try await s.connecter()
        let r = try await lire(s, .prete), recues = await s.recues
        #expect(r.lectures.map(\.id).sorted() == Code.e208.map(\.id).sorted())
        // Seule la vitesse revient : avant la première question, puis au moins toutes les 34.
        let demandes = DirectTests.demandes(recues), vitesse = "VCU D402"
        #expect(demandes.filter { $0 != vitesse }.sorted() == Code.e208.map(\.id).filter { $0 != vitesse }.sorted())
        #expect(demandes.first == vitesse)
        #expect(demandes.split(separator: vitesse).allSatisfy { $0.count <= 34 })
        #expect(recues.allSatisfy { CommandeELM($0) != nil })
        #expect(r.lues == r.lectures.count)
        // Les 108 cellules arrivent entières.
        #expect(r.lectures.first { $0.id == "BMS D440" }?.octets?.count == 240)
    }

    @Test func comparerMontreCeQuiABouge() async throws {
        let s = Simulateur()
        try await s.connecter()
        let a = try await lire(s, .prete)
        #expect(a.changements(depuis: a).isEmpty)
        await s.changer(.init(frein: true))
        let b = try await lire(s, .frein)
        #expect(b.changements(depuis: a).map(\.id) == ["VCU D403", "VCU D463", "VCU D4B7"])
        await s.changer(.init(feux: true))
        let c = try await lire(s, .feux).changements(depuis: a)
        #expect(c.map(\.id) == ["Chargeur D829"])
        #expect(c[0].textes == ("31 A", "50 A"))
        await s.changer(.init(chauffage: true))
        #expect(try await lire(s, .chauffage).changements(depuis: a).map(\.id) == ["BMS D816", "VCU D8FB"])
    }

    @Test func voitureEndormie() async throws {
        let s = Simulateur(.sansReponse)
        try await s.connecter()
        let r = try await lire(s, .garee)
        // Trois essais par calculateur, jamais plus.
        #expect(r.lues == 0 && r.lectures.count <= 3 * 4 && r.lectures.allSatisfy { $0.refus == "aucune donnée" })
    }

    @Test func coupureRienDAMoitie() async throws {
        let s = Simulateur(.deconnexion)
        try await s.connecter()
        await #expect(throws: ErreurELM.deconnecte) { try await lire(s, .contact) }
    }

    @Test func fichierExporte() async throws {
        let s = Simulateur()
        try await s.connecter()
        let a = try await lire(s, .prete)
        var b = try await lire(s, .frein)
        b.date = T0 + 60
        let d = try ReleveComplet.exporter([b, a], app: "0.0.0")
        let o = try JSONSerialization.jsonObject(with: d) as! [String: Any], l = o["releves"] as! [[String: Any]]
        #expect(l.map { $0["moment"] as! String } == ["Prête", "Frein appuyé"])
        let un = (l[0]["lectures"] as! [[String: Any]]).first { $0["identifiant"] as! String == "D815" }!
        #expect(un["brut"] as! String == "18E0" && un["valeur"] as! Double == 398 && un["nom"] as! String == "Tension" && un["unite"] as! String == "V")
        let frein = (l[0]["lectures"] as! [[String: Any]]).first { $0["identifiant"] as! String == "D403" }!
        #expect(frein["etat"] as! String == "Relâché")
        // Ni lieu, ni numéro de série, ni kilométrage.
        let texte = String(decoding: d, as: UTF8.self).lowercased()
        for mot in ["latitude", "longitude", "position", "f190", "f18c", "d49c", "vlink"] { #expect(!texte.contains(mot)) }
        #expect(try JSONDecoder().decode([ReleveComplet].self, from: JSONEncoder().encode([a, b])) == [a, b])
    }

    @Test func soixanteRelevesGardes() throws {
        let b = try Base()
        let l = (0..<62).map { ReleveComplet(date: T0 + Double($0), moment: .prete) }
        for r in l { try b.garder(r) }
        #expect(b.fichesReleves.count == 60 && b.fichesReleves.first?.id == l[61].id)
        #expect(b.releve(l[0].id) == nil && b.releve(l[2].id) == l[2])
        try b.supprimerReleve(l[61].id)
        #expect(b.fichesReleves.count == 59 && b.releve(l[61].id) == nil)
    }
}
