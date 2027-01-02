import Foundation

/// Faux boîtier : répond comme un ELM327 relié à une e-208, octet pour octet.
public actor Simulateur: Boitier {
    public enum Scenario: String, CaseIterable, Sendable {
        case normal, reponseCoupee, sansReponse, deconnexion, batterieFaible, conduite
        /// Une voiture récente : rien ne circule sur la prise sans question.
        case silencieuse
    }

    public nonisolated let source = Source.demo
    public private(set) var scenario: Scenario
    let delai: Duration
    private var connecte = false
    private var calculateur: Profil.Calculateur?
    private var filtre = ""
    private var valeur = 0, masque = 0
    private var lectures = 0
    /// En secondes : une commande prend autant de temps qu'avec un vrai boîtier.
    private var temps = 5.0
    public private(set) var recues: [String] = []
    /// Ce qui change dans la voiture entre deux relevés complets.
    public var moment = Moment()
    public struct Moment: Sendable {
        public var frein = false, feux = false, chauffage = false, cable = false, rapport = 0
        public init(frein: Bool = false, feux: Bool = false, chauffage: Bool = false, cable: Bool = false, rapport: Int = 0) {
            (self.frein, self.feux, self.chauffage, self.cable, self.rapport) = (frein, feux, chauffage, cable, rapport)
        }
        /// La démo montre des différences vraisemblables entre deux relevés complets.
        public init(_ m: ReleveComplet.Moment) {
            self.init(frein: m == .frein || m == .marcheArriere, feux: m == .feux, chauffage: m == .chauffage || m == .degivrage, cable: m == .enCharge, rapport: m == .marcheArriere ? 1 : 0)
        }
    }
    public func changer(_ m: Moment) { moment = m }
    /// La voiture, à l'arrêt jusque-là, se met à rouler.
    public func partir() { scenario = .conduite }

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
        // Une démo laissée ouverte ne remplit pas la mémoire.
        if recues.count >= 20_000 { recues.removeFirst(10_000) }
        recues.append(c.texte)
        temps += 0.055
        var tampon = TamponELM()
        // Par paquets de 20 octets, comme en Bluetooth, ou de 3 dans le scénario « réponse coupée ».
        let texte = Array(try repondre(c.texte) + "\r\r>")
        let taille = scenario == .reponseCoupee ? 3 : 20
        for i in stride(from: 0, to: texte.count, by: taille) {
            if let r = tampon.ajouter(String(texte[i..<min(i + taille, texte.count)])) { return r }
        }
        throw ErreurELM.delaiDepasse
    }

    /// Quelques trames, puis l'arrêt, comme un ELM327 interrompu par un caractère.
    public func ecouter(_ t: Trame?, delai attente: TimeInterval) async throws -> String {
        guard connecte else { throw ErreurELM.deconnecte }
        recues.append(CommandeELM.ecouter.texte)
        guard let t else { return try await capter(attente) }
        guard scenario != .sansReponse, scenario != .silencieuse, filtre == t.identifiant else {
            try await Task.sleep(for: delai)
            temps += attente
            return "STOPPED"
        }
        try await Task.sleep(for: delai)
        temps += 0.03 + Double(min(t.periode, 1000)) / 2000
        let ligne = t.identifiant + " " + trame(t.identifiant, t.octets).map { String(format: "%02X", $0) }.joined(separator: " ")
        // La dernière ligne est coupée par l'arrêt.
        return [ligne, String(ligne.prefix(11)), "STOPPED"].joined(separator: "\r")
    }

    /// Tout ce qui passe le filtre. Au-delà d'un certain débit, un vrai boîtier déborde et s'arrête.
    private func capter(_ attente: TimeInterval) async throws -> String {
        try await Task.sleep(for: delai)
        defer { temps += attente }
        guard scenario != .sansReponse, scenario != .silencieuse else { return "STOPPED" }
        let inventees = ["492": 1000, "4B2": 1000, "0F2": 10, "0F6": 500]
        let vues = Trame.e208.map { ($0.identifiant, $0.periode, $0.octets) } + inventees.map { ($0, $1, 8) }.sorted { $0.0 < $1.0 }
        var l: [(Double, String)] = []
        for (i, periode, n) in vues where entend(i) {
            let debut = temps
            for k in 0..<Int(attente * 1000 / Double(periode)) {
                let d = Double(k * periode) / 1000
                temps = debut + d
                l.append((d, i + " " + trame(i, n).map { String(format: "%02X", $0) }.joined(separator: " ")))
            }
            temps = debut
        }
        l.sort { $0.0 < $1.0 }
        return (l.prefix(300).map(\.1) + [l.count > 300 ? "BUFFER FULL" : "STOPPED"]).joined(separator: "\r")
    }

    private func entend(_ i: String) -> Bool {
        if !filtre.isEmpty { return filtre == i }
        guard let n = Int(i, radix: 16) else { return false }
        return n & masque == valeur & masque
    }

    /// Ce que la voiture diffuse. Tout est inventé.
    private func trame(_ i: String, _ taille: Int) -> [UInt8] {
        let c = Conduite(scenario == .conduite ? temps : 0), roule = scenario == .conduite
        var o = [UInt8](repeating: 0, count: taille)
        func poser(_ v: Double, _ ou: Int, _ n: Int) { let x = Int64(v.rounded()); for k in 0..<n { o[ou + k] = UInt8(truncatingIfNeeded: x >> (8 * Int64(n - 1 - k))) } }
        let kmh = c.vitesse * 3.6, freine = moment.frein || roule && c.freine
        switch i {
        case "38D": poser(kmh * 100, 0, 2); poser((c.acceleration + 14) * 12.5, 4, 1)
        case "30D": for (k, e) in [0, 0.07, -0.04, 0.03].enumerated() { poser(max(0, kmh * 100 + kmh * e), 2 * k, 2) }
        case "3CD": poser(c.lateral * 20, 0, 2); poser(c.lacet * 10, 2, 2); poser(((freine ? c.pression : 0) + 55) * 10 * 16, 5, 2); o[6] |= freine ? 1 : 0
        case "208": poser(c.couple * 128, 5, 2)
        case "412": o[0] = freine ? 0x20 : 0
        case "489": o[0] = UInt8(roule ? 3 : moment.rapport)
        case "3AD": o[3] = roule || moment.rapport != 0 ? 0 : 1
        case "3A8": poser(72 * 512, 4, 2)
        case "5C3": poser(398 * 4 * 32, 0, 2)
        case "3F4": for k in 1...7 { o[k] = UInt8(56 + k % 3) }
        case "5C1": (o[5], o[6]) = (roule ? 77 : 58, roule ? 92 : 59)
        case "5B2": o[2] = 74
        case "44E": poser(14_400, 0, 2)
        case "4A2": o[1] = moment.cable ? 0 : 0x40
        case "552": poser(42_470, 4, 3)
        default: break
        }
        return o
    }

    private func repondre(_ t: String) throws -> String {
        if t == "ATZ" || t == "ATI" { return "ELM327 v2.3" }
        if t == "ATRV" { return scenario == .batterieFaible ? "12.1V" : scenario == .conduite || scenario == .silencieuse ? "14.4V" : "12.6V" }
        if t.hasPrefix("ATSH") { calculateur = Profil.e208Freins.calculateurs.first { t == "ATSH\($0.requete)" } }
        if t == "ATZ" { (filtre, valeur, masque) = ("", 0, 0) }
        if t.hasPrefix("ATCRA") { filtre = String(t.dropFirst(5)) }
        if t.hasPrefix("ATCF"), let n = Int(t.dropFirst(4), radix: 16) { (filtre, valeur) = ("", n) }
        if t.hasPrefix("ATCM"), let n = Int(t.dropFirst(4), radix: 16) { (filtre, masque) = ("", n) }
        if t.hasPrefix("AT") { return "OK" }

        lectures += 1
        if scenario == .deconnexion, lectures > 4 { connecte = false; throw ErreurELM.deconnecte }
        guard scenario != .sansReponse, let c = calculateur else { return "NO DATA" }
        let did = String(t.dropFirst(2))
        // Un code demandé au mauvais calculateur est refusé, comme dans la vraie voiture.
        guard let v = octets(c.nom, did) else { return Self.trames([0x7F, 0x22, 0x31], entete: c.reponse) }
        let message = [0x62] + ReponseELM.hexa(t.dropFirst(2))! + v
        return Self.trames(message, entete: c.reponse)
    }

    /// La réponse d'un calculateur. Tout est inventé.
    private func octets(_ calculateur: String, _ did: String) -> [UInt8]? {
        func n(_ v: Double, _ taille: Int) -> [UInt8] { let x = Int64(v.rounded()); return (0..<taille).reversed().map { UInt8(truncatingIfNeeded: x >> (8 * Int64($0))) } }
        let c = Conduite(scenario == .conduite ? temps : 0), roule = scenario == .conduite
        switch "\(calculateur) \(did)" {
        case "VCU D402", "VCU D802": return n(c.vitesse * 3.6 * 128, 2)
        case "VCU D8D9": return n(c.moteur * 10, 2)
        case "VCU D8D0", "VCU D880": return n(c.couple * 10, 2)
        case "Moteur DCB6": return n(c.couple * 32, 2)
        case "Moteur DC5B": return n((c.couple + 1638.3) * 10, 2)
        case "VCU D8CF", "Moteur DC00": return n(c.regime, 2)
        case "VCU D407": return n(c.accelerateur * 2, 1)
        case "VCU D403", "VCU D463", "VCU D4B7": return [moment.frein || roule && c.freine ? 1 : 0]
        case "VCU D4E7", "VCU D85D", "VCU D8C2": return [UInt8(roule ? 3 : moment.rapport)]
        case "VCU D819": return [6]
        case "VCU D818": return [3]
        case "VCU D8C5": return [roule || moment.rapport != 0 ? 0 : 1]
        case "VCU D8CD": return n(roule ? 41 : 19, 2)
        case "VCU D8CE": return n(roule ? 33 : 18, 2)
        case "VCU D8D6": return n(roule ? 29 : 18, 2)
        case "VCU D8F9": return n(roule ? 284 : 181, 2)
        case "VCU D8FB": return n(moment.chauffage ? 523 : roule ? 447 : 214, 2)
        case "VCU D496": return n(36, 2)
        case "Moteur DC04": return n((roule ? 37 : 18) * 64, 2)
        case "Moteur DC10": return n((roule ? 34 : 18) * 64, 2)
        case "Moteur DC6E": return n((roule ? 31 : 18) * 64, 2)
        case "Moteur DC70": return n((roule ? 52 : 19) * 64, 2)
        case "Moteur DC71": return n((roule ? 63 : 20) * 64, 2)
        case "VCU D80F": return n(398 * 2, 2)
        case "VCU D465": return n(1013, 2)
        case "VCU D46C": return n(150 * 128, 2)
        case "VCU D822": return n(1440, 2)
        case "VCU D8E2", "Chargeur D828": return [144]
        case "Chargeur D826": return [roule ? 33 : 18]
        case "BMS D813", "Chargeur D813": return [2]
        case "ABS D40C": return n(moment.frein || roule && c.freine ? c.pression : 0, 1)
        case "ABS D444": return [moment.frein || roule && c.freine ? 1 : 0]
        case "ABS D45A": return n((c.acceleration + 40.96) * 50, 2)
        case "ABS D415": return n((c.acceleration + 14) * 12.5, 1)
        case "ABS D40E": return n(c.lateral * 10 + 127, 1)
        case "ABS D40B": return n(c.lacet + 127, 1)
        case "ABS D400", "ABS D401", "ABS D402", "ABS D403", "ABS D404": return n(c.vitesse * 360, 2)
        case "ABS D405": return [144]
        case "ABS D479": return [134]
        case "ABS D426": return [roule || moment.rapport != 0 ? 0 : 1]
        case "ABS D409": return [1]
        case "ABS D435", "ABS D436", "ABS D437", "ABS D438", "ABS D43C": return [7]
        case "BMS D87D": return [55]
        case "BMS D817": return [60]
        case "BMS D871": return n((-94 + 500) * 128, 4)
        case "BMS D873": return n((138 + 500) * 128, 4)
        case "Chargeur D829": return n(31 + (moment.feux ? 19 : 0), 1)
        case "Chargeur D82B": return n(moment.cable ? 231 : 0, 2)
        case "Chargeur D854", "Chargeur D855": return [moment.cable ? 100 : 0]
        case "Chargeur D8AA", "VCU D8AA": return [moment.cable ? 0 : 3]
        case "BMS D816" where roule: return n((c.batterie * 1000 / 398 + 1200) * 64, 4)
        case "BMS D816" where moment.chauffage: return n((13.5 + 1200) * 64, 4)
        case "BMS D440": return (0..<120).flatMap { n($0 < 108 ? 3702 + Double($0 * 7 % 11) : 0, 2) }
        case "BMS D442": return (0..<54).map { UInt8(55 + $0 * 5 % 6) }
        case "BMS D4B5": return (0..<108).flatMap { n((93 + Double($0 * 5 % 17) / 4) * 16, 2) }
        default:
            let p = Profil.e208Freins
            if p.donnees.contains(where: { $0.calculateur == calculateur && $0.identifiant == did }) { return Self.valeurs[did] }
            guard let c = p.codes.first(where: { $0.calculateur == calculateur && $0.identifiant == did }) else { return nil }
            return [UInt8](repeating: 0, count: c.octets.map { $0 + (c.debut ?? 4) - 4 } ?? 2)
        }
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
