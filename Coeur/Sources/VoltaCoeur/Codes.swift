import Foundation

/// Une donnée que la voiture sait dire, d'après des sources publiques. Chaque code de la liste a un nom publié : aucun n'a été cherché au hasard.
public struct Code: Codable, Sendable, Identifiable, Hashable {
    /// `confirme` : vérifié sur une voiture par l'auteur de la source. `rapporte` : publié, sans vérification. `candidat` : sens encore supposé.
    public enum Preuve: String, Codable, Sendable { case confirme, rapporte, candidat }

    public let calculateur, identifiant, nom: String
    public let unite: String?
    public let debut, octets: Int?
    public let signe: Bool?
    /// Les seuls bits utiles, à droite, quand le reste des octets porte autre chose.
    public let bits: Int?
    public let diviseur, decalage: Double?
    public let min, max: Double?
    public let preuve: Preuve
    public let source: String?
    /// Ce que veut dire chaque nombre, pour un état : 0 « Relâché », 1 « Appuyé ».
    public let etats: [String: String]?

    public var id: String { "\(calculateur) \(identifiant)" }

    /// Absente si la formule n'est pas connue, ou si la valeur sort du possible.
    public func valeur(_ utiles: [UInt8]) -> Double? {
        guard let debut, let octets,
              let v = Profil.convertir(utiles, debut: debut, octets: octets, signe: signe == true, bits: bits, diviseur: diviseur ?? 1, decalage: decalage ?? 0) else { return nil }
        return v >= min ?? -.infinity && v <= max ?? .infinity ? v : nil
    }

    /// L'état en clair, ou la valeur avec son unité. Les octets, raccourcis, quand la formule n'est pas publiée.
    public func texte(_ utiles: [UInt8]) -> String {
        if let etats, let debut, let octets, let n = Profil.convertir(utiles, debut: debut, octets: octets, signe: false, bits: bits, diviseur: 1, decalage: 0) {
            return etats[String(Int(n))] ?? "Code \(Int(n))"
        }
        if let v = valeur(utiles) { return [Textes.nombre(v, max: abs(v) < 10 ? 2 : 1), unite].compactMap { $0 }.joined(separator: " ") }
        let h = utiles.map { String(format: "%02X", $0) }.joined()
        return h.count <= 12 ? h : "\(h.prefix(8))…"
    }

    private struct Fichier: Codable { var version: Int; var source: String; var codes: [Code] }

    public static let e208 = charger("codes")
    /// Le calculateur des freins, à part : il n'est interrogé que si on le demande.
    public static let freins = charger("freins")
    public static let tous = e208 + freins

    private static func charger(_ nom: String) -> [Code] {
        guard let url = Bundle.module.url(forResource: nom, withExtension: "json"), let f = try? JSONDecoder().decode(Fichier.self, from: Data(contentsOf: url))
        else { fatalError("\(nom).json manquant ou illisible") }
        return f.codes
    }
}
