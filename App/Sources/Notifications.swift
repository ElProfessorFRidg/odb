import UserNotifications
import VoltaCoeur

/// Notifications locales. Rien ne passe par un serveur.
enum Notifications {
    private static var centre: UNUserNotificationCenter { .current() }

    /// Demandée après la première vraie mesure : c'est là qu'une alerte devient utile.
    static func demander() async { _ = try? await centre.requestAuthorization(options: [.alert, .sound, .badge]) }

    static func refusees() async -> Bool { await centre.notificationSettings().authorizationStatus == .denied }

    static func envoyer(_ a: Alerte) {
        let t = Textes.alerte(a)
        centre.add(UNNotificationRequest(identifier: a.id.uuidString, content: contenu(t.titre, t.corps), trigger: nil))
    }

    /// Reprogrammé après chaque mesure au repos : il part donc même si l'app ne tourne plus.
    static func programmerAucuneMesure(depuis d: Date?, seuils: Seuils) {
        centre.removePendingNotificationRequests(withIdentifiers: ["aucuneMesure"])
        guard let attente = d?.addingTimeInterval(seuils.joursInconnu).timeIntervalSinceNow, attente > 0 else { return }
        let t = Textes.alerte(Alerte(date: Date(), type: .aucuneMesure))
        centre.add(UNNotificationRequest(identifier: "aucuneMesure", content: contenu(t.titre, t.corps),
                                         trigger: UNTimeIntervalNotificationTrigger(timeInterval: attente, repeats: false)))
    }

    static func programmerRappel(_ r: Rappel) {
        centre.removePendingNotificationRequests(withIdentifiers: ["rappel"])
        guard r.actif else { return }
        let c = DateComponents(hour: r.heure, minute: 0, weekday: r.jour)
        centre.add(UNNotificationRequest(identifier: "rappel", content: contenu("Relevé de la semaine", "Avant d’ouvrir la voiture, fais un relevé de la 12 V."),
                                         trigger: UNCalendarNotificationTrigger(dateMatching: c, repeats: true)))
    }

    private static func contenu(_ titre: String, _ corps: String) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        (c.title, c.body, c.sound) = (titre, corps, .default)
        return c
    }
}

/// Le rappel de relevé : un matin par semaine. `jour` suit Calendar, 1 pour dimanche.
struct Rappel: Codable, Equatable {
    var actif = true
    var jour = 1
    var heure = 9
}
