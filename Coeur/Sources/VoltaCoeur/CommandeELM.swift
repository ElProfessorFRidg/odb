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
