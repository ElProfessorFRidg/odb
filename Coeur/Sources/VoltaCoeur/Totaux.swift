import Foundation

/// Les trajets additionnés par semaine, mois ou année.
public struct Total: Identifiable, Hashable, Sendable {
    public enum Pas: String, CaseIterable, Sendable {
        case semaine, mois, annee
        var unite: Calendar.Component {
            switch self {
            case .semaine: .weekOfYear
            case .mois: .month
            case .annee: .year
            }
        }
    }

    public var debut: Date
    public var nombre = 0
    public var distance = 0.0
    public var distancePro = 0.0
    public var duree: TimeInterval = 0
    /// Distance et énergie nette des seuls trajets mesurés en entier par le boîtier.
    public var distanceMesuree = 0.0
    public var energie = 0.0
    public var utilisee = 0.0
    public var recuperee = 0.0
    public var freinages = 0
    public var id: Date { debut }

    /// En kWh pour 100 km, sur les trajets mesurés.
    public var consommation: Double? { distanceMesuree > 0 ? energie / distanceMesuree * 100_000 : nil }

    public var part: Double? { utilisee > 0 ? recuperee / utilisee : nil }

    public init(debut: Date) { self.debut = debut }

    /// Un trajet compte en entier le jour où il commence, même s'il passe minuit.
    public mutating func ajouter(_ t: Trajet) {
        nombre += 1
        distance += t.bilan.distance
        duree += t.dureeAffichee
        freinages += t.bilan.freinages ?? 0
        if t.usage == .pro { distancePro += t.bilan.distance }
        if let e = t.bilan.energie, e.part != nil { (utilisee, recuperee) = (utilisee + e.utilisee, recuperee + e.recuperee) }
        guard let c = t.bilan.consommation else { return }
        distanceMesuree += t.bilan.distance
        energie += c * t.bilan.distance / 100_000
    }

    /// Les `n` dernières périodes, la plus récente en dernier. Une période sans trajet reste là, à zéro.
    public static func derniers(_ n: Int, _ pas: Pas, _ trajets: [Trajet], maintenant: Date = Date(), calendrier: Calendar = .current) -> [Total] {
        guard let d = calendrier.dateInterval(of: pas.unite, for: maintenant)?.start else { return [] }
        var r = (0..<n).reversed().compactMap { calendrier.date(byAdding: pas.unite, value: -$0, to: d) }.map(Total.init)
        for t in trajets where t.debut <= maintenant {
            if let i = r.lastIndex(where: { $0.debut <= t.debut }) { r[i].ajouter(t) }
        }
        return r
    }
}
