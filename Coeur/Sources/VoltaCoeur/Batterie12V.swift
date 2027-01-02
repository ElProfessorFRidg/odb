import Foundation

public enum Etat12V: String, Sendable {
    case repos, incertaine, enCharge
}

public enum Statut12V: Int, Codable, Comparable, Sendable, CaseIterable {
    case bonne, surveiller, faible, urgent
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public struct Bilan12V: Sendable {
    /// `nil` : inconnu, aucune mesure au repos assez récente.
    public var statut: Statut12V?
    /// Quand ce statut a commencé, et s'il remplace un statut plus grave.
    public var depuis: Date?
    public var enAmelioration = false
    public var derniereAuRepos: Mesure?
    public var derniere: Mesure?
    public var etatDerniere: Etat12V?
    public var tendance = Tendance.pasAssez(jours: 0)

    public init() {}

    /// La voiture recharge la 12 V en ce moment : l'app affiche « En charge », sans statut de santé. Sans nouvelle depuis 20 minutes, rien ne le dit plus.
    public var enCharge = false
}

public enum Tendance: Equatable, Sendable {
    case pasAssez(jours: Int)
    /// Volts gagnés ou perdus en 30 jours.
    case mesuree(parMois: Double)
}

/// Les règles de la batterie 12 V (section 4 du cahier des charges).
public struct Batterie12V: Sendable {
    public var seuils: Seuils
    /// Date de pose de la batterie actuelle : les mesures d'avant ne comptent plus.
    public var pose: Date?
    public var calendrier: Calendar

    public init(seuils: Seuils = Seuils(), pose: Date? = nil, calendrier: Calendar = .current) {
        self.seuils = seuils
        self.pose = pose
        self.calendrier = calendrier
    }

    /// Mesures de la 12 V dans l'ordre, batterie actuelle seulement.
    public func utiles(_ mesures: [Mesure]) -> [Mesure] {
        mesures.filter { $0.grandeur == .tension12V && $0.date >= (pose ?? .distantPast) }.sorted { $0.date < $1.date }
    }

    /// `triees` : toutes les mesures de la 12 V, dans l'ordre.
    public func etat(_ m: Mesure, dans triees: [Mesure]) -> Etat12V {
        if m.valeur > seuils.enCharge { return .enCharge }
        guard m.valeur < seuils.reposMax else { return .incertaine }

        let debut = m.date.addingTimeInterval(-seuils.dureeRepos)
        // Recherche par dichotomie : l'historique peut compter des dizaines de milliers de mesures.
        var bas = 0, haut = triees.count
        while bas < haut {
            let milieu = (bas + haut) / 2
            if triees[milieu].date < debut { bas = milieu + 1 } else { haut = milieu }
        }
        var avant: [Mesure] = []
        var i = bas
        while i < triees.count, triees[i].date < m.date { avant.append(triees[i]); i += 1 }

        // Une recharge mesurée l'emporte sur ce que l'utilisateur a confirmé.
        if avant.contains(where: { $0.valeur > seuils.enCharge || $0.contexte == .allumee }) { return .incertaine }
        switch m.contexte {
        case .arretConfirme: return .repos
        case .arretRecent, .allumee: return .incertaine
        case nil: break
        }

        // Le boîtier a-t-il mesuré sans interruption pendant les 2 heures ?
        guard m.source != .manuel, bas > 0 || avant.first?.date == debut else { return .incertaine }
        var dates = avant.filter { $0.source == m.source }.map(\.date)
        if dates.first != debut {
            let precedente = triees[bas - 1]
            guard precedente.source == m.source, precedente.valeur <= seuils.enCharge,
                  precedente.contexte != .allumee else { return .incertaine }
            dates.insert(precedente.date, at: 0)
        }
        dates.append(m.date)
        let continu = zip(dates, dates.dropFirst()).allSatisfy { $1.timeIntervalSince($0) <= seuils.trouMax }
        return continu ? .repos : .incertaine
    }

    public func auRepos(_ mesures: [Mesure]) -> [Mesure] {
        let t = utiles(mesures)
        return t.filter { etat($0, dans: t) == .repos }
    }

    /// Interpolation linéaire pour une batterie au plomb. Toujours affichée avec « ≈ ».
    public static func chargeEstimee(_ v: Double) -> Double {
        let points: [(v: Double, c: Double)] = [(11.8, 0), (12.0, 25), (12.2, 50), (12.4, 75), (12.7, 100)]
        if v <= points[0].v { return 0 }
        for (a, b) in zip(points, points.dropFirst()) where v <= b.v {
            return a.c + (v - a.v) / (b.v - a.v) * (b.c - a.c)
        }
        return 100
    }

    /// Une médiane par jour, pour la courbe et la tendance.
    public func parJour(_ repos: [Mesure]) -> [(jour: Date, tension: Double)] {
        Dictionary(grouping: repos) { calendrier.startOfDay(for: $0.date) }
            .map { (jour: $0.key, tension: Statistiques.mediane($0.value.map(\.valeur))!) }
            .sorted { $0.jour < $1.jour }
    }

    public func tendance(_ repos: [Mesure], a date: Date) -> Tendance {
        let debut = date.addingTimeInterval(-seuils.fenetreTendance)
        let jours = parJour(repos.filter { $0.date >= debut && $0.date <= date })
        guard jours.count >= seuils.joursTendance,
              let p = Statistiques.pente(jours.map { (x: $0.jour.timeIntervalSinceReferenceDate / 86400, y: $0.tension) })
        else { return .pasAssez(jours: jours.count) }
        return .mesuree(parMois: p * 30)
    }

    public func bilan(_ mesures: [Mesure], maintenant: Date = Date()) -> Bilan12V {
        let triees = utiles(mesures).filter { $0.date <= maintenant }
        let repos = triees.filter { etat($0, dans: triees) == .repos }
        var b = Bilan12V()
        b.tendance = tendance(repos, a: maintenant)
        b.derniere = triees.last
        b.etatDerniere = triees.last.map { etat($0, dans: triees) }
        b.enCharge = b.etatDerniere == .enCharge && maintenant.timeIntervalSince(triees.last!.date) < seuils.trouMax
        b.derniereAuRepos = repos.last

        // Le statut dépend du précédent (retour après 3 bonnes mesures) : on rejoue les mesures dans l'ordre.
        var statut: Statut12V?
        let baisses = joursEnBaisse(repos)
        for i in repos.indices {
            let brut = statutBrut(repos, jusqua: i, baisses: baisses)
            guard let actuel = statut else { (statut, b.depuis) = (brut, repos[i].date); continue }
            if brut > actuel {
                (statut, b.depuis, b.enAmelioration) = (brut, repos[i].date, false)
            } else if brut < actuel, peutRemonter(repos, jusqua: i, depuis: actuel) {
                (statut, b.depuis, b.enAmelioration) = (brut, repos[i].date, true)
            }
        }
        // Un silence de 7 jours rend un bon statut inconnu, mais n'efface pas une batterie faible.
        if let d = repos.last?.date, maintenant.timeIntervalSince(d) > seuils.joursInconnu, (statut ?? .bonne) < .faible {
            statut = nil
            b.depuis = d.addingTimeInterval(seuils.joursInconnu)
        }
        b.statut = statut
        return b
    }

    private func statutBrut(_ repos: [Mesure], jusqua i: Int, baisses: Set<Date>) -> Statut12V {
        let m = repos[i]
        if m.valeur < seuils.urgent { return .urgent }

        var premiereBasse: Date?
        for x in repos[...i].reversed() {
            guard x.valeur < seuils.faible else { break }
            premiereBasse = x.date
        }
        if let p = premiereBasse, m.date.timeIntervalSince(p) >= seuils.ecartFaible { return .faible }

        let debut = m.date.addingTimeInterval(-seuils.fenetreMediane)
        let recentes = repos[...i].reversed().prefix { $0.date >= debut }.map(\.valeur)
        if let med = Statistiques.mediane(recentes), med < seuils.bonne { return .surveiller }
        return baisses.contains(calendrier.startOfDay(for: m.date)) ? .surveiller : .bonne
    }

    /// Les jours où la pente des 30 jours précédents dépasse la baisse permise. Un calcul par jour, pas par mesure.
    private func joursEnBaisse(_ repos: [Mesure]) -> Set<Date> {
        let jours = parJour(repos).map { (x: $0.jour.timeIntervalSinceReferenceDate / 86400, y: $0.tension, jour: $0.jour) }
        var r: Set<Date> = []
        var debut = 0
        for i in jours.indices {
            while jours[i].x - jours[debut].x > seuils.fenetreTendance / 86400 { debut += 1 }
            guard i - debut + 1 >= seuils.joursTendance,
                  let p = Statistiques.pente(jours[debut...i].map { (x: $0.x, y: $0.y) }) else { continue }
            if p * 30 <= -seuils.baisseMensuelle { r.insert(jours[i].jour) }
        }
        return r
    }

    private func peutRemonter(_ repos: [Mesure], jusqua i: Int, depuis s: Statut12V) -> Bool {
        let dernieres = repos[...i].suffix(seuils.mesuresRetour)
        let seuil = switch s {
        case .urgent: seuils.urgent
        case .faible: seuils.faible
        case .surveiller, .bonne: seuils.bonne
        }
        // Tolérance d'un demi-millivolt : 12,45 doit valoir 12,4 + 0,05.
        return dernieres.count == seuils.mesuresRetour
            && dernieres.allSatisfy { $0.valeur >= seuil + seuils.margeRetour - 0.0005 }
    }
}
