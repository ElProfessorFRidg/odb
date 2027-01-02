import Foundation

/// Une conduite inventée, en boucle, pour la démo et les tests : ville, route, voie rapide, puis arrêt.
struct Conduite {
    var vitesse = 0.0, acceleration = 0.0
    /// En m/s², vers la gauche.
    var lateral = 0.0

    private static let etapes: [(t: Double, kmh: Double)] = [
        (0, 0), (3, 0), (11, 49), (21, 50), (24, 31), (29, 33), (37, 72), (47, 79), (55, 108), (70, 112), (77, 90), (84, 51), (91, 49), (97, 0), (102, 0),
    ]

    init(_ temps: Double) {
        let t = temps.truncatingRemainder(dividingBy: Self.etapes.last!.t)
        vitesse = Self.vitesse(t)
        acceleration = (Self.vitesse(t + 0.05) - Self.vitesse(max(0, t - 0.05))) / (t < 0.05 ? 0.05 : 0.1)
        lateral = vitesse < 1 ? 0 : 2.4 * sin(t * 0.55) * sin(t * 0.13) * Swift.min(1, vitesse / 9)
    }
    /// En degrés par seconde.
    var lacet: Double { vitesse < 1 ? 0 : lateral / vitesse * 180 / .pi }

    /// En m/s, sans à-coup d'une étape à l'autre.
    private static func vitesse(_ t: Double) -> Double {
        guard let i = etapes.firstIndex(where: { $0.t > t }), i > 0 else { return 0 }
        let (a, b) = (etapes[i - 1], etapes[i]), k = (t - a.t) / (b.t - a.t)
        return (a.kmh + (b.kmh - a.kmh) * k * k * (3 - 2 * k)) / 3.6
    }

    /// En newtons, pour 1 600 kg.
    private var effort: Double { vitesse < 0.2 && acceleration <= 0 ? 0 : 1600 * acceleration + (vitesse > 0.2 ? 172 : 0) + 0.42 * vitesse * vitesse }
    /// La récupération s'arrête à ce que le moteur sait freiner, le reste va aux freins.
    private var traction: Double { Swift.max(effort, -2100) }
    var regime: Double { vitesse * 3.6 * 68.1 }
    var couple: Double { traction * 0.03895 }
    var moteur: Double { let p = traction * vitesse / 1000; return p > 0 ? p / 0.89 : p * 0.88 }
    var batterie: Double { moteur + 1.4 }
    var accelerateur: Double { traction > 0 ? Swift.min(100, couple / 2.6 * 1.3) : 0 }
    var freine: Bool { acceleration < -1.1 || vitesse < 0.1 }
    /// En bar : ce que les freins ajoutent à la récupération, ou le pied posé à l'arrêt.
    var pression: Double { vitesse < 0.1 ? 8 : freine ? 2 + Swift.max(0, -effort - 2100) / 90 : 0 }
}
