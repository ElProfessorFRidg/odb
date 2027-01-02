import ActivityKit
import AppIntents
import Foundation
import VoltaCoeur

/// L'activité en direct du trajet. Si la signature a retiré l'extension, ou si iOS refuse, le trajet s'enregistre quand même.
@MainActor
final class EnDirect {
    private var activite: Activity<TrajetEnDirect>?
    private var dernier: TrajetEnDirect.ContentState?
    private var envoi = Date.distantPast

    static let extensionPresente: Bool = {
        guard let d = Bundle.main.builtInPlugInsURL else { return false }
        return (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil))?.contains { $0.pathExtension == "appex" } ?? false
    }()
    static var autorisee: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    /// Après un relancement par iOS, l'activité déjà affichée continue. Celle d'un trajet fini disparaît.
    func reprendre(_ enCours: Trajet?) {
        for a in Activity<TrajetEnDirect>.activities {
            if enCours != nil, activite == nil { activite = a } else { Task { await a.end(nil, dismissalPolicy: .immediate) } }
        }
    }

    func montrer(_ e: TrajetEnDirect.ContentState, _ valeurs: [ValeurDirect], permis: Bool) {
        // Sans nouvelle depuis deux minutes, l'écran n'affirme plus la vitesse.
        let contenu = ActivityContent(state: e, staleDate: Date().addingTimeInterval(120))
        if let a = activite, a.activityState == .active || a.activityState == .stale {
            // À l'arrêt dans un bouchon, rien ne change, mais l'app donne quand même de ses nouvelles.
            let age = Date().timeIntervalSince(envoi)
            guard age >= (e == dernier ? 60 : 2) else { return }
            (dernier, envoi) = (e, Date())
            Task { await a.update(contenu) }
            return
        }
        // Balayée par l'utilisateur, elle ne revient pas pendant ce trajet.
        guard permis, activite == nil, Self.extensionPresente, Self.autorisee else { return }
        activite = try? Activity.request(attributes: TrajetEnDirect(valeurs: valeurs), content: contenu)
        (dernier, envoi) = (e, Date())
    }

    /// Le résumé reste un moment à l'écran. Un faux départ disparaît aussitôt.
    func finir(_ t: Trajet?) {
        guard let a = activite else { return }
        (activite, dernier) = (nil, nil)
        let contenu = t.map { ActivityContent(state: TrajetEnDirect.ContentState(debut: $0.debut, distance: $0.bilan.distance, duree: $0.dureeAffichee), staleDate: nil) }
        Task { await a.end(contenu, dismissalPolicy: t == nil ? .immediate : .after(Date().addingTimeInterval(15 * 60))) }
    }
}

/// Visibles dans Raccourcis dès l'installation, sans rien configurer.
struct Raccourcis: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DemarrerTrajet(), phrases: ["Démarrer un trajet avec \(.applicationName)"], shortTitle: "Démarrer un trajet", systemImageName: "play.fill")
        AppShortcut(intent: TerminerTrajet(), phrases: ["Terminer le trajet avec \(.applicationName)"], shortTitle: "Terminer le trajet", systemImageName: "stop.fill")
    }
}
