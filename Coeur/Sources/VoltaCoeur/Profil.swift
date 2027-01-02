import Foundation

/// Tout ce que l'app sait mesurer. `tension12V` vient du boîtier ou d'un multimètre.
public enum Grandeur: String, Codable, CaseIterable, Sendable {
    case tension12V, tension12VVoiture
    case charge, sante, energie, tensionPack, courantPack, temperature, celluleMin, celluleMax
    case kilometrage, temperatureExterieure, cableBranche
}

/// Identifiants et formules de la voiture, lus dans `e208.json`.
public struct Profil: Codable, Sendable {
    public struct Calculateur: Codable, Sendable, Equatable {
        public let nom, requete, reponse: String
    }

    public struct Donnee: Codable, Sendable {
        public let grandeur: Grandeur
        public let calculateur, identifiant: String
        /// Position dans la notation des sources : B4 est le premier octet utile.
        public let debut, octets: Int
        public let signe: Bool?
        public let diviseur, decalage: Double?
        /// Hors de ces bornes, la valeur est masquée et la réponse brute reste dans le diagnostic.
        public let min, max: Double

        /// `utiles` : les octets qui suivent `62` et l'identifiant.
        public func convertir(_ utiles: [UInt8]) -> Double? {
            Profil.convertir(utiles, debut: debut, octets: octets, signe: signe == true, diviseur: diviseur ?? 1, decalage: decalage ?? 0)
        }

        public func plausible(_ v: Double) -> Bool { v >= min && v <= max }
    }

    public let version: Int
    public let source: String
    public let calculateurs: [Calculateur]
    public let donnees: [Donnee]
    /// Les autres codes documentés, pour l'écran « En direct » et les relevés complets.
    public var codes: [Code] { Code.e208 }

    static func convertir(_ utiles: [UInt8], debut: Int, octets: Int, signe: Bool, diviseur: Double, decalage: Double) -> Double? {
        let i = debut - 4
        guard i >= 0, utiles.count >= i + octets else { return nil }
        var n = utiles[i..<(i + octets)].reduce(Int64(0)) { $0 << 8 | Int64($1) }
        if signe, n >= Int64(1) << (8 * octets - 1) { n -= Int64(1) << (8 * octets) }
        return Double(n) / diviseur + decalage
    }

    public func calculateur(de d: Donnee) -> Calculateur? { calculateurs.first { $0.nom == d.calculateur } }

    public static let e208: Profil = {
        guard let url = Bundle.module.url(forResource: "e208", withExtension: "json"),
              let profil = try? JSONDecoder().decode(Profil.self, from: Data(contentsOf: url))
        else { fatalError("e208.json manquant ou illisible") }
        return profil
    }()
}
