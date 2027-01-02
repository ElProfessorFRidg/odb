import Foundation
import WidgetKit

/// Ce que l'app laisse au widget. Aucune position n'y figure.
struct Resume: Codable, Equatable {
    var charge: Double?
    var dateCharge: Date?
    var mot12V: String?
    /// Passé cette date, l'état de la 12 V n'est plus connu.
    var finMot: Date?
    var trajetEnCours = false
    var actif = false

    /// Le dossier partagé, si la signature en accorde un. L'app n'en demande aucun : elle prend ce que le profil contient déjà.
    private static let fichier: URL? = {
        let altstore = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        let b = Bundle.main.bundleURL
        // Le profil de l'extension, sinon celui de l'app qui la contient.
        let profils = [b, b.deletingLastPathComponent().deletingLastPathComponent()].map { $0.appending(path: "embedded.mobileprovision") }
        return (altstore + profils.flatMap(groupes)).lazy.compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }.first?.appending(path: "volta-resume.json")
    }()

    /// Le profil est une enveloppe signée autour d'un plist lisible.
    private static func groupes(_ profil: URL) -> [String] {
        guard let d = try? Data(contentsOf: profil), let a = d.range(of: Data("<?xml".utf8)), let b = d.range(of: Data("</plist>".utf8), in: a.lowerBound..<d.endIndex),
              let p = try? PropertyListSerialization.propertyList(from: d[a.lowerBound..<b.upperBound], format: nil) as? [String: Any] else { return [] }
        return (p["Entitlements"] as? [String: Any])?["com.apple.security.application-groups"] as? [String] ?? []
    }

    static func lire() -> Resume? { fichier.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Resume.self, from: $0) } }

    func ecrire() {
        guard let f = Self.fichier, self != Self.lire(), let d = try? JSONEncoder().encode(self) else { return }
        try? d.write(to: f, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        WidgetCenter.shared.reloadAllTimelines()
    }
}
