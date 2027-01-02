import ActivityKit
import AppIntents
import SwiftUI
import VoltaCoeur

/// Ce que peut montrer l'activité en direct.
enum ValeurDirect: String, Codable, CaseIterable {
    case vitesse, duree, distance, puissance, charge
    static let parDefaut: [ValeurDirect] = [.vitesse, .distance, .charge]

    var nom: String {
        switch self {
        case .vitesse: "Vitesse"
        case .duree: "Durée"
        case .distance: "Distance"
        case .puissance: "Puissance"
        case .charge: "Charge"
        }
    }

    var icone: String {
        switch self {
        case .vitesse: "gauge.with.dots.needle.67percent"
        case .duree: "clock.fill"
        case .distance: "road.lanes"
        case .puissance: "bolt.fill"
        case .charge: "battery.75percent"
        }
    }
}

struct TrajetEnDirect: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var debut: Date
        /// Le raccourci a lancé le trajet, mais la voiture n'a pas encore bougé.
        var enAttente = false
        /// En km/h.
        var vitesse: Double?
        var distance = 0.0
        /// En kW, négative quand la voiture récupère.
        var puissance: Double?
        var charge: Double?
        var duree: TimeInterval?
        var fini: Bool { duree != nil }

        /// L'app ne donne plus de nouvelles : la dernière vitesse serait trompeuse.
        func sansNouvelles(_ oui: Bool) -> ContentState {
            var e = self
            if oui { (e.vitesse, e.puissance) = (nil, nil) }
            return e
        }

        /// Les valeurs choisies. Sans le boîtier, la durée puis la distance prennent la place de ce qu'il ne dit pas.
        func affichees(_ choix: [ValeurDirect]) -> [ValeurDirect] {
            if fini { return [.distance, .duree] }
            func connue(_ v: ValeurDirect) -> Bool { v == .puissance ? puissance != nil : v == .charge ? charge != nil : true }
            var r = choix.filter(connue)
            for v in [ValeurDirect.duree, .distance] where r.count < choix.count && !r.contains(v) { r.append(v) }
            return Array(r.prefix(3))
        }
    }

    var valeurs: [ValeurDirect]
}

// MARK: Actions

/// Les actions s'exécutent dans l'app, sans l'ouvrir. L'extension ne connaît que leur nom.
@MainActor enum Commandes {
    static var demarrer: () throws -> Void = {}
    static var terminer: () -> Void = {}
}

enum ErreurTrajet: Error, CustomLocalizedStringResourceConvertible {
    case inactifs, position
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .inactifs: "Active d’abord les trajets dans Volta 208."
        case .position: "Autorise la position pour Volta 208."
        }
    }
}

struct DemarrerTrajet: LiveActivityIntent {
    static let title: LocalizedStringResource = "Démarrer un trajet"
    static let description = IntentDescription("Le trajet commence quand la voiture bouge, et s’arrête tout seul.")
    @MainActor func perform() async throws -> some IntentResult {
        try Commandes.demarrer()
        return .result()
    }
}

struct TerminerTrajet: LiveActivityIntent {
    static let title: LocalizedStringResource = "Terminer le trajet"
    static let description = IntentDescription("Arrête l’enregistrement tout de suite.")
    @MainActor func perform() async throws -> some IntentResult {
        Commandes.terminer()
        return .result()
    }
}
