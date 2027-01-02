import Foundation
import Testing
@testable import VoltaCoeur

struct PresentationTests {
    func contraste(_ a: UInt32, _ b: UInt32) -> Double {
        func l(_ c: UInt32) -> Double {
            func k(_ d: UInt32) -> Double { let v = Double(c >> d & 0xFF) / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * k(16) + 0.7152 * k(8) + 0.0722 * k(0)
        }
        let (x, y) = (l(a), l(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test(arguments: [("93,1 %", "93,1", "%"), ("18,2 kWh/100 km", "18,2", "kWh/100 km"), ("1,4\u{00A0}m/s²", "1,4", "m/s²"), ("– km/h", "–", "km/h"), ("14\u{00A0}min", "14", "min"),
                      ("+120 −80 m", "+120 −80", "m"), ("12 345 km", "12 345", "km"), ("1\u{00A0}h\u{00A0}05", "1\u{00A0}h\u{00A0}05", ""), ("À surveiller", "À surveiller", ""), ("–", "–", "")])
    func nombreEtUnite(_ t: String, _ n: String, _ u: String) { #expect(Textes.couper(t) == (n, u)) }

    @Test func contrastes() {
        typealias P = Palette
        var paires = [(P.texte, P.fond), (P.texte, P.surface), (P.texteDoux, P.fond), (P.texteDoux, P.surface),
                      (P.marque, P.fond), (P.marque, P.surface), (P.surMarque, P.marqueVive), (P.surMarque, P.marqueHaute), (P.surMarque, P.marqueBasse), (P.texte, P.relief), (P.marque, P.relief),
                      (P.texteDoux, P.relief)]
        for a in Affichage12V.allCases { paires += [(a.encre, a.aplat), (a.encre, P.fond), (a.encre, P.surface)] }
        for (a, b) in paires {
            #expect(contraste(a.clair, b.clair) >= 4.5)
            #expect(contraste(a.sombre, b.sombre) >= 4.5)
        }
    }

    @Test func nombres() {
        #expect(Textes.volts(12.4) == "12,4\u{00A0}V")
        #expect(Textes.volts(12.45) == "12,45\u{00A0}V")
        #expect(Textes.volts(12) == "12,0\u{00A0}V")
        #expect(Textes.nombre(70000) == "70\u{202F}000")
        #expect(Textes.nombre(1_234_567.5) == "1\u{202F}234\u{202F}567,5")
        #expect(Textes.nombre(-0.18, max: 2) == "−0,18")
        #expect(Textes.nombre(-0.01) == "0")
        #expect(Textes.nombre(100) == "100")
        #expect(Textes.tendance(.mesuree(parMois: -0.18)) == "−0,18\u{00A0}V en 30 jours")
        #expect(Textes.lireTension("12,45 V") == 12.45)
        #expect(Textes.lireTension("12.4") == 12.4)
        #expect(Textes.lireTension("124") == nil)
        #expect(Textes.lireTension("") == nil)
    }

    @Test func ages() {
        func a(_ s: Double, _ long: Bool = false) -> String { Textes.age(T0, maintenant: T0.addingTimeInterval(s), long: long) }
        #expect(a(10) == "à l’instant")
        #expect(a(3 * H) == "il y a 3\u{00A0}h")
        #expect(a(3 * H, true) == "il y a 3\u{00A0}heures")
        #expect(a(H, true) == "il y a 1\u{00A0}heure")
        #expect(a(5 * J) == "il y a 5\u{00A0}jours")
    }

    @Test(arguments: [(Demo.bonne, Affichage12V.bonne), (.surveiller, .surveiller), (.faible, .faible), (.urgent, .urgent),
                      (.enCharge, .enCharge), (.aConfirmer, .bonne), (.anciennes, .bonne), (.vide, .inconnu)])
    func demos(_ d: Demo, _ attendu: Affichage12V) {
        let m = d.mesures(maintenant: T0, calendrier: utc)
        let b = Batterie12V(calendrier: utc).bilan(m, maintenant: T0)
        #expect(Affichage12V(b) == attendu)
        #expect(m.allSatisfy { $0.source == .demo && $0.date <= T0 })
    }

    @Test func sauvegardeIdentiqueApresImport() throws {
        var c = Carnet()
        c.remplacer(le: T0)
        let s = Sauvegarde(mesures: Demo.bonne.mesures(maintenant: T0, calendrier: utc), alertes: [Alerte(date: T0, type: .faible, valeur: 12.1)], seuils: Seuils(), carnet: c,
                           etalonnage: Etalonnage(multimetre: 12.6, boitier: 12.5, date: T0))
        let r = try Sauvegarde.lire(s.json())
        #expect(r.mesures == s.mesures)
        #expect(r.alertes == s.alertes)
        #expect(r.carnet == c)
        #expect(r.etalonnage?.decalage == 0.1)
    }

    @Test func csvSansFormule() {
        let m = Mesure(date: T0, source: .manuel, grandeur: .tension12V, brute: "=1+1;\"x\"", valeur: 12.4, contexte: .arretConfirme)
        let t = Sauvegarde(mesures: [m], alertes: [], seuils: Seuils(), carnet: Carnet()).csv()
        #expect(t.contains(";manuel;tension12V;12,4;V;\"'=1+1;\"\"x\"\"\";arretConfirme\r\n"))
    }
}
