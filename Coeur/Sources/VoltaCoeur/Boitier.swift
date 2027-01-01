import Foundation

/// Un boîtier OBD : le Vgate, le simulateur, et plus tard le WiCAN PRO.
public protocol Boitier: Sendable {
    var source: Source { get }
    func connecter() async throws
    /// Envoie une commande et rend la réponse complète, sans le `>` final.
    func envoyer(_ c: CommandeELM) async throws -> String
    func deconnecter() async
}

/// Ce que l'app montre de la liaison avec le boîtier.
public enum EtatBoitier: String, CaseIterable, Sendable {
    case aucun, recherche, connecte, lecture, horsDePortee, endormi, bluetoothCoupe, autorisationRefusee, voitureMuette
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

    /// Lit d'abord la tension du boîtier, avant tout échange avec la voiture. En automatique (`complet` absent),
    /// une tension sans recharge veut dire voiture éteinte : on s'arrête là pour ne pas la garder éveillée. Une lecture partielle garde ce qui a été lu.
    public func relever(_ b: some Boitier, complet: Bool? = nil, seuils: Seuils = Seuils(), contexte: Contexte? = nil, maintenant: Date = Date(),
                        progression: @Sendable (Double) async -> Void = { _ in }) async throws -> Releve {
        var r = Releve()
        let id = UUID()
        func garder(_ g: Grandeur, _ v: Double, _ brute: String) {
            r.mesures.append(Mesure(date: maintenant, source: b.source, grandeur: g, brute: brute, valeur: v, releve: id,
                                    contexte: g == .tension12V ? contexte : nil))
        }

        let brute = try await b.envoyer(.tension)
        let tension = try ReponseELM.tension(brute)
        garder(.tension12V, tension, brute)
        guard complet ?? (tension > seuils.enCharge) else { return r }

        for c in CommandeELM.demarrage { _ = try await b.envoyer(c) }
        var faites = 0.0
        for calculateur in profil.calculateurs {
            for c in CommandeELM.selectionner(calculateur, profil: profil) { _ = try await b.envoyer(c) }
            for d in profil.donnees where d.calculateur == calculateur.nom {
                guard let c = CommandeELM.lire(d, profil: profil) else { continue }
                var brute = ""
                do {
                    brute = try await b.envoyer(c)
                    let o = try ReponseELM.octets(brute, identifiant: d.identifiant, reponse: calculateur.reponse)
                    if let v = d.convertir(o), d.plausible(v) { garder(d.grandeur, v, brute) } else { r.echecs.append((d.grandeur, nil, brute)) }
                } catch ErreurELM.deconnecte {
                    let lues = Set(r.mesures.map(\.grandeur)), ratees = Set(r.echecs.map(\.grandeur))
                    r.echecs += profil.donnees.filter { !lues.contains($0.grandeur) && !ratees.contains($0.grandeur) }
                        .map { ($0.grandeur, .deconnecte, "") }
                    return r
                } catch let e as ErreurELM {
                    r.echecs.append((d.grandeur, e, brute))
                }
                faites += 1
                await progression(faites / Double(profil.donnees.count))
            }
        }
        return r
    }
}
