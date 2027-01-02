import Foundation

/// Données inventées pour l'aperçu et les captures. Leur source est toujours `demo`.
public enum Demo: String, CaseIterable, Sendable {
    case bonne, surveiller, faible, urgent, enCharge, aConfirmer, anciennes, partielle, vide

    public func mesures(maintenant: Date = Date(), calendrier: Calendar = .current) -> [Mesure] {
        guard self != .vide else { return [] }
        let decalage = self == .anciennes ? 5 : 0
        var m: [Mesure] = []
        var graine: UInt64 = 208
        func hasard() -> Double {
            graine = graine &* 6364136223846793005 &+ 1442695040888963407
            return Double(graine >> 40) / Double(1 << 24) - 0.5
        }
        func ajouter(_ d: Date, _ g: Grandeur, _ v: Double, _ r: UUID?, _ c: Contexte? = nil) {
            // Le boîtier donne la 12 V au dixième de volt.
            let brute = g == .tension12V ? (v * 10).rounded() / 10 : v
            m.append(Mesure(date: d, source: .demo, grandeur: g, valeur: brute, releve: r, contexte: c))
        }
        let aujourdhui = calendrier.startOfDay(for: maintenant)
        for jour in stride(from: -130, through: -decalage, by: 1) {
            // Un trou de quatre jours : la courbe ne doit pas le combler.
            if (-23 ... -20).contains(jour) { continue }
            let matin = jour == 0 ? maintenant.addingTimeInterval(-3 * 3600)
                : calendrier.date(byAdding: .day, value: jour, to: aujourdhui)!.addingTimeInterval(7 * 3600 + 900 + hasard() * 2400)
            let usure = Double(Swift.max(0, jour + 34)) / 34
            let base = switch self {
            case .surveiller: 12.62 - 0.30 * usure
            case .faible: 12.60 - 0.47 * usure
            case .urgent: 12.60 - 0.70 * usure
            default: 12.60
            }
            ajouter(matin, .tension12V, base + hasard() * 0.12, nil, .arretConfirme)
            guard jour % 3 == 0 || jour == -decalage else { continue }
            let r = UUID(), d = jour == 0 ? matin : matin.addingTimeInterval(1800)
            let avance = Double(jour + 130) / 130
            let charge = 58 + hasard() * 50
            let c = jour == -decalage ? 72 : charge
            ajouter(d, .charge, c, r)
            ajouter(d, .energie, c * 0.46, r)
            if self == .partielle, jour == 0 { continue }
            ajouter(d, .sante, ((94.2 - avance * 1.1 + hasard() * 0.5) * 16).rounded() / 16, r)
            ajouter(d, .temperature, (14 - avance * 8 + hasard() * 6).rounded(), r)
            ajouter(d, .kilometrage, (38_200 + avance * 4_270).rounded(), r)
            ajouter(d, .courantPack, 1, r)
            ajouter(d, .tensionPack, 398, r)
            ajouter(d, .celluleMin, 3700, r)
            ajouter(d, .celluleMax, 3710 + (hasard() * 6).rounded(), r)
        }
        switch self {
        case .faible, .urgent: ajouter(maintenant.addingTimeInterval(-1500), .tension12V, self == .faible ? 12.1 : 11.9, nil, .arretConfirme)
        case .enCharge: ajouter(maintenant.addingTimeInterval(-60), .tension12V, 14.4, nil)
        case .aConfirmer: ajouter(maintenant.addingTimeInterval(-1200), .tension12V, 12.5, nil)
        default: break
        }
        return m.sorted { $0.date < $1.date }
    }
}
