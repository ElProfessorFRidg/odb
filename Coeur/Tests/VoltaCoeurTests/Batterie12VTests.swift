import Foundation
import Testing
@testable import VoltaCoeur

let H = 3600.0, J = 86400.0
/// Un jour à midi UTC, pour que les regroupements par jour ne dépendent pas de la machine.
let T0 = Date(timeIntervalSince1970: 1_750_000_000 - 1_750_000_000.truncatingRemainder(dividingBy: 86400) + 43200)
let utc = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()

func v12(_ v: Double, _ s: Double, _ c: Contexte? = .arretConfirme, _ source: Source = .vgate) -> Mesure {
    Mesure(date: T0.addingTimeInterval(s), source: source, grandeur: .tension12V, valeur: v, contexte: c)
}

struct Batterie12VTests {
    let regles = Batterie12V(calendrier: utc)
    func bilan(_ m: [Mesure], a s: Double? = nil) -> Bilan12V {
        regles.bilan(m, maintenant: s.map { T0.addingTimeInterval($0) } ?? m.map(\.date).max()!)
    }
    func alerte(_ m: [Mesure], _ journal: [Alerte] = [], a s: Double? = nil) -> Alerte? {
        let fin = s.map { T0.addingTimeInterval($0) } ?? m.map(\.date).max()!
        return .pour(regles.bilan(m, maintenant: fin), journal: journal, seuils: regles.seuils, maintenant: fin)
    }

    // Les 7 cas obligatoires

    @Test("Cas 1 : 14,4 V voiture allumée") func cas1() {
        let m = [v12(14.4, 0, .allumee)]
        #expect(bilan(m).enCharge)
        // Le lendemain, personne ne sait si elle charge encore.
        #expect(bilan(m, a: 600).enCharge && !bilan(m, a: 1300).enCharge && !bilan(m, a: J).enCharge)
        #expect(bilan(m).statut == nil)
        #expect(alerte(m) == nil)
    }

    @Test("Cas 2 : 12,3 V trente minutes après 14,4 V") func cas2() {
        for contexte in [nil, Contexte.arretConfirme] {
            let m = [v12(14.4, 0, nil), v12(12.3, H / 2, contexte)]
            #expect(bilan(m).etatDerniere == .incertaine)
            #expect(alerte(m) == nil)
        }
    }

    @Test("Cas 3 : 12,15 V puis 12,18 V à 3 h d'écart") func cas3() {
        let m = [v12(12.15, 0), v12(12.18, 3 * H)]
        #expect(bilan(m).statut == .faible)
        let a = alerte(m)
        #expect(a?.type == .faible)
        #expect(a?.valeur == 12.18)
        #expect(alerte(m + [v12(12.17, 6 * H)], [a!]) == nil)
    }

    @Test("Cas 4 : 11,95 V au repos") func cas4() {
        #expect(bilan([v12(11.95, 0)]).statut == .urgent)
        #expect(alerte([v12(11.95, 0)])?.type == .urgent)
    }

    @Test("Cas 5 : 12,3 V au repos, environ 62 %") func cas5() {
        #expect(abs(Batterie12V.chargeEstimee(12.3) - 62.5) < 0.01)
        #expect(Batterie12V.chargeEstimee(11.5) == 0)
        #expect(Batterie12V.chargeEstimee(12.9) == 100)
        #expect(abs(Batterie12V.chargeEstimee(12.2) - 50) < 0.01)
    }

    @Test("Cas 6 : trois jours sans données") func cas6() {
        let m = [0, 1, 2, 5, 6].map { v12(12.6, $0 * J) }
        let s = Courbe.segments(m.map { (date: $0.date, valeur: $0.valeur) }, trou: 2 * J)
        #expect(s.map(\.count) == [3, 2])
    }

    @Test("Cas 7 : batterie remplacée") func cas7() {
        let vieux = (0..<20).map { v12(12.9 - Double($0) * 0.01, Double($0) * J) }
        let neuf = [v12(12.7, 21 * J), v12(12.7, 22 * J)]
        #expect(bilan(vieux).statut == .surveiller)
        let r = Batterie12V(pose: T0.addingTimeInterval(20.5 * J), calendrier: utc).bilan(vieux + neuf, maintenant: T0.addingTimeInterval(22 * J))
        #expect(r.statut == .bonne)
        #expect(r.tendance == .pasAssez(jours: 2))
    }

    // Repos

    @Test func reposMesureParLeBoitier() {
        let suite = (0...13).map { v12(12.5, Double($0) * 600, nil) }
        #expect(bilan(suite).etatDerniere == .repos)
        #expect(bilan(Array(suite.prefix(12))).etatDerniere == .incertaine) // 1 h 50 seulement
        #expect(bilan(Array(suite.prefix(13))).etatDerniere == .repos) // exactement 2 h
        #expect(bilan([suite[0], suite[13]]).etatDerniere == .incertaine) // trou de plus de 2 h
    }

    @Test func rechargeJusteAvantLes2Heures() {
        let m = [v12(14.2, -300, nil)] + (1...13).map { v12(12.5, Double($0) * 600, nil) }
        #expect(bilan(Array(m.dropLast())).etatDerniere == .incertaine) // la série ne couvre pas 2 h
        #expect(bilan(m).etatDerniere == .repos)
    }

    @Test func releveSeulSansConfirmation() {
        #expect(bilan([v12(12.1, 0, nil)]).etatDerniere == .incertaine)
        #expect(bilan([v12(12.1, 0, .arretRecent)]).etatDerniere == .incertaine)
        #expect(alerte([v12(11.5, 0, nil)]) == nil)
    }

    @Test func entre13Et13Virgule2() { #expect(bilan([v12(13.1, 0)]).etatDerniere == .incertaine) }

    // Statut

    @Test func deuxMesuresTropProches() { #expect(bilan([v12(12.15, 0), v12(12.15, H / 2)]).statut == .surveiller) }

    @Test func faibleAvecMesuresRapprochees() {
        #expect(bilan((0...6).map { v12(12.15, Double($0) * 600) }).statut == .faible)
    }

    @Test func uneBonneMesureCoupeLaSerie() {
        #expect(bilan([v12(12.15, 0), v12(12.5, H), v12(12.15, 3 * H)]).statut == .surveiller)
    }

    @Test func retourApresTroisMesures() {
        let bas = [v12(12.15, 0), v12(12.15, 2 * H)]
        let haut = (1...3).map { v12(12.6, 4 * J + Double($0) * H) }
        #expect(bilan(bas + haut.prefix(2)).statut == .faible)
        #expect(bilan(bas + haut).statut == .bonne)
        // Au-dessus du seuil, mais pas de 0,05 V.
        #expect(bilan(bas + (1...4).map { v12(12.22, 4 * J + Double($0) * H) }).statut == .faible)
        #expect(bilan(bas + (1...3).map { v12(12.25, 4 * J + Double($0) * H) }).statut == .surveiller)
    }

    @Test func baisseLenteSurveillee() {
        let m = (0..<20).map { v12(12.9 - Double($0) * 0.006, Double($0) * J) }
        #expect(bilan(m).statut == .surveiller)
        #expect(bilan(Array(m.prefix(13))).tendance == .pasAssez(jours: 13))
        guard case .mesuree(let p) = bilan(m).tendance else { Issue.record("tendance absente"); return }
        #expect(abs(p + 0.18) < 0.001)
    }

    @Test func inconnuApres7Jours() {
        #expect(bilan([v12(12.6, 0)], a: 6.9 * J).statut == .bonne)
        #expect(bilan([v12(12.6, 0)], a: 7.1 * J).statut == nil)
        #expect(bilan([v12(11.9, 0)], a: 8 * J).statut == .urgent)
        #expect(bilan([v12(12.6, 0)], a: 7.1 * J).derniereAuRepos != nil)
    }

    // Alertes

    @Test func uneAlerteParPeriodeDe72Heures() {
        let m = [v12(12.15, 0), v12(12.15, 2 * H)]
        let j = [alerte(m)!]
        #expect(alerte(m + [v12(12.1, 70 * H)], j) == nil)
        #expect(alerte(m + [v12(12.1, 75 * H)], j)?.type == .faible)
        #expect(alerte(m + [v12(11.9, 3 * H)], j)?.type == .urgent)
        #expect(alerte(m, j, a: 100 * H) == nil) // pas de nouvelle mesure
    }

    @Test func surveillerUneSeuleFois() {
        let m = [v12(12.3, 0)]
        let j = [alerte(m)!]
        #expect(j[0].type == .surveiller)
        #expect(alerte(m + [v12(12.3, 10 * J)], j) == nil)
    }

    @Test func pasDAlerteQuandCaVaMieux() {
        let m = [v12(12.15, 0), v12(12.15, 2 * H)] + (1...3).map { v12(12.3, 5 * J + Double($0) * H) }
        #expect(bilan(m).statut == .surveiller)
        #expect(alerte(m, [Alerte(date: T0.addingTimeInterval(2 * H), type: .faible)]) == nil)
    }

    @Test func chargeBasseSurDemande() {
        var s = Seuils()
        #expect(Alerte.chargeBasse(10, journal: [], seuils: s) == nil)
        s.alerteChargeBasse = true
        #expect(Alerte.chargeBasse(10, journal: [], seuils: s)?.type == .chargeBasse)
        #expect(Alerte.chargeBasse(25, journal: [], seuils: s) == nil)
    }
}

struct GrosseBatterieTests {
    func releve(_ jour: Double, _ v: [Grandeur: Double]) -> [Mesure] {
        let id = UUID()
        return v.map { Mesure(date: T0.addingTimeInterval(jour * J), source: .vgate, grandeur: $0, valeur: $1, releve: id) }
    }

    @Test func perteParDixMilleKm() {
        let b = GrosseBatterie()
        let m = (0...10).flatMap { releve(Double($0), [.sante: 95 - Double($0) * 0.1, .kilometrage: 40_000 + Double($0) * 500]) }
        #expect(abs(b.perte(m)! - 2) < 0.001)
        #expect(b.perte(Array(m.prefix(4))) == nil) // 500 km
        #expect(b.sante(m, maintenant: T0.addingTimeInterval(10 * J)) == 94.5)
    }

    @Test func cellulesSansCourant() {
        let b = GrosseBatterie()
        let calme = releve(0, [.celluleMin: 3690, .celluleMax: 3702, .courantPack: -2])
        let roule = releve(1, [.celluleMin: 3600, .celluleMax: 3702, .courantPack: 80])
        #expect(b.ecartCellules(calme + roule)?.ecart == 12)
        #expect(b.ecartCellules(roule) == nil)
    }
}

struct PerformanceTests {
    @Test(.timeLimit(.minutes(1))) func troisAnsDeMesures() {
        // 3 ans, une mesure au repos toutes les 6 heures.
        let m = (0..<4380).map { v12(12.6 - Double($0 % 7) * 0.01, Double($0) * 6 * H) }
        let t = ContinuousClock().measure { _ = Batterie12V(calendrier: utc).bilan(m, maintenant: m.last!.date) }
        print("bilan de 4 380 mesures :", t)
        #expect(t < .seconds(5))
    }
}
