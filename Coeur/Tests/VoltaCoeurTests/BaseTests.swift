import Foundation
import Testing
@testable import VoltaCoeur

struct BaseTests {
    func fichier() -> String { FileManager.default.temporaryDirectory.appendingPathComponent("volta-\(UUID()).sqlite").path }

    @Test func toutRevientApresFermeture() throws {
        let f = fichier()
        defer { try? FileManager.default.removeItem(atPath: f) }
        let m = Demo.faible.mesures(maintenant: T0, calendrier: utc)
        let a = Alerte(date: T0, type: .faible, valeur: 12.1)
        var c = Carnet()
        c.remplacer(le: T0)
        try {
            let b = try Base(f)
            try b.enregistrer(m)
            try b.enregistrer([a])
            try b.ecrire("carnet", c)
        }()
        let b = try Base(f)
        #expect(Set(try b.toutes()) == Set(m))
        #expect(try b.alertes() == [a])
        #expect(b.lire("carnet", Carnet.self) == c)
        #expect(b.lire("absent", Carnet.self) == nil)
    }

    @Test func migrationGardeLesDonnees() throws {
        let f = fichier()
        defer { try? FileManager.default.removeItem(atPath: f) }
        let m = [v12(12.5, 0), v12(12.4, H, nil)]
        try { try Base(f).enregistrer(m) }()
        // La version suivante de l'app ajoute une table.
        let suivantes = Base.migrations + ["CREATE TABLE essai (x REAL); INSERT INTO essai VALUES (1)"]
        #expect(try Base(f, migrations: suivantes).toutes() == m)
        #expect(try Base(f, migrations: suivantes).toutes() == m) // pas rejouée
        #expect(throws: ErreurBase.self) { try Base(f) } // une version plus ancienne n'y touche pas
    }

    @Test func migrationRateeNeCasseRien() throws {
        let f = fichier()
        defer { try? FileManager.default.removeItem(atPath: f) }
        try { try Base(f).enregistrer([v12(12.5, 0)]) }()
        #expect(throws: ErreurBase.self) { try Base(f, migrations: Base.migrations + ["DROP TABLE mesures; ERREUR"]) }
        #expect(try Base(f).toutes().count == 1)
    }

    @Test func modifierEtSupprimer() throws {
        let b = try Base()
        var m = v12(12.5, 0)
        try b.enregistrer([m])
        m.valeur = 12.3
        try b.enregistrer([m])
        #expect(try b.toutes() == [m])
        try b.supprimer(m.id)
        #expect(try b.toutes().isEmpty)
    }

    @Test func unReleveParHeureAuDelaDUneSemaine() throws {
        let b = try Base()
        var m: [Mesure] = []
        for i in 0..<120 { // deux heures de conduite, il y a 10 jours, puis la même chose aujourd'hui
            for jour in [-10.0, 0] {
                let r = UUID(), d = T0.addingTimeInterval(jour * J - 7200 + Double(i) * 60)
                m += [Grandeur.tension12V, .charge, .sante].map { Mesure(date: d, source: .vgate, grandeur: $0, valeur: 50, releve: r) }
            }
        }
        try b.enregistrer(m)
        let v = try b.aAfficher(maintenant: T0)
        let vieux = v.filter { $0.date < T0.addingTimeInterval(-7 * J) }
        #expect(vieux.filter { $0.grandeur == .tension12V }.count == 120)
        #expect((2...3).contains(vieux.filter { $0.grandeur == .charge }.count))
        #expect(Set(vieux.filter { $0.grandeur == .charge }.map(\.releve)) == Set(vieux.filter { $0.grandeur == .sante }.map(\.releve)))
        #expect(v.filter { $0.date > T0.addingTimeInterval(-J) }.count == 360)
        #expect(try b.toutes().count == 720)
    }
}

struct EtalonnageEtJournalTests {
    @Test func decalage() throws {
        let e = try #require(Etalonnage(multimetre: 12.62, boitier: 12.5))
        #expect(e.decalage == 0.12)
        let m = Mesure(date: T0, source: .vgate, grandeur: .tension12V, brute: "12.5V", valeur: 12.5)
        #expect(e.appliquer(m).valeur == 12.62)
        #expect(e.appliquer(m).brute == "12.5V")
        #expect(e.appliquer(v12(12.5, 0, nil, .manuel)).valeur == 12.5)
        #expect(Etalonnage(multimetre: 14, boitier: 12.5) == nil)
    }

    @Test func journalSansNumeroDeSerie() {
        var j = Journal()
        j.noter("> 22D410")
        j.noter("6940562D4107C800000\r\r")
        j.noter("VF3ABCDEF12345678 puis E7810A71-73AE-499D-8C15-FAA9AEF0C3F2")
        let t = j.texte()
        #expect(t.contains("6940562D4107C800000"))
        #expect(!t.contains("VF3ABC") && !t.contains("E7810A71"))
        // Un boîtier qui laisse passer les trames du numéro de série. Les octets d'une mesure, eux, restent lisibles.
        var k = Journal()
        k.noter("← 38D 12 34 | 4B2 41 42 43 31 32 33\r4D2 3435363738394142\r3A8 00 38 39 38 38 39 38 38")
        #expect(k.lignes[0].texte == "← 38D 12 34 | 4B2 [masqué] | 4D2 [masqué] | 3A8 00 38 39 38 38 39 38 38", "\(k.lignes[0].texte)")
        for i in 0..<1000 { j.noter("\(i)") }
        #expect(j.lignes.count == Journal.max)
    }
}

struct ImportCSVTests {
    let long = """
    "SECONDS";"PID";"VALUE";"UNITS";"LATITUDE";"LONGTITUDE";
    "29720.1";"Battery SOH";"93,5";"%";"";"";
    "29720.4";"Tension 12V";"14,4";"V";"";"";
    "29721.0";"Battery SOH";"93,6";"%";"";"";
    "29790.0";"Battery SOH";"93,5";"%";"";"";
    "29790.5";"Calculated engine load";"12";"%";"";"";
    "29791.0";"State of charge";"250";"%";"";"";
    """
    let large = """
    time,"Battery SOC (%)","Odometer (km)","OBD Module Voltage (V)","Vide ()","Max cell voltage (V)",Latitude,Longtitude,
    23:59:50.000,62.5,,,,,1,2,
    23:59:51.200,,42470.3,12.6,,3.712,1,2,
    00:00:20.000,62.4,,,,,1,2,
    """

    @Test func formatLong() throws {
        let i = try ImportCSV(long, fichier: "2027-01-03_08-15-20.csv", calendrier: utc)
        #expect(!i.jourManquant)
        #expect(Dictionary(uniqueKeysWithValues: i.colonnes.map { ($0.nom, $0.grandeur) })
            == ["Battery SOH": .sante, "Tension 12V": .tension12V, "Calculated engine load": nil, "State of charge": .charge])
        let r = i.mesures()
        #expect(r.nouvelles.map(\.grandeur) == [.sante, .tension12V, .sante]) // une par minute, charge impossible écartée
        #expect(r.nouvelles[0].valeur == 93.5)
        #expect(r.nouvelles[0].brute == "93,5")
        #expect(ISO8601DateFormatter().string(from: r.nouvelles[0].date) == "2027-01-03T08:15:20Z")
        #expect(r.nouvelles[0].releve == r.nouvelles[1].releve)
        let encore = i.mesures(connues: r.nouvelles)
        #expect(encore.nouvelles.isEmpty && encore.doublons == 3)
    }

    @Test func formatLargeQuiPasseMinuit() throws {
        let i = try ImportCSV(large, fichier: "2026-12-31_23-59-50.csv", calendrier: utc)
        #expect(i.colonnes.map(\.grandeur) == [.charge, .kilometrage, .tension12V, .celluleMax])
        let m = i.mesures().nouvelles
        #expect(m.first { $0.grandeur == .celluleMax }?.valeur == 3712)
        #expect(ISO8601DateFormatter().string(from: m.last!.date) == "2027-01-01T00:00:20Z")
    }

    @Test func jourInconnu() throws {
        var i = try ImportCSV(long, fichier: "export.csv", jour: T0, calendrier: utc)
        #expect(i.jourManquant)
        i.choisirJour(T0.addingTimeInterval(-J), calendrier: utc)
        #expect(utc.isDate(i.mesures().nouvelles[0].date, inSameDayAs: T0.addingTimeInterval(-J)))
    }

    @Test func secondesDepuisLeDebut() throws {
        let t = "SECONDS;PID;VALUE;UNITS\n5;Battery SOH;93;%\n"
        let m = try ImportCSV(t, fichier: "2027-01-03_19-44-55.csv", calendrier: utc).mesures().nouvelles
        #expect(ISO8601DateFormatter().string(from: m[0].date) == "2027-01-03T19:44:55Z")
    }

    @Test func associationManuelle() throws {
        var i = try ImportCSV(long, fichier: "2027-01-03.csv", calendrier: utc)
        i.associer(i.colonnes[2].id, .sante)
        #expect(i.colonnes[0].grandeur == nil || i.colonnes[2].grandeur == nil)
    }

    @Test(arguments: [("", ErreurImport.vide), ("a;b\n1;2", .sansHeure), ("time;x\nabc;2", .sansHeure), ("time;x (V)\n08:00:00;", .sansValeur)])
    func fichiersRefuses(_ t: String, _ e: ErreurImport) { #expect(throws: e) { try ImportCSV(t, fichier: "x.csv") } }
}
