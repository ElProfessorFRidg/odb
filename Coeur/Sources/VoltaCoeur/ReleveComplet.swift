import Foundation

/// Tout ce que la voiture répond à un moment donné, sans rien interpréter. En comparer deux montre quel code bouge avec quoi.
public struct ReleveComplet: Codable, Identifiable, Sendable, Hashable {
    /// Ce que fait la voiture, choisi par l'utilisateur.
    public enum Moment: String, Codable, CaseIterable, Sendable {
        case contact, prete, frein, marcheArriere, feux, chauffage, clim, degivrage, enCharge, enRoulant, garee
        public var nom: String {
            switch self {
            case .contact: "Contact mis"
            case .prete: "Prête"
            case .frein: "Frein appuyé"
            case .marcheArriere: "Marche arrière"
            case .feux: "Feux allumés"
            case .chauffage: "Chauffage"
            case .clim: "Climatisation"
            case .degivrage: "Dégivrage"
            case .enCharge: "En charge"
            case .enRoulant: "En roulant"
            case .garee: "Garée"
            }
        }
    }

    public struct Lecture: Codable, Sendable, Hashable {
        public var calculateur, identifiant: String
        /// Les octets utiles en hexadécimal. Absents si le calculateur n'a rien donné.
        public var brut: String?
        /// Pourquoi, dans ce cas.
        public var refus: String?
        public var ms: Int
        public var id: String { "\(calculateur) \(identifiant)" }
        public var code: Code? { Code.e208.first { $0.id == id } }
        public var octets: [UInt8]? { brut.flatMap { ReponseELM.hexa($0) } }
    }

    /// Ce que montre la liste, sans ouvrir les centaines de lectures.
    public struct Fiche: Codable, Identifiable, Sendable, Hashable {
        public var id: UUID, date: Date, moment: Moment, lues, demandees: Int
    }

    public var id = UUID()
    public var date: Date
    public var moment: Moment
    /// Du GPS, en km/h, pendant un trajet. Jamais la position.
    public var vitesse: Double?
    public var lectures: [Lecture] = []
    public var lues: Int { lectures.count { $0.brut != nil } }
    public var fiche: Fiche { Fiche(id: id, date: date, moment: moment, lues: lues, demandees: lectures.count) }

    public init(date: Date, moment: Moment, vitesse: Double? = nil) { (self.date, self.moment, self.vitesse) = (date, moment, vitesse) }
}

extension Lecteur {
    /// Lit une fois chaque code documenté, et aucun autre. Un calculateur qui ne répond pas trois fois de suite est laissé tranquille.
    /// `pause` est appelée tous les 21 codes : pendant un trajet, l'énergie continue d'être mesurée.
    public func releverTout(_ b: some Boitier, _ moment: ReleveComplet.Moment, vitesse: Double? = nil, maintenant: Date = Date(),
                            progression: @Sendable (Double) async -> Void = { _ in }, pause: (() async throws -> Void)? = nil) async throws -> ReleveComplet {
        var r = ReleveComplet(date: maintenant, moment: moment, vitesse: vitesse)
        let codes = profil.calculateurs.map { c in (c, profil.codes.filter { $0.calculateur == c.nom }) }
        let total = Double(codes.map(\.1.count).reduce(0, +))
        for c in CommandeELM.demarrage { _ = try await b.envoyer(c) }
        for (calculateur, liste) in codes where !liste.isEmpty {
            for c in CommandeELM.selectionner(calculateur, profil: profil) { _ = try await b.envoyer(c) }
            var muet = 0
            for code in liste where muet < 3 {
                guard let commande = CommandeELM.lire(code, profil: profil) else { continue }
                if let pause, r.lectures.count % 21 == 20 {
                    try await pause()
                    for c in CommandeELM.selectionner(calculateur, profil: profil) { _ = try await b.envoyer(c) }
                }
                let debut = ContinuousClock.now
                var l = ReleveComplet.Lecture(calculateur: code.calculateur, identifiant: code.identifiant, brut: nil, refus: nil, ms: 0)
                do {
                    let o = try ReponseELM.octets(try await b.envoyer(commande), identifiant: code.identifiant, reponse: calculateur.reponse)
                    l.brut = o.map { String(format: "%02X", $0) }.joined()
                    muet = 0
                } catch ErreurELM.deconnecte {
                    throw ErreurELM.deconnecte
                } catch let e as ErreurELM {
                    l.refus = e.court
                    if e == .aucuneDonnee || e == .delaiDepasse { muet += 1 } else { muet = 0 }
                }
                l.ms = Int((ContinuousClock.now - debut) / .milliseconds(1))
                r.lectures.append(l)
                await progression(Double(r.lectures.count) / total)
            }
        }
        return r
    }
}

extension ErreurELM {
    /// Pour le fichier exporté.
    var court: String {
        switch self {
        case .refus(let c): String(format: "refus %02X", c)
        case .aucuneDonnee: "aucune donnée"
        case .erreurCAN: "erreur CAN"
        case .interrompue: "interrompue"
        case .commandeInconnue: "commande inconnue"
        case .illisible: "illisible"
        case .delaiDepasse: "délai dépassé"
        case .deconnecte: "déconnecté"
        }
    }
}

public struct Changement: Identifiable, Sendable, Hashable {
    public var code: Code
    public var avant, apres: String
    public var id: String { code.id }

    /// Les deux valeurs lisibles si la formule est connue, sinon les octets, raccourcis.
    public var textes: (avant: String, apres: String) { (Self.texte(code, avant), Self.texte(code, apres)) }

    public static func texte(_ c: Code, _ brut: String) -> String {
        if let v = ReponseELM.hexa(brut).flatMap(c.valeur) { return [Textes.nombre(v, max: abs(v) < 10 ? 2 : 1), c.unite].compactMap { $0 }.joined(separator: " ") }
        return brut.count <= 12 ? brut : "\(brut.prefix(8))…"
    }
}

extension ReleveComplet {
    /// Ce qui n'a pas la même réponse dans les deux, dans l'ordre de la liste.
    public func changements(depuis a: ReleveComplet) -> [Changement] {
        let avant = Dictionary(a.lectures.compactMap { l in l.brut.map { (l.id, $0) } }, uniquingKeysWith: { x, _ in x })
        return lectures.compactMap { l in
            guard let b = l.brut, let x = avant[l.id], x != b, let c = l.code else { return nil }
            return Changement(code: c, avant: x, apres: b)
        }
    }

    private struct Fichier: Codable {
        struct Ligne: Codable { var calculateur, identifiant, nom: String; var valeur: Double?; var unite, brut, refus: String?; var ms: Int }
        struct Un: Codable { var moment: String; var date: Date; var vitesseGPS: Double?; var lectures: [Ligne] }
        var format = "volta208-releves-complets"
        var version = 1
        var app: String
        var releves: [Un]
    }

    /// Un seul fichier pour tous les relevés. Ni position, ni numéro de série, ni nom du boîtier.
    public static func exporter(_ l: [ReleveComplet], app: String) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        func ligne(_ l: Lecture) -> Fichier.Ligne {
            let c = l.code
            let v: Double? = l.octets.flatMap { c?.valeur($0) }
            return .init(calculateur: l.calculateur, identifiant: l.identifiant, nom: c?.nom ?? "", valeur: v, unite: c?.unite, brut: l.brut, refus: l.refus, ms: l.ms)
        }
        let releves = l.sorted { $0.date < $1.date }.map { r in
            Fichier.Un(moment: r.moment.nom, date: r.date, vitesseGPS: r.vitesse.map { ($0 * 10).rounded() / 10 }, lectures: r.lectures.map(ligne))
        }
        return try e.encode(Fichier(app: app, releves: releves))
    }
}

/// Les relevés gardés sur l'iPhone. Au-delà de 60, le plus ancien part.
extension Base {
    public static let relevesMax = 60
    public var fichesReleves: [ReleveComplet.Fiche] { lire("releves") ?? [] }
    public func releve(_ id: UUID) -> ReleveComplet? { lire("releve \(id.uuidString)") }

    public func garder(_ r: ReleveComplet) throws {
        try ecrire("releve \(r.id.uuidString)", r)
        let l = (fichesReleves.filter { $0.id != r.id } + [r.fiche]).sorted { $0.date > $1.date }
        try ecrire("releves", Array(l.prefix(Self.relevesMax)))
        for f in l.dropFirst(Self.relevesMax) { try oublier("releve \(f.id.uuidString)") }
    }

    public func supprimerReleve(_ id: UUID) throws {
        try ecrire("releves", fichesReleves.filter { $0.id != id })
        try oublier("releve \(id.uuidString)")
    }
}
