import Foundation

/// Une donnée que la voiture sait dire, d'après des sources publiques. Chaque code de la liste a un nom publié : aucun n'a été cherché au hasard.
public struct Code: Codable, Sendable, Identifiable, Hashable {
    /// `confirme` : vérifié sur une voiture par l'auteur de la source. `rapporte` : publié, sans vérification. `candidat` : sens encore supposé.
    public enum Preuve: String, Codable, Sendable { case confirme, rapporte, candidat }

    public let calculateur, identifiant, nom: String
    public let unite: String?
    public let debut, octets: Int?
    public let signe: Bool?
    public let diviseur, decalage: Double?
    public let min, max: Double?
    public let preuve: Preuve
    public let source: String?

    public var id: String { "\(calculateur) \(identifiant)" }

    /// Absente si la formule n'est pas connue, ou si la valeur sort du possible.
    public func valeur(_ utiles: [UInt8]) -> Double? {
        guard let debut, let octets,
              let v = Profil.convertir(utiles, debut: debut, octets: octets, signe: signe == true, diviseur: diviseur ?? 1, decalage: decalage ?? 0) else { return nil }
        return v >= min ?? -.infinity && v <= max ?? .infinity ? v : nil
    }

    private struct Fichier: Codable { var version: Int; var source: String; var codes: [Code] }

    public static let e208: [Code] = {
        guard let url = Bundle.module.url(forResource: "codes", withExtension: "json"), let f = try? JSONDecoder().decode(Fichier.self, from: Data(contentsOf: url))
        else { fatalError("codes.json manquant ou illisible") }
        return f.codes
    }()
}
