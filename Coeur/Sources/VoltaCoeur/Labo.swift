import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Le script servi par le labo.
public struct ScriptLabo: Codable, Sendable, Hashable {
    public var version: Int
    public var nom: String
    public var code: String
    public init(version: Int, nom: String, code: String) { (self.version, self.nom, self.code) = (version, nom, code) }

    /// Celui de la démo, et de la première fois sans réseau.
    public static let integre: ScriptLabo = {
        guard let url = Bundle.module.url(forResource: "tout-capter", withExtension: "js"), let t = try? String(contentsOf: url, encoding: .utf8) else { fatalError("tout-capter.js manquant") }
        return ScriptLabo(version: 0, nom: "Tout capter", code: t)
    }()
}

/// L'adresse du labo et la clé de l'iPhone, lues dans le lien `volta208://labo?hote=…&cle=…`.
public struct AccesLabo: Codable, Sendable, Hashable {
    public var hote, cle: String

    public init?(_ lien: URL) {
        guard lien.scheme == "volta208", lien.host == "labo", let q = URLComponents(url: lien, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        let v = { (n: String) in q.first { $0.name == n }?.value ?? "" }
        let (hote, cle) = (v("hote"), v("cle"))
        guard hote.wholeMatch(of: /[A-Za-z0-9.-]+(:[0-9]{1,5})?/) != nil, hote.contains("."), cle.wholeMatch(of: /[A-Za-z0-9_-]{32,128}/) != nil else { return nil }
        (self.hote, self.cle) = (hote, cle)
    }

    /// Toujours en HTTPS.
    public func requete(_ methode: String, _ chemin: String, _ corps: Data? = nil) -> URLRequest {
        var r = URLRequest(url: URL(string: "https://\(hote)/\(chemin)")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        r.httpMethod = methode
        r.httpBody = corps
        r.setValue("Bearer \(cle)", forHTTPHeaderField: "Authorization")
        if corps != nil { r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return r
    }
}

/// N'importe quelle valeur JSON : ce qu'un script note reste tel quel.
public enum JSONLibre: Codable, Sendable, Hashable {
    case rien, vrai(Bool), nombre(Double), texte(String), liste([JSONLibre]), objet([String: JSONLibre])

    public init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if c.decodeNil() { self = .rien }
        else if let v = try? c.decode(Bool.self) { self = .vrai(v) }
        else if let v = try? c.decode(Double.self) { self = .nombre(v) }
        else if let v = try? c.decode(String.self) { self = .texte(v) }
        else if let v = try? c.decode([JSONLibre].self) { self = .liste(v) }
        else { self = .objet(try c.decode([String: JSONLibre].self)) }
    }

    public func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        switch self {
        case .rien: try c.encodeNil()
        case .vrai(let v): try c.encode(v)
        case .nombre(let v): try c.encode(v)
        case .texte(let v): try c.encode(v)
        case .liste(let v): try c.encode(v)
        case .objet(let v): try c.encode(v)
        }
    }
}

/// Ce qu'un script a rapporté. Ni position, ni numéro de série, ni nom du boîtier.
public struct ResultatLabo: Codable, Identifiable, Sendable, Hashable {
    public struct Note: Codable, Sendable, Hashable {
        public var t: Double; public var cle: String; public var valeur: JSONLibre
        public init(t: Double, cle: String, valeur: JSONLibre) { (self.t, self.cle, self.valeur) = (t, cle, valeur) }
    }
    public var id = UUID()
    public var date: Date
    public var script: String
    public var version: Int
    public var app: String
    public var lecture: ModeLecture
    public var duree = 0.0
    public var notes: [Note] = []
    public var erreur: String?

    public init(date: Date, script: ScriptLabo, app: String, lecture: ModeLecture) {
        (self.date, self.script, self.version, self.app, self.lecture) = (date, script.nom, script.version, app, lecture)
    }

    public func json() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }
    public static func lire(_ d: Data) throws -> ResultatLabo {
        let e = JSONDecoder()
        e.dateDecodingStrategy = .iso8601
        return try e.decode(ResultatLabo.self, from: d)
    }
}

public enum RefusLabo: Error, Equatable, Sendable {
    case codeInconnu(String), interdit(String), ecouteSeule, roule, pasDeSilence, tropLong

    public var texte: String {
        switch self {
        case .codeInconnu(let c): "Code inconnu : \(c)"
        case .interdit(let c): "Trame refusée : \(c)"
        case .ecouteSeule: "Impossible en écoute seule"
        case .roule: "La voiture roule"
        case .pasDeSilence: "Le boîtier refuse l’écoute"
        case .tropLong: "Trop long"
        }
    }
}

/// Ce qu'un script a le droit de faire, et rien d'autre. Le script choisit quoi lire et quand ; la liste blanche, elle, est ici.
public actor HoteLabo {
    public struct Lu: Codable, Sendable, Equatable { public var id, nom, brut, texte: String; public var valeur: Double?; public var unite: String? }
    public struct Entree: Codable, Sendable { public var id, nom, calculateur: String; public var unite: String? }

    private let b: any Boitier
    public nonisolated let lecture: ModeLecture
    private enum Etat: Equatable { case neuf, questions(String?), ecoute }
    private var etat = Etat.neuf
    /// Deux demandes lancées ensemble par le script passent l'une après l'autre.
    private var file: Task<Void, Never>?
    /// Les groupes où `toutEcouter` a entendu quelque chose.
    private var entendus: [(debut: Int, taille: Int)]?

    public init(_ b: any Boitier, _ lecture: ModeLecture) { (self.b, self.lecture) = (b, lecture) }

    public nonisolated var codes: [Entree] {
        lecture == .ecoute ? [] : lecture.profil.codes.map { .init(id: $0.id, nom: $0.nom, calculateur: $0.calculateur, unite: $0.unite) }
    }

    private func aSonTour<T: Sendable>(_ f: @escaping @Sendable () async throws -> T) async throws -> T {
        let avant = file
        let t = Task { await avant?.value; try Task.checkCancellation(); return try await f() }
        file = Task { _ = try? await t.value }
        return try await withTaskCancellationHandler { try await t.value } onCancel: { t.cancel() }
    }

    // MARK: Questions

    /// Un code documenté. `nil` si la voiture n'y répond pas.
    public func lire(_ id: String) async throws -> Lu? { try await aSonTour { try await self.lireSeul(id) } }

    private func lireSeul(_ id: String) async throws -> Lu? {
        guard lecture != .ecoute else { throw RefusLabo.ecouteSeule }
        let profil = lecture.profil
        guard let code = profil.codes.first(where: { $0.id == id }), let c = profil.calculateurs.first(where: { $0.nom == code.calculateur }),
              let commande = CommandeELM.lire(code, profil: profil) else { throw RefusLabo.codeInconnu(id) }
        if case .questions = etat {} else {
            for r in CommandeELM.demarrage { _ = try await b.envoyer(r) }
            etat = .questions(nil)
        }
        if etat != .questions(c.nom) {
            for r in CommandeELM.selectionner(c, profil: profil) { _ = try await b.envoyer(r) }
            etat = .questions(c.nom)
        }
        do {
            let o = try ReponseELM.octets(try await b.envoyer(commande), identifiant: code.identifiant, reponse: c.reponse)
            return Lu(id: id, nom: code.nom, brut: o.map { String(format: "%02X", $0) }.joined(), texte: code.texte(o), valeur: code.valeur(o), unite: code.unite)
        } catch ErreurELM.deconnecte { throw ErreurELM.deconnecte } catch is ErreurELM { return nil }
    }

    // MARK: Écoute

    /// Une trame pendant quelques secondes.
    public func ecouter(_ i: String, _ duree: Double) async throws -> [String] {
        try await aSonTour { try await self.capter([CommandeELM(labo: "ATCRA\(i)")], i, duree).trames[i] ?? [] }
    }

    /// Un groupe de trames : `380` et `7F0` donnent de 380 à 38F.
    public func ecouterGroupe(_ filtre: String, _ masque: String, _ duree: Double) async throws -> [String: [String]] {
        try await aSonTour { try await self.capter([CommandeELM(labo: "ATCF\(filtre)"), CommandeELM(labo: "ATCM\(masque)")], filtre, duree).trames }
    }

    private func capter(_ filtres: [CommandeELM?], _ nom: String, _ duree: Double) async throws -> (trames: [String: [String]], deborde: Bool) {
        guard duree > 0, duree <= 30 else { throw RefusLabo.tropLong }
        guard !filtres.contains(where: { $0 == nil }) else { throw RefusLabo.interdit(nom) }
        if etat != .ecoute {
            etat = .neuf
            for c in CommandeELM.demarrage { _ = try await b.envoyer(c) }
            for c in CommandeELM.preparerEcoute { guard try await b.envoyer(c).contains("OK") else { throw RefusLabo.pasDeSilence } }
            etat = .ecoute
        }
        for c in filtres.compactMap({ $0 }) { _ = try await b.envoyer(c) }
        let r = try await b.ecouter(nil, delai: duree)
        // Un filtre mal tenu par le boîtier ne fait entrer aucune adresse de diagnostic.
        return (ReponseELM.trames(r).filter { $0.key < "600" }, ReponseELM.deborde(r))
    }

    /// Tout ce que la voiture diffuse, groupe par groupe, sans rien lui demander. Un groupe trop bavard est coupé en deux jusqu'à passer. Seulement à l'arrêt.
    public func toutEcouter(_ duree: Double, progression: @Sendable (Double) async -> Void = { _ in }) async throws -> [String: [String]] {
        entendus = nil
        return try await parcourir(stride(from: 0, to: 0x600, by: 0x10).map { (debut: $0, taille: 0x10) }, duree, progression)
    }

    /// Seulement là où quelque chose circulait la première fois : bien plus court.
    public func reecouter(_ duree: Double, progression: @Sendable (Double) async -> Void = { _ in }) async throws -> [String: [String]] {
        guard let entendus else { return try await toutEcouter(duree, progression: progression) }
        return try await parcourir(entendus, duree, progression)
    }

    private func parcourir(_ depart: [(debut: Int, taille: Int)], _ duree: Double, _ progression: @Sendable (Double) async -> Void) async throws -> [String: [String]] {
        try await arretee()
        let total = depart.map(\.taille).reduce(0, +)
        var r: [String: [String]] = [:], faits = 0, vus: [(debut: Int, taille: Int)] = []
        var groupes = Array(depart.reversed())
        while let g = groupes.popLast() {
            try Task.checkCancellation()
            let filtres = [CommandeELM(labo: String(format: "ATCF%03X", g.debut)), CommandeELM(labo: String(format: "ATCM%03X", 0x800 - g.taille))]
            let (trames, deborde) = try await aSonTour { try await self.capter(filtres, String(format: "%03X", g.debut), duree) }
            if deborde, g.taille > 1 {
                let m = g.taille / 2
                groupes += [(g.debut + m, m), (g.debut, m)]
                continue
            }
            r.merge(trames) { $1 }
            if !trames.isEmpty { vus.append(g) }
            faits += g.taille
            await progression(Double(faits) / Double(total))
        }
        if entendus == nil { entendus = vus }
        return r
    }

    /// La vitesse diffusée suffit, et ne coûte aucune question. Sans elle, on se fie à l'utilisateur : l'écoute ne dérange pas la voiture.
    public func arretee() async throws {
        let t = Trame.e208.first { $0.identifiant == "38D" }!
        let l = try await ecouter(t.identifiant, 0.3)
        if let v = l.last.flatMap({ ReponseELM.hexa($0) }).flatMap({ t.valeurs[0].lire($0) }), v > 3 { throw RefusLabo.roule }
    }
}
