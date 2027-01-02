import Foundation

/// Un boîtier OBD : le Vgate, le simulateur, et plus tard le WiCAN PRO.
public protocol Boitier: Sendable {
    var source: Source { get }
    func connecter() async throws
    /// Envoie une commande et rend la réponse complète, sans le `>` final.
    func envoyer(_ c: CommandeELM) async throws -> String
    /// Écoute le bus sans rien y émettre, jusqu'à une trame entière ou la fin du délai. Le filtre est déjà réglé. Sans trame guettée, écoute jusqu'au bout.
    func ecouter(_ t: Trame?, delai: TimeInterval) async throws -> String
    func deconnecter() async
}

/// Ce que l'app montre de la liaison avec le boîtier.
public enum EtatBoitier: String, CaseIterable, Sendable {
    /// `attente` : l'app a libéré le boîtier après un relevé et le retrouvera seule.
    case aucun, recherche, connecte, attente, lecture, horsDePortee, endormi, bluetoothCoupe, autorisationRefusee, voitureMuette
}

public struct Releve: Sendable {
    public var mesures: [Mesure] = []
    /// Données attendues mais non lues, avec la réponse brute pour le diagnostic.
    public var echecs: [(grandeur: Grandeur, erreur: ErreurELM?, brute: String)] = []
    public var complet: Bool { echecs.isEmpty }
}

public struct Lecteur: Sendable {
    public var profil: Profil
    public init(profil: Profil = .e208) { self.profil = profil }

    /// La tension vue par le boîtier, sans interroger la voiture. Toujours la première commande d'une connexion.
    public func tension(_ b: some Boitier) async throws -> (valeur: Double, brute: String) {
        let brute = try await b.envoyer(.tension)
        return (try ReponseELM.tension(brute), brute)
    }

    /// Lit d'abord la tension du boîtier, avant tout échange avec la voiture. En automatique (`complet` absent), une tension
    /// sans recharge veut dire voiture éteinte : on s'arrête là, pour ne pas la garder éveillée. Une lecture partielle garde
    /// ce qui a été lu.
    public func relever(_ b: some Boitier, complet: Bool? = nil, seuils: Seuils = Seuils(), contexte: Contexte? = nil, maintenant: Date = Date(),
                        progression: @Sendable (Double) async -> Void = { _ in }) async throws -> Releve {
        var r = Releve()
        let id = UUID()
        func garder(_ g: Grandeur, _ v: Double, _ brute: String) {
            r.mesures.append(Mesure(date: maintenant, source: b.source, grandeur: g, brute: brute, valeur: v, releve: id,
                                    contexte: g == .tension12V ? contexte : nil))
        }

        let t = try await tension(b)
        garder(.tension12V, t.valeur, t.brute)
        guard complet ?? (t.valeur > seuils.enCharge) else { return r }

        do {
            try await demarrer(b)
            var faites = 0.0
            for calculateur in profil.calculateurs where profil.donnees.contains(where: { $0.calculateur == calculateur.nom }) {
                try await selectionner(calculateur, b)
                var muet = 0
                for d in profil.donnees where d.calculateur == calculateur.nom {
                    // Un calculateur qui ignore deux demandes de suite dort : inutile d'insister.
                    if muet >= 2 {
                        r.echecs.append((d.grandeur, .aucuneDonnee, ""))
                    } else {
                        let l = try await lire(d, calculateur, b)
                        if let v = l.valeur { garder(d.grandeur, v, l.brute); muet = 0 } else { r.echecs.append((d.grandeur, l.erreur, l.brute)) }
                        if l.erreur == .aucuneDonnee || l.erreur == .delaiDepasse { muet += 1 }
                    }
                    faites += 1
                    await progression(faites / Double(profil.donnees.count))
                }
            }
        } catch is ErreurELM {
            let connues = Set(r.mesures.map(\.grandeur) + r.echecs.map(\.grandeur))
            r.echecs += profil.donnees.filter { !connues.contains($0.grandeur) }.map { ($0.grandeur, .deconnecte, "") }
        }
        return r
    }

    /// Les valeurs de l'écran « En direct », toutes sur la batterie : pas besoin de changer de calculateur entre deux lectures.
    public static let direct: [Grandeur] = [.tensionPack, .courantPack, .charge, .energie, .temperature, .tension12VVoiture]

    public func preparerDirect(_ b: some Boitier) async throws {
        try await demarrer(b)
        if let c = calculateurDirect { try await selectionner(c, b) }
    }

    public func lireDirect(_ b: some Boitier) async throws -> [Grandeur: Double] {
        guard let c = calculateurDirect else { return [:] }
        var r: [Grandeur: Double] = [:]
        for g in Self.direct {
            guard let d = profil.donnees.first(where: { $0.grandeur == g }) else { continue }
            r[g] = try await lire(d, c, b).valeur
        }
        return r
    }

    private var calculateurDirect: Profil.Calculateur? { profil.calculateurs.first { $0.nom == "BMS" } }

    private func demarrer(_ b: some Boitier) async throws {
        for c in CommandeELM.demarrage { _ = try await b.envoyer(c) }
    }

    private func selectionner(_ c: Profil.Calculateur, _ b: some Boitier) async throws {
        for c in CommandeELM.selectionner(c, profil: profil) { _ = try await b.envoyer(c) }
    }

    /// Seule une déconnexion interrompt la lecture. Les autres erreurs ne coûtent que la valeur demandée.
    private func lire(_ d: Profil.Donnee, _ c: Profil.Calculateur, _ b: some Boitier) async throws -> (valeur: Double?, erreur: ErreurELM?, brute: String) {
        guard let commande = CommandeELM.lire(d, profil: profil) else { return (nil, .commandeInconnue, "") }
        var brute = ""
        do {
            brute = try await b.envoyer(commande)
            let o = try ReponseELM.octets(brute, identifiant: d.identifiant, reponse: c.reponse)
            guard let v = d.convertir(o), d.plausible(v) else { return (nil, .illisible, brute) }
            return (v, nil, brute)
        } catch ErreurELM.deconnecte {
            throw ErreurELM.deconnecte
        } catch let e as ErreurELM {
            return (nil, e, brute)
        }
    }
}

/// Ce que l'app fait de la liaison après un relevé.
public enum Suite: Equatable, Sendable {
    case relireDans(TimeInterval)
    /// Libère le boîtier, puis laisse iOS le retrouver après ce délai.
    case deconnecter(reprise: TimeInterval)

    /// Voiture éteinte ou app en arrière-plan : on rend la main. Un quart d'heure reste sous le trou permis pour établir
    /// les 2 heures de repos, tant que le boîtier ne dort pas. En trajet, on le retrouve dès la minute suivante :
    /// un arrêt pour quelques courses ne doit pas priver la suite de ses kWh.
    public static func apres(tension: Double, premierPlan: Bool, trajet: Bool = false, seuils: Seuils = Seuils()) -> Suite {
        tension > seuils.enCharge && (premierPlan || trajet) ? .relireDans(60) : .deconnecter(reprise: trajet ? 60 : 15 * 60)
    }
}
