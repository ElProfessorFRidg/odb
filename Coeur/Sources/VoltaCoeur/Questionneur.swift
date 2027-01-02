import Foundation

/// Pose les questions du relevé complet et du labo, voiture à l'arrêt. La vitesse passe avant la première, puis revient souvent : dès que la voiture roule, plus rien ne part.
struct Questionneur: Sendable {
    let profil: Profil
    private var calculateur: String?
    private var pret = false
    private var posees = 0
    private var controle: ContinuousClock.Instant?

    static let pas = 34, delai = Duration.seconds(5)

    init(_ profil: Profil) { self.profil = profil }

    mutating func poser(_ code: Code, _ b: some Boitier) async throws -> [UInt8] {
        if controle.map({ posees >= Self.pas || .now - $0 > Self.delai }) ?? true {
            if !pret { for c in CommandeELM.demarrage { _ = try await b.envoyer(c) }; pret = true }
            // Muet, le calculateur dort : la voiture ne roule pas.
            do { _ = try await demander(Direct.vitesse.code, b) } catch let e as ErreurELM where e != .deconnecte {}
            (posees, controle) = (0, .now)
        }
        posees += 1
        return try await demander(code, b)
    }

    private mutating func demander(_ code: Code, _ b: some Boitier) async throws -> [UInt8] {
        guard let c = profil.calculateurs.first(where: { $0.nom == code.calculateur }), let commande = CommandeELM.lire(code, profil: profil) else { throw ErreurELM.commandeInconnue }
        if calculateur != c.nom {
            for r in CommandeELM.selectionner(c, profil: profil) { _ = try await b.envoyer(r) }
            calculateur = c.nom
        }
        let o = try ReponseELM.octets(try await b.envoyer(commande), identifiant: code.identifiant, reponse: c.reponse)
        if code.id == Direct.vitesse.rawValue, code.valeur(o) ?? 0 > 3 { controle = nil; throw RefusLabo.roule }
        return o
    }
}
