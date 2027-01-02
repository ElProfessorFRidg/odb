import Testing
@testable import VoltaCoeur

struct ProfilTests {
    func valeur(_ g: Grandeur, _ octets: [UInt8]) -> Double? {
        Profil.e208.donnees.first { $0.grandeur == g }!.convertir(octets)
    }

    @Test func formules() {
        #expect(valeur(.charge, [0x7C, 0x80]) == 62.25)
        #expect(valeur(.sante, [0x00, 0x05, 0xE0]) == 94)
        #expect(valeur(.tensionPack, [0x18, 0xE0]) == 398)
        #expect(valeur(.courantPack, [0x00, 0x01, 0x2C, 0x00]) == 0)
        #expect(valeur(.courantPack, [0x00, 0x01, 0x2C, 0x80]) == 2)
        #expect(valeur(.energie, [0x07, 0x40]) == 29)
        #expect(valeur(.tension12VVoiture, [0x38, 0x40]) == 14.4)
        #expect(valeur(.temperature, [0x3C]) == 20)
        #expect(valeur(.celluleMin, [0x0E, 0x74]) == 3700)
    }

    @Test func kilometrageAuDelaDe65535() { #expect(valeur(.kilometrage, [0x01, 0x11, 0x70]) == 70000) }
    @Test func temperatureExterieureNegative() { #expect(valeur(.temperatureExterieure, [0xFB]) == -5) }
    @Test func reponseTropCourte() { #expect(valeur(.sante, [0x00, 0x05]) == nil) }

    @Test func chaqueDonneeAUnCalculateur() {
        #expect(Profil.e208.donnees.count == 12)
        for d in Profil.e208.donnees { #expect(Profil.e208.calculateur(de: d) != nil) }
    }
}
