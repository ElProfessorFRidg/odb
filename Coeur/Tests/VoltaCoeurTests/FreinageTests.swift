import Foundation
import Testing
@testable import VoltaCoeur

/// Freinages forts et part récupérée. Routes inventées, au milieu de l'océan.
struct FreinageTests {
    /// Une vitesse en km/h par seconde, le long d'une ligne droite.
    private func rouler(_ kmh: [Double], precision: Double = 5, pas: TimeInterval = 1) -> [PointGPS] {
        var x = 0.0
        return kmh.enumerated().map { i, v in
            x += v / 3.6 * pas
            return PointGPS(date: T0 + Double(i) * pas, position: Position(1, -30 + x / 111_178), vitesse: v / 3.6, precision: precision)
        }
    }

    /// Roule, ralentit de `a` m/s², puis tient la vitesse atteinte.
    private func freiner(_ de: Double, _ a: Double, jusqua fin: Double = 0) -> [Double] {
        Array(repeating: de, count: 8) + stride(from: de - a * 3.6, to: fin, by: -a * 3.6) + Array(repeating: fin, count: 8)
    }

    @Test func freinageFortCompteUneFois() {
        for (de, a, fin) in [(50, 5, 0), (90, 4.5, 30), (130, 6, 0), (50, 8, 0)] as [(Double, Double, Double)] {
            let p = rouler(freiner(de, a, jusqua: fin)), f = Freinage.reperer(p)
            #expect(f.count == 1)
            #expect(abs(f[0].avant * 3.6 - de) < 1 && abs(f[0].apres * 3.6 - fin) < 1)
            #expect(f[0].force > 3.5 && f[0].force <= a + 0.01)
            #expect(p.contains { $0.date == f[0].date && $0.position == f[0].position })
            #expect(BilanTrajet(p).freinages == 1)
        }
    }

    @Test func freinageNormalNeCompteJamais() {
        for a in [1.0, 2, 3] { #expect(Freinage.reperer(rouler(freiner(110, a))).isEmpty) }
        // Une manœuvre de parking, même brusque.
        #expect(Freinage.reperer(rouler(freiner(18, 5))).isEmpty)
        #expect(BilanTrajet(rouler(freiner(50, 2))).freinages == 0)
    }

    @Test func deuxFreinagesSepares() {
        #expect(Freinage.reperer(rouler(freiner(70, 5, jusqua: 30) + freiner(60, 5))).count == 2)
    }

    @Test func gpsFauxNeFreinePas() {
        var v = [Double](repeating: 50, count: 30)
        v[10] = 0; v[20] = 120
        #expect(Freinage.reperer(rouler(v)).isEmpty)
        #expect(Freinage.reperer(rouler(freiner(90, 6), precision: 40)).isEmpty)
        // Entré à 90 dans un tunnel, ressorti à l'arrêt : personne n'a vu comment.
        var p = rouler([Double](repeating: 90, count: 10) + [Double](repeating: 0, count: 10))
        p[10].coupure = true
        #expect(Freinage.reperer(p).isEmpty)
    }

    @Test func lecturesPlusEspacees() {
        #expect(Freinage.reperer(rouler([70, 70, 70, 70, 38, 6, 0, 0, 0], pas: 2)).count == 1)
        #expect(Freinage.reperer(rouler([70, 70, 70, 20, 0, 0], pas: 5)).isEmpty)
    }

    // MARK: Part récupérée

    private func energies(_ kw: [Double]) -> [PointEnergie] { kw.enumerated().map { PointEnergie(date: T0 + Double($0) * 10, puissance: $1) } }

    @Test func partRecuperee() {
        let e = BilanEnergie(energies([36, 36, 36, 36, 36, 0, -18, -18]), de: T0, a: T0 + 70)!
        // 36 kW pendant 40 s, puis la moitié pendant 10 s : 0,45 kWh. Retour : 0,075 kWh.
        #expect(abs(e.utilisee - 0.45) < 1e-9 && abs(e.recuperee - 0.075) < 1e-9)
        #expect(abs(e.part! - 1.0 / 6) < 1e-9)
        // Boîtier perdu à mi-chemin : on ne sait pas.
        #expect(BilanEnergie(energies([36, 36, 36, 36]), de: T0, a: T0 + 70)!.part == nil)
        // Presque rien d'utilisé : la division ne voudrait rien dire.
        #expect(BilanEnergie(energies([0.1, 0.1, -20, 0.1]), de: T0, a: T0 + 30)!.part == nil)
    }

    // MARK: Mise à jour

    @Test func ancienTrajetRecompte() throws {
        let b = try Base()
        let p = rouler(freiner(90, 5))
        var t = Trajet(debut: T0, fin: p.last!.date, verdict: .confirme, depart: p[0].position, arrivee: p.last!.position)
        t.resumer(p, [])
        let distance = t.bilan.distance
        t.bilan.freinages = nil
        try b.enregistrer(t, points: p)
        #expect(try b.trajets()[0].bilan.freinages == nil)
        #expect(try b.compterFreinages())
        let lu = try b.trajets()[0]
        #expect(lu.bilan.freinages == 1 && lu.bilan.distance == distance)
        #expect(try b.points(t.id).count == p.count)
        #expect(try !b.compterFreinages())
    }

    /// Le trajet en cours pendant la mise à jour garde ses chiffres.
    @Test func cumulAncienSeRelit() throws {
        var c = Cumul()
        rouler(freiner(50, 2)).forEach { c.ajouter($0) }
        var o = try JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as! [String: Any]
        o["guetteur"] = nil
        var bilan = o["bilan"] as! [String: Any]
        bilan["freinages"] = nil
        o["bilan"] = bilan
        var relu = try JSONDecoder().decode(Cumul.self, from: JSONSerialization.data(withJSONObject: o))
        #expect(relu.bilan.distance == c.bilan.distance && relu.bilan.freinages == nil)
        rouler(freiner(50, 6)).forEach { relu.ajouter($0) }
        #expect(relu.bilan.freinages == nil)
    }
}
