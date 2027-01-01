import Foundation

/// Faux boîtier : répond comme un ELM327 relié à une e-208, octet pour octet.
public actor Simulateur: Boitier {
    public enum Scenario: String, CaseIterable, Sendable {
        case normal, reponseCoupee, sansReponse, deconnexion, batterieFaible, conduite
    }

    public nonisolated let source = Source.demo
    let scenario: Scenario
    let delai: Duration
    private var connecte = false
    private var calculateur: Profil.Calculateur?
    private var lectures = 0
    public private(set) var recues: [String] = []

    public init(_ scenario: Scenario = .normal, delai: Duration = .zero) {
        self.scenario = scenario
        self.delai = delai
    }

    static let valeurs: [String: [UInt8]] = [
        "D410": [0x90, 0x00], "D860": [0x00, 0x05, 0xD0], "D815": [0x18, 0xE0], "D816": [0x00, 0x01, 0x2C, 0x40],
        "D865": [0x08, 0x40], "D822": [0x38, 0x40], "D877": [0x39], "D86F": [0x0E, 0x74], "D870": [0x0E, 0x7E],
        "D49C": [0x00, 0xA5, 0xE6], "D434": [0xFD], "D854": [0x00],
    ]

    public func connecter() async throws {
        try await Task.sleep(for: delai)
        connecte = true
    }

    public func deconnecter() { connecte = false }

    public func envoyer(_ c: CommandeELM) async throws -> String {
        guard connecte else { throw ErreurELM.deconnecte }
        try await Task.sleep(for: delai)
        recues.append(c.texte)
        var tampon = TamponELM()
        // Par paquets de 20 octets, comme en Bluetooth, ou de 3 dans le scénario « réponse coupée ».
        let texte = Array(try repondre(c.texte) + "\r\r>")
        let taille = scenario == .reponseCoupee ? 3 : 20
        for i in stride(from: 0, to: texte.count, by: taille) {
            if let r = tampon.ajouter(String(texte[i..<min(i + taille, texte.count)])) { return r }
        }
        throw ErreurELM.delaiDepasse
    }

    private func repondre(_ t: String) throws -> String {
        if t == "ATZ" || t == "ATI" { return "ELM327 v2.3" }
        if t == "ATRV" { return scenario == .batterieFaible ? "12.1V" : scenario == .conduite ? "14.4V" : "12.6V" }
        if t.hasPrefix("ATSH") { calculateur = Profil.e208.calculateurs.first { t == "ATSH\($0.requete)" } }
        if t.hasPrefix("AT") { return "OK" }

        lectures += 1
        if scenario == .deconnexion, lectures > 4 { connecte = false; throw ErreurELM.deconnecte }
        guard scenario != .sansReponse, let c = calculateur, var v = Self.valeurs[String(t.dropFirst(2))] else { return "NO DATA" }
        if scenario == .conduite, t == "22D816" {
            // Une accélération puis une récupération, en boucle.
            let n = UInt32((1200 + 62 + 96 * sin(Double(lectures) / 13)) * 64)
            v = [24, 16, 8, 0].map { UInt8(n >> $0 & 0xFF) }
        }
        let message = [0x62] + ReponseELM.hexa(t.dropFirst(2))! + v
        return Self.trames(message, entete: c.reponse)
    }

    static func trames(_ m: [UInt8], entete: String) -> String {
        func ligne(_ o: [UInt8]) -> String {
            entete + (o + Array(repeating: 0, count: 8 - o.count)).map { String(format: "%02X", $0) }.joined()
        }
        if m.count <= 7 { return ligne([UInt8(m.count)] + m) }
        var l = [ligne([0x10 | UInt8(m.count >> 8), UInt8(m.count & 0xFF)] + m.prefix(6))]
        var reste = m.dropFirst(6), n: UInt8 = 1
        while !reste.isEmpty {
            l.append(ligne([0x20 | n] + reste.prefix(7)))
            reste = reste.dropFirst(7)
            n = (n + 1) & 0x0F
        }
        return l.joined(separator: "\r")
    }
}
