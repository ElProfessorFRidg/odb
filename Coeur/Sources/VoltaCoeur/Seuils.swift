import Foundation

/// Tous les seuils de l'app, modifiables dans les réglages. Tensions en volts, durées en secondes.
public struct Seuils: Codable, Equatable, Sendable {
    // Repos et charge
    public var reposMax = 13.0
    public var enCharge = 13.2
    public var dureeRepos: TimeInterval = 2 * 3600
    /// Au-delà de ce trou, le boîtier n'a pas « mesuré pendant ces 2 heures ».
    public var trouMax: TimeInterval = 20 * 60

    // Statut 12 V
    public var bonne = 12.4
    public var faible = 12.2
    public var urgent = 12.0
    public var ecartFaible: TimeInterval = 3600
    public var fenetreMediane: TimeInterval = 3 * 86400
    public var baisseMensuelle = 0.15
    public var margeRetour = 0.05
    public var mesuresRetour = 3
    public var joursInconnu: TimeInterval = 7 * 86400

    // Tendance et alertes
    public var fenetreTendance: TimeInterval = 30 * 86400
    public var joursTendance = 14
    public var silence: TimeInterval = 72 * 3600

    // Grosse batterie
    public var garantieSante = 70.0
    public var garantieAnnees = 8
    public var garantieKm = 160_000.0
    public var kmMinimum = 1000.0
    public var courantCellules = 3.0
    public var chargeBasse = 20.0
    public var alerteChargeBasse = false

    public var donneesAnciennes: TimeInterval = 48 * 3600

    public init() {}
}
