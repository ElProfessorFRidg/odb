import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import VoltaCoeur

private actor Parts { var l: [Double] = []; func noter(_ p: Double) { l.append(p) } }

struct LaboTests {
    private func hote(_ s: Simulateur, _ m: ModeLecture) async throws -> HoteLabo { try await s.connecter(); return HoteLabo(s, m) }

    // MARK: La liste blanche

    /// Ce que le labo ajoute : des filtres d'écoute. Pas une question de plus, et jamais le numéro de série.
    @Test func leLaboNAjouteQueDesFiltres() {
        let seules = (0...0xFFF).map { String(format: "%03X", $0) }.filter { CommandeELM(labo: "ATCRA" + $0) != nil }
        #expect(seules.count == 0x600 - 6 && seules.allSatisfy { $0 < "600" } && !seules.contains { ["492", "4B2", "4D2", "2B6", "336", "3B6"].contains($0) })
        #expect(CommandeELM(labo: "ATCF380") != nil && CommandeELM(labo: "ATCM7F0") != nil && CommandeELM(labo: "ATMA") != nil)
        for t in ["ATCF600", "ATCF6A2", "ATCM800", "ATCF38", "ATCF38D0", "ATCRA694", "ATCRA7E8", "ATCRA38d", "ATCRA+8D", "ATCF-01", "ATCRA", "ATAR", "ATSH6A2", "ATSH6AD", "ATFCSH6A2", "22D410", "0100", "3E00", "1003", "ATCSM0", "ATCAF1", "ATMA\r22D410", "ATPP21SV00", "38D", ""] {
            #expect(CommandeELM(labo: t) == nil, "\(t)")
        }
    }

    @Test(arguments: ["VCU F190", "VCU FFFF", "22D410", "BMS D410\r2E", "", "ABS D40C", "BMS"]) func codeInconnuRefuse(_ id: String) async throws {
        let s = Simulateur(), h = try await hote(s, .traction)
        await #expect(throws: RefusLabo.codeInconnu(id)) { _ = try await h.lire(id) }
        #expect(await s.recues.isEmpty)
    }

    @Test func enEcouteSeuleRienNEstDemande() async throws {
        let s = Simulateur(), h = try await hote(s, .ecoute)
        #expect(h.codes.isEmpty)
        await #expect(throws: RefusLabo.ecouteSeule) { _ = try await h.lire("BMS D410") }
        _ = try await h.toutEcouter(0.5)
        _ = try await h.ecouterGroupe("3A0", "7F0", 1)
        let r = await s.recues
        #expect(r.count > 200 && r.allSatisfy { $0.hasPrefix("AT") && CommandeELM(labo: $0) != nil && !$0.hasPrefix("ATSH") && !$0.hasPrefix("ATFC") })
    }

    @Test func leNumeroDeSerieNEntreJamais() async throws {
        let h = try await hote(Simulateur(), .freins)
        #expect(ReponseELM.trames("492 56 52 33\r4B2 31\r4D2 00\r2B6 30\r336 56\r3B6 41\r0F6 00 11\rSTOPPED") == ["0F6": ["0011"]])
        #expect(try await h.ecouterGroupe("490", "7F0", 2) == [:])
        for i in CommandeELM.tramesInterdites { await #expect(throws: RefusLabo.interdit(i)) { _ = try await h.ecouter(i, 1) } }
        #expect(Set(try await h.toutEcouter(1.2).keys).isDisjoint(with: CommandeELM.tramesInterdites))
    }

    // MARK: Ce qui revient

    @Test func toutEcouterTrouveCeQuiCircule() async throws {
        let s = Simulateur(), h = try await hote(s, .ecoute), parts = Parts()
        let r = try await h.toutEcouter(1.2) { await parts.noter($0) }
        #expect(Set(r.keys) == Set(Trame.e208.map(\.identifiant) + ["0F2", "0F6"]))
        #expect(r["3A8"]!.allSatisfy { $0.count == 12 })
        let p = await parts.l
        #expect(p == p.sorted() && abs(p.last! - 1) < 1e-9)
    }

    /// Les moments suivants n'écoutent que là où la voiture parle, et n'y perdent rien.
    @Test func reecouterVaPlusVite() async throws {
        let s = Simulateur(), h = try await hote(s, .ecoute)
        let tout = try await h.reecouter(1.2), premiere = await s.recues.count { $0 == "ATMA" }
        let encore = try await h.reecouter(1.2), seconde = await s.recues.count { $0 == "ATMA" } - premiere
        #expect(Set(encore.keys) == Set(tout.keys) && !tout.isEmpty)
        #expect(premiere > 96 && seconde < 20, "\(premiere) puis \(seconde) écoutes")
    }

    /// Un groupe trop bavard est coupé en deux, et rien ne s'y perd.
    @Test func groupeQuiDeborde() async throws {
        let s = Simulateur(), h = try await hote(s, .ecoute)
        let r = try await h.toutEcouter(4)
        #expect(r["38D"]!.count == 100 && r["0F2"] != nil && r["3CD"] != nil)
        #expect(await s.recues.contains("ATCM7F8"))
    }

    @Test func onNeCapteToutQuALArret() async throws {
        let h = try await hote(Simulateur(.conduite), .ecoute)
        await #expect(throws: RefusLabo.roule) { _ = try await h.ecouterGroupe("3A0", "7F0", 20) }
        await #expect(throws: RefusLabo.roule) { _ = try await h.toutEcouter(1) }
    }

    /// En roulant, la vitesse est la seule question qui part. Et si la voiture démarre en cours de script, les questions s'arrêtent.
    @Test func leLaboNeQuestionnePasEnRoulant() async throws {
        let s = Simulateur(.conduite), h = try await hote(s, .freins)
        for c in h.codes.prefix(5) { await #expect(throws: RefusLabo.roule) { _ = try await h.lire(c.id) } }
        #expect(await Set(s.recues.filter { $0.hasPrefix("22") }) == ["22D402"])

        let garee = Simulateur(.silencieuse), g = try await hote(garee, .freins)
        var lus = 0
        for c in g.codes { if lus == 50 { await garee.partir() }; do { _ = try await g.lire(c.id); lus += 1 } catch RefusLabo.roule { break } }
        #expect(lus >= 50 && lus <= 50 + Questionneur.pas, "\(lus) questions")
    }

    @Test func lireEtEcouterSEnchainent() async throws {
        let s = Simulateur(), h = try await hote(s, .freins)
        // Lancées ensemble, comme un script peut le faire.
        async let a = h.lire("BMS D410"), b = h.ecouter("3A8", 1), c = h.lire("ABS D40C"), d = h.lire("BMS D815")
        let (x, y, z, w) = try await (a, b, c, d)
        #expect(x?.valeur == 72 && x?.unite == "%" && y.first == "000000009000" && z?.brut == "00" && w?.valeur == 398)
        let r = await s.recues
        #expect(r.allSatisfy { CommandeELM($0, profil: .e208Freins) != nil || CommandeELM(labo: $0) != nil })
        // Après une écoute, le boîtier repart de zéro avant la première question.
        let m = r.lastIndex(of: "ATMA")!
        if let q = r[m...].first(where: { $0.hasPrefix("22") }) { #expect(r[m...].firstIndex(of: "ATZ")! < r[m...].firstIndex(of: q)!) }
    }

    @Test func voitureMuette() async throws {
        let h = try await hote(Simulateur(.sansReponse), .traction)
        #expect(try await h.lire("BMS D410") == nil)
        #expect(try await h.ecouter("38D", 0.5) == [])
        await #expect(throws: RefusLabo.tropLong) { _ = try await h.ecouter("38D", 31) }
    }

    // MARK: Lien et résultat

    @Test func lien() {
        let cle = String(repeating: "k", count: 64)
        let a = AccesLabo(URL(string: "volta208://labo?hote=labo.exemple.fr&cle=\(cle)")!)
        #expect(a?.hote == "labo.exemple.fr" && a?.cle == cle)
        let r = a!.requete("POST", "resultats", Data("{}".utf8))
        #expect(r.url?.absoluteString == "https://labo.exemple.fr/resultats" && r.value(forHTTPHeaderField: "Authorization") == "Bearer \(cle)")
        for t in ["volta208://labo?hote=labo.exemple.fr&cle=court", "https://labo?hote=labo.exemple.fr&cle=\(cle)", "volta208://autre?hote=labo.exemple.fr&cle=\(cle)", "volta208://labo?hote=a.fr/x?&cle=\(cle)", "volta208://labo?hote=moi@a.fr&cle=\(cle)", "volta208://labo?cle=\(cle)"] {
            #expect(AccesLabo(URL(string: t)!) == nil, "\(t)")
        }
    }

    @Test func resultatAllerRetour() throws {
        var r = ResultatLabo(date: T0, script: .integre, app: "1", lecture: .freins)
        let v = try JSONDecoder().decode(JSONLibre.self, from: Data(#"{"a":[1,true,null,"é"],"b":{"c":2.5}}"#.utf8))
        r.notes = [.init(t: 1, cle: "x", valeur: v)]
        let j = try r.json()
        #expect(try ResultatLabo.lire(j) == r)
        #expect(!String(decoding: j, as: UTF8.self).contains("position") && ScriptLabo.integre.code.contains("reecouter"))
    }
}
