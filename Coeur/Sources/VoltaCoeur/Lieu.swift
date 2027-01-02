import Foundation

/// Un endroit que l'utilisateur a nommé lui-même. Aucune adresse n'est cherchée sur internet.
public struct Lieu: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var nom: String
    public var position: Position
    /// En mètres. Assez large pour se garer un peu plus loin.
    public var rayon: Double

    public init(id: UUID = UUID(), nom: String, position: Position, rayon: Double = 250) {
        (self.id, self.nom, self.position, self.rayon) = (id, nom, position, rayon)
    }
}

extension [Lieu] {
    /// Le plus proche parmi ceux qui contiennent cette position.
    public func lieu(en p: Position?) -> Lieu? {
        guard let p else { return nil }
        return map { ($0, $0.position.distance(p)) }.filter { $0.1 <= $0.0.rayon }.min { $0.1 < $1.1 }?.0
    }
}
