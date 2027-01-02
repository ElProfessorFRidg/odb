import Foundation

/// La seule porte vers la voiture. Une commande n'existe que si la liste blanche l'accepte :
/// les réglages AT prévus, et la lecture 0x22 des identifiants du profil. Aucune écriture possible.
public struct CommandeELM: Hashable, Sendable {
    public let texte: String

    public static let reset = CommandeELM(sure: "ATZ")
    public static let identite = CommandeELM(sure: "ATI")
    public static let tension = CommandeELM(sure: "ATRV")
    /// Écho, sauts de ligne et espaces coupés, en-têtes affichés, CAN 11 bits à 500 kbit/s.
    public static let demarrage = ["ATZ", "ATE0", "ATL0", "ATS0", "ATH1", "ATSP6"].map { CommandeELM(sure: $0) }

    private static let reglages: Set<String> = ["ATZ", "ATI", "ATRV", "ATE0", "ATL0", "ATS0", "ATH1", "ATSP6", "ATFCSD300000", "ATFCSM1"]

    private init(sure texte: String) { self.texte = texte }

    /// `nil` si la commande n'est pas dans la liste blanche.
    public init?(_ texte: String, profil: Profil = .e208) {
        let calculateurs = profil.calculateurs.flatMap { ["ATSH\($0.requete)", "ATFCSH\($0.requete)", "ATCRA\($0.reponse)"] }
        let lecture = texte.hasPrefix("22") && Self.lisible(String(texte.dropFirst(2)), profil: profil)
        guard lecture || Self.reglages.contains(texte) || calculateurs.contains(texte) else { return nil }
        self.texte = texte
    }

    // MARK: Écoute seule

    /// Le mode écoute de l'ELM327 : il n'émet rien sur le bus, même pas un accusé de réception. `ATCSM1` le lui impose, `ATCAF0` rend les octets tels quels.
    /// Les espaces sont gardés : sans eux, certains boîtiers oublient l'identifiant de la trame.
    public static let preparerEcoute = ["ATS1", "ATCAF0", "ATCSM1"].map { CommandeELM(sure: $0) }
    public static let ecouter = CommandeELM(sure: "ATMA")
    public static func filtrer(_ t: Trame) -> CommandeELM { CommandeELM(sure: "ATCRA\(t.identifiant)") }

    /// La liste blanche de l'écoute, à part : aucune question à la voiture, aucune adresse de calculateur.
    public init?(ecoute texte: String) {
        let permis = Set((Self.demarrage + Self.preparerEcoute + [Self.ecouter, .tension, .identite] + Trame.e208.map(Self.filtrer)).map(\.texte))
        guard permis.contains(texte) else { return nil }
        self.texte = texte
    }

    // MARK: Labo, à l'arrêt

    /// Ces six trames diffusent le numéro de série de la voiture : elles ne sont jamais écoutées seules, et disparaissent dès la réception quand leur groupe l'est.
    public static let tramesInterdites: Set<String> = ["492", "4B2", "4D2", "2B6", "336", "3B6"]

    /// Le labo entend tout ce qui circule, de 000 à 5FF. Les adresses de diagnostic, au-dessus, restent dehors.
    /// Une trame seule (`ATCRA`), ou un groupe par filtre et masque (`ATCF`, `ATCM`). Toujours sans rien émettre.
    public init?(labo texte: String) {
        if let c = CommandeELM(ecoute: texte) { self = c; return }
        let valeur = texte.dropFirst(5).description, n = Int(valeur, radix: 16)
        guard let n, valeur.count == 3, valeur == String(format: "%03X", n) else {
            guard texte.hasPrefix("ATCF") || texte.hasPrefix("ATCM") else { return nil }
            let v = String(texte.dropFirst(4))
            guard v.count == 3, let n = Int(v, radix: 16), v == String(format: "%03X", n), n <= (texte.hasPrefix("ATCF") ? 0x5FF : 0x7FF) else { return nil }
            self.texte = texte
            return
        }
        guard texte.hasPrefix("ATCRA"), n <= 0x5FF, !Self.tramesInterdites.contains(valeur) else { return nil }
        self.texte = texte
    }

    static func lisible(_ identifiant: String, profil: Profil = .e208) -> Bool {
        profil.donnees.contains { $0.identifiant == identifiant } || profil.codes.contains { $0.identifiant == identifiant }
    }

    /// Réglages à envoyer avant d'interroger un calculateur.
    public static func selectionner(_ c: Profil.Calculateur, profil: Profil = .e208) -> [CommandeELM] {
        ["ATSH\(c.requete)", "ATCRA\(c.reponse)", "ATFCSH\(c.requete)", "ATFCSD300000", "ATFCSM1"]
            .compactMap { CommandeELM($0, profil: profil) }
    }

    public static func lire(_ d: Profil.Donnee, profil: Profil = .e208) -> CommandeELM? {
        CommandeELM("22\(d.identifiant)", profil: profil)
    }

    public static func lire(_ c: Code, profil: Profil = .e208) -> CommandeELM? { CommandeELM("22\(c.identifiant)", profil: profil) }
}
