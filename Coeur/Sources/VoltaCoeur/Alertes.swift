import Foundation

public enum TypeAlerte: String, Codable, Sendable {
    case surveiller, faible, urgent, aucuneMesure, chargeBasse
}

public struct Alerte: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var date: Date
    public var type: TypeAlerte
    public var valeur: Double?

    public init(id: UUID = UUID(), date: Date, type: TypeAlerte, valeur: Double? = nil) {
        self.id = id
        self.date = date
        self.type = type
        self.valeur = valeur
    }

    private var gravite: Int { [.surveiller: 1, .faible: 2, .urgent: 3][type] ?? 0 }

    /// L'alerte 12 V à envoyer après ce bilan, ou `nil`. Au plus une par 72 heures, sauf aggravation.
    public static func pour(_ b: Bilan12V, journal: [Alerte], seuils: Seuils, maintenant: Date = Date()) -> Alerte? {
        let type: TypeAlerte
        switch b.statut {
        case .urgent: type = .urgent
        case .faible: type = .faible
        // Une seule fois, et pas quand la batterie va mieux qu'avant.
        case .surveiller where !b.enAmelioration: type = .surveiller
        default: return nil
        }
        let a = Alerte(date: maintenant, type: type, valeur: b.derniereAuRepos?.valeur)
        let passees = journal.filter { $0.gravite > 0 && $0.date <= maintenant }
        if type == .surveiller, let d = b.depuis, passees.contains(where: { $0.type == .surveiller && $0.date >= d }) { return nil }
        // Seule une nouvelle mesure justifie de répéter une alerte.
        if let derniere = passees.max(by: { $0.date < $1.date }), a.gravite <= derniere.gravite,
           maintenant.timeIntervalSince(derniere.date) < seuils.silence || (b.derniereAuRepos?.date ?? .distantPast) <= derniere.date {
            return nil
        }
        return a
    }

    public static func chargeBasse(_ charge: Double, journal: [Alerte], seuils: Seuils, maintenant: Date = Date()) -> Alerte? {
        guard seuils.alerteChargeBasse, charge < seuils.chargeBasse,
              !journal.contains(where: { $0.type == .chargeBasse && maintenant.timeIntervalSince($0.date) < seuils.silence })
        else { return nil }
        return Alerte(date: maintenant, type: .chargeBasse, valeur: charge)
    }
}
