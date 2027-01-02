import Foundation

/// Relie le détecteur à la base : chaque fait reçu est écrit au fur et à mesure. Si iOS tue l'app, le suivant reprend au même endroit.
/// Il ne rend que ce qui concerne l'iPhone : allumer ou couper le GPS, annoncer un début ou une fin.
public final class Enregistreur {
    public enum Ordre: Equatable, Sendable {
        case gps(Bool)
        case debut(Trajet)
        case fin(Trajet)
        case abandon
    }

    private let base: Base
    public private(set) var detecteur: Detecteur
    private var points: [PointGPS] = []
    private var energies: [PointEnergie] = []
    /// Au plus quelques secondes de route perdues si l'app est tuée.
    static let lot = 5
    private var garde = Date.distantPast
    static let cle = "detecteur"
    /// La base n'a pas pu écrire, disque plein par exemple.
    public private(set) var erreur: String?

    public init(_ base: Base, reglages: Detecteur.Reglages = .init()) {
        self.base = base
        detecteur = base.lire(Self.cle) ?? Detecteur()
        detecteur.reglages = reglages
        fermerLesOrphelins()
    }

    public var enCours: Trajet? { detecteur.enCours }

    /// Un trajet ouvert que le détecteur ne connaît plus : il se termine à son dernier point, avec ce qui a été enregistré.
    private func fermerLesOrphelins() {
        for t in (try? base.trajetsEnCours()) ?? [] where t.id != detecteur.enCours?.id {
            guard let p = try? base.points(t.id), let d = p.last, p.count > 1 else { try? base.effacerTrajet(t.id); continue }
            var fini = t
            fini.fin = d.date
            fini.arrivee = d.position
            fini.finManquee = (d.vitesse ?? 0) >= Detecteur.roule
            fini.verdict = .aConfirmer
            fini.resumer(p, (try? base.energies(t.id)) ?? [])
            try? base.enregistrer(fini)
        }
    }

    @discardableResult
    public func recevoir(_ e: Detecteur.Evenement, _ date: Date) -> [Ordre] {
        var ordres: [Ordre] = []
        let effets = detecteur.recevoir(e, date)
        for effet in effets {
            switch effet {
            case .gps(let oui): ordres.append(.gps(oui))
            case .debut(let t):
                essayer { try base.enregistrer(t) }
                ordres.append(.debut(t))
            case .points(_, let p): points += p
            case .fin(let t):
                ecrire(t.id)
                (points, energies) = ([], [])
                var fini = t
                // Relu dans la base : le bilan affiché est celui de ce qui est vraiment enregistré.
                if let p = try? base.points(t.id), let e = try? base.energies(t.id), !p.isEmpty { fini.resumer(p, e) }
                essayer { try base.enregistrer(fini) }
                ordres.append(.fin(fini))
            case .abandon(let id):
                (points, energies) = ([], [])
                essayer { try base.effacerTrajet(id) }
                ordres.append(.abandon)
            }
        }
        let transition = effets.contains { if case .points = $0 { false } else { true } }
        if points.count >= Self.lot { ecrire(detecteur.enCours?.id); garde = date }
        // L'arrêt avance sans nouveau point : il s'écrit aussi.
        else if transition || detecteur.gpsUtile && abs(date.timeIntervalSince(garde)) >= Double(Self.lot) { garder(); garde = date }
        return ordres
    }

    /// Une lecture du boîtier. Elle ne compte que pendant un trajet.
    public func energie(_ e: PointEnergie) {
        guard let t = detecteur.enCours, !detecteur.attendLeDepart else { return }
        energies.append(e)
        if energies.count >= Self.lot { ecrire(t.id) }
    }

    /// À appeler quand l'app passe en arrière-plan ou va se fermer.
    public func sauver() { ecrire(detecteur.enCours?.id) }

    public func garer(_ p: Position?) { detecteur.garer(p); garder() }
    public func oublier() { (points, energies) = ([], []); detecteur = Detecteur(reglages: detecteur.reglages); garder() }

    private func ecrire(_ id: UUID?) {
        if let id, !points.isEmpty || !energies.isEmpty, var t = detecteur.enCours ?? (try? base.trajetsEnCours())?.first(where: { $0.id == id }) {
            t.fin = nil
            essayer { try base.enregistrer(t, points: points, energies: energies) }
            // Ce qui n'a pas pu s'écrire attend le prochain essai.
            if erreur != nil { return }
        }
        (points, energies) = ([], [])
        garder()
    }

    private func garder() { essayer { try base.ecrire(Self.cle, detecteur) } }
    private func essayer(_ f: () throws -> Void) { do { try f(); erreur = nil } catch { erreur = "\(error)" } }
}
