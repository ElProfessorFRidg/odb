import Foundation

/// Tout ce que l'app garde, dans un fichier JSON réimportable.
public struct Sauvegarde: Codable, Sendable {
    public var format = 1
    public var mesures: [Mesure]
    public var alertes: [Alerte]
    public var seuils: Seuils
    public var carnet: Carnet
    public var etalonnage: Etalonnage?
    /// Absents des sauvegardes d'avant les trajets.
    public var trajets: [TrajetComplet]?
    public var lieux: [Lieu]?

    public init(mesures: [Mesure], alertes: [Alerte], seuils: Seuils, carnet: Carnet, etalonnage: Etalonnage? = nil, trajets: [TrajetComplet]? = nil, lieux: [Lieu]? = nil) {
        (self.mesures, self.alertes, self.seuils, self.carnet, self.etalonnage) = (mesures, alertes, seuils, carnet, etalonnage)
        (self.trajets, self.lieux) = (trajets, lieux)
    }

    public func json() throws -> Data {
        let e = JSONEncoder()
        // Une heure de route fait 3 600 points : la mise en page doublerait la taille du fichier.
        e.outputFormatting = trajets?.isEmpty == false ? .sortedKeys : [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }

    public static func lire(_ d: Data) throws -> Sauvegarde { try JSONDecoder().decode(Sauvegarde.self, from: d) }

    /// Séparateur « ; » et virgule décimale, pour s'ouvrir directement dans Excel en français.
    public func csv() -> String {
        let f = ISO8601DateFormatter()
        let lignes = mesures.sorted { $0.date < $1.date }.map { m in
            [f.string(from: m.date), m.source.rawValue, m.grandeur.rawValue, String(m.valeur).replacingOccurrences(of: ".", with: ","),
             Textes.unite(m.grandeur), CSV.champ(m.brute), m.contexte?.rawValue ?? ""].joined(separator: ";")
        }
        return "\u{FEFF}date;source;grandeur;valeur;unite;brute;contexte\r\n" + lignes.map { $0 + "\r\n" }.joined()
    }
}

enum CSV {
    static func champ(_ s: String) -> String {
        // Une cellule qui commence par = + - @ serait lue comme une formule.
        let sur = s.first.map { "=+-@".contains($0) } == true && Double(s) == nil ? "'" + s : s
        return sur.contains(where: { ";\"\n\r".contains($0) }) ? "\"" + sur.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : sur
    }

    /// Le signe d'octets UTF-8 en tête garde les accents dans Excel.
    static func fichier(_ lignes: [[String]]) -> String { "\u{FEFF}" + lignes.map { $0.joined(separator: ";") + "\r\n" }.joined() }
}

/// Le carnet de la batterie 12 V.
public struct Carnet: Codable, Equatable, Sendable {
    public enum TypeBatterie: String, Codable, CaseIterable, Sendable { case inconnu, plomb, efb, agm }
    public var pose: Date?
    public var type: TypeBatterie = .inconnu
    public var remplacements: [Date] = []
    public init() {}

    /// Remet la tendance à zéro sans toucher à l'historique.
    public mutating func remplacer(le date: Date) {
        remplacements.append(date)
        pose = date
    }
}
