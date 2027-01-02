import Foundation

/// Un message que la voiture diffuse d'elle-même sur sa prise. Le lire ne demande rien à personne.
public struct Trame: Codable, Sendable, Hashable, Identifiable {
    public struct Valeur: Codable, Sendable, Hashable {
        /// Le code documenté qui donne la même chose, ou le nom d'une grandeur.
        public let quoi: String
        /// Le premier octet, puis son premier bit en partant de la gauche : 7 par défaut.
        public let octet: Int
        public let bit: Int?
        public let taille: Int
        public let signe: Bool?
        public let diviseur, decalage, min, max: Double?
        public let preuve: Code.Preuve

        public var direct: Direct? { Direct(rawValue: quoi) }

        public func lire(_ o: [UInt8]) -> Double? {
            let fin = octet * 8 + 7 - (bit ?? 7) + taille
            guard fin <= o.count * 8 else { return nil }
            var n = Int64(0)
            for i in (fin - taille)..<fin { n = n << 1 | Int64(o[i / 8] >> (7 - i % 8) & 1) }
            if signe == true, n >= Int64(1) << (taille - 1) { n -= Int64(1) << taille }
            let v = Double(n) / (diviseur ?? 1) + (decalage ?? 0)
            return v >= min ?? -.infinity && v <= max ?? .infinity ? v : nil
        }
    }

    public let identifiant: String
    /// En millisecondes.
    public let periode: Int
    public let octets: Int
    public let valeurs: [Valeur]
    public var id: String { identifiant }

    private struct Fichier: Codable { var version: Int; var source: String; var trames: [Trame] }

    public static let e208: [Trame] = {
        guard let url = Bundle.module.url(forResource: "trames", withExtension: "json"), let f = try? JSONDecoder().decode(Fichier.self, from: Data(contentsOf: url))
        else { fatalError("trames.json manquant ou illisible") }
        return f.trames
    }()
}

/// Comment l'app lit la voiture, du plus discret au plus complet.
public enum ModeLecture: String, Codable, CaseIterable, Comparable, Sendable {
    /// Rien n'est envoyé à la voiture : seulement ce qu'elle diffuse.
    case ecoute
    /// Des questions à la batterie, au moteur et au chargeur.
    case traction
    /// Les mêmes, et l'ABS.
    case freins

    public static func < (a: Self, b: Self) -> Bool { allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)! }

    public var profil: Profil { self == .freins ? .e208Freins : .e208 }
    public var nom: String {
        switch self {
        case .ecoute: "Écoute seule"
        case .traction: "Sans l’ABS"
        case .freins: "Avec l’ABS"
        }
    }

    /// Ce que cette lecture peut donner, pour ne montrer que ça.
    public var donne: Set<Direct> {
        switch self {
        case .ecoute: Self.entendu
        case .traction: Set(Direct.allCases.filter { $0.code.calculateur != "ABS" })
        case .freins: Set(Direct.allCases)
        }
    }
    private static let entendu = Set(Trame.e208.flatMap(\.valeurs).compactMap(\.direct))
}

/// Le tableau de bord en écoute seule : une trame après l'autre, la vitesse et les freins le plus souvent.
public struct LecteurEcoute: Sendable {
    private var tour = 0
    private var silences: [String: Int] = [:]

    static let rapides = ["38D", "3CD", "208", "38D", "30D", "412"]
    static let lentes = ["489", "3AD"]
    /// Une fois par seconde au mieux : en attendre une fige le reste.
    static let rares = ["3A8", "5C3", "3F4", "3A8", "5C1", "5B2", "44E"]

    public init() {}

    /// Un boîtier qui refuse le silence n'écoute pas : rien ne prouverait qu'il se tait.
    public mutating func preparer(_ b: some Boitier) async throws {
        for c in CommandeELM.demarrage { _ = try await b.envoyer(c) }
        for c in CommandeELM.preparerEcoute {
            guard try await b.envoyer(c).contains("OK") else { throw ErreurELM.commandeInconnue }
        }
        silences = [:]
    }

    /// Cette voiture ne diffuse rien ici, ou elle dort.
    public var muet: Bool { ["38D", "208", "412"].allSatisfy { silences[$0, default: 0] >= 3 } }

    public mutating func tourner(_ b: some Boitier, _ recu: @Sendable (LecteurDirect.Lecture) async -> Void) async throws {
        for i in Self.rapides { try await lire(i, b, recu) }
        try await lire(Self.lentes[tour % Self.lentes.count], b, recu)
        if tour % 3 == 0 { try await lire(Self.rares[tour / 3 % Self.rares.count], b, recu) }
        tour += 1
    }

    /// Pendant un trajet, écran fermé : la charge suffit, sans accaparer le boîtier.
    public mutating func veiller(_ b: some Boitier, _ recu: @Sendable (LecteurDirect.Lecture) async -> Void) async throws {
        for i in ["3A8", "44E"] { try await lire(i, b, recu) }
    }
    public var chargeMuette: Bool { silences["3A8", default: 0] >= 3 }

    private mutating func lire(_ i: String, _ b: some Boitier, _ recu: @Sendable (LecteurDirect.Lecture) async -> Void) async throws {
        guard silences[i, default: 0] < 3, let t = Trame.e208.first(where: { $0.identifiant == i }) else { return }
        guard let o = try await Self.ecouter(t, b) else { silences[i, default: 0] += 1; return }
        silences[i] = 0
        for v in t.valeurs {
            if let d = v.direct, let x = v.lire(o) { await recu(.init(quoi: d, valeur: x)) }
        }
    }

    /// La première valeur d'une trame, tout de suite. `nil` si la voiture ne la diffuse pas.
    static func premiereValeur(_ i: String, _ b: some Boitier) async throws -> Double? {
        let t = Trame.e208.first { $0.identifiant == i }!
        return try await ecouter(t, b).flatMap { t.valeurs[0].lire($0) }
    }

    /// Le câble de recharge, sans rien demander.
    public static func branchee(_ b: some Boitier) async throws -> Bool? { try await premiereValeur("4A2", b).map { $0 > 0 } }

    static func ecouter(_ t: Trame, _ b: some Boitier) async throws -> [UInt8]? {
        _ = try await b.envoyer(.filtrer(t))
        return ReponseELM.trame(try await b.ecouter(t, delai: max(0.3, Double(t.periode) * 1.5 / 1000)), t)
    }

    /// Le relevé quand on n'a pas le droit de questionner : la tension du boîtier, puis ce que la voiture diffuse. Le reste manque, sans être compté comme un échec.
    public static func relever(_ b: some Boitier, rapide: Bool = false, seuils: Seuils = Seuils(), contexte: Contexte? = nil, maintenant: Date = Date(),
                               premiere: @Sendable (Mesure) async -> Void = { _ in },
                               progression: @Sendable (Double) async -> Void = { _ in }) async throws -> Releve {
        var r = Releve()
        let id = UUID()
        let t = try await Lecteur().tension(b)
        r.mesures.append(Mesure(date: maintenant, source: b.source, grandeur: .tension12V, brute: t.brute, valeur: t.valeur, releve: id, contexte: contexte))
        await premiere(r.mesures[0])
        guard t.valeur > seuils.enCharge, !rapide else { return r }
        do {
            var l = LecteurEcoute()
            try await l.preparer(b)
            r.vitesse = try await premiereValeur("38D", b)
            for (n, (i, g)) in [("3A8", Grandeur.charge), ("5C3", .tensionPack), ("44E", .tension12VVoiture), ("5B2", .temperatureExterieure), ("552", .kilometrage), ("4A2", .cableBranche)].enumerated() {
                let t = Trame.e208.first { $0.identifiant == i }!
                if let o = try await ecouter(t, b), let v = t.valeurs[0].lire(o) {
                    r.mesures.append(Mesure(date: maintenant, source: b.source, grandeur: g, brute: i + o.map { String(format: "%02X", $0) }.joined(), valeur: v, releve: id, contexte: nil))
                }
                await progression(Double(n + 1) / 6)
            }
        } catch ErreurELM.commandeInconnue {
            r.sourd = true
        } catch is ErreurELM {}
        return r
    }
}
