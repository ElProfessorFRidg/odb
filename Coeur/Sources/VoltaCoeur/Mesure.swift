import Foundation

public enum Source: String, Codable, CaseIterable, Sendable {
    case vgate, manuel, csv, wican, demo
}

/// Ce que l'utilisateur a dit de la voiture au moment de la mesure.
public enum Contexte: String, Codable, Sendable {
    case arretConfirme, arretRecent, allumee
}

public struct Mesure: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var date: Date
    public var source: Source
    public var grandeur: Grandeur
    /// Réponse du boîtier ou texte saisi, jamais modifié.
    public var brute: String
    public var valeur: Double
    /// Regroupe les valeurs lues pendant le même relevé.
    public var releve: UUID?
    public var contexte: Contexte?

    public init(id: UUID = UUID(), date: Date, source: Source, grandeur: Grandeur, brute: String? = nil,
                valeur: Double, releve: UUID? = nil, contexte: Contexte? = nil) {
        self.id = id
        self.date = date
        self.source = source
        self.grandeur = grandeur
        self.brute = brute ?? String(valeur)
        self.valeur = valeur
        self.releve = releve
        self.contexte = contexte
    }
}
