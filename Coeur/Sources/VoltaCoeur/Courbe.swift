import Foundation

public enum Courbe {
    /// Coupe la courbe à chaque trou : les points de part et d'autre ne sont jamais reliés.
    public static func segments(_ points: [(date: Date, valeur: Double)], trou: TimeInterval) -> [[(date: Date, valeur: Double)]] {
        var s: [[(date: Date, valeur: Double)]] = []
        for p in points.sorted(by: { $0.date < $1.date }) {
            if let d = s.last?.last, p.date.timeIntervalSince(d.date) <= trou { s[s.count - 1].append(p) } else { s.append([p]) }
        }
        return s
    }
}
