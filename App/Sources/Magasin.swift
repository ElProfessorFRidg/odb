import Observation
import SwiftUI
import VoltaCoeur

/// L'état de l'app. Pour l'instant en mémoire, avec le simulateur ; la base locale arrive à l'étape 4.
@MainActor @Observable
final class Magasin {
    let options: OptionsLancement
    private(set) var mesures: [Mesure] = []
    private(set) var alertes: [Alerte] = []
    var seuils = Seuils() { didSet { recalculer() } }
    var carnet = Carnet() { didSet { recalculer() } }

    private(set) var bilan: Bilan12V
    /// La 12 V de la batterie actuelle, avec son état déjà calculé.
    private(set) var etats12V: [UUID: Etat12V] = [:]

    private(set) var boitier: EtatBoitier
    private(set) var progression = 0.0
    private(set) var manquantes: [Grandeur] = []
    private(set) var journal: [String] = []
    private(set) var supprimee: Mesure?
    private var tache: Task<Void, Never>?

    init(_ options: OptionsLancement) {
        self.options = options
        boitier = options.etat ?? .connecte
        bilan = Bilan12V(tendance: .pasAssez(jours: 0))
        mesures = options.demo.mesures()
        if options.demo == .partielle { manquantes = [.sante, .temperature] }
        if options.etat == .lecture { progression = 0.6 }
        recalculer()
        // Le journal de la démo contient l'alerte que ce bilan aurait envoyée.
        if let a = Alerte.pour(bilan, journal: [], seuils: seuils) { alertes = [a] }
    }

    var regles: Batterie12V { Batterie12V(seuils: seuils, pose: carnet.pose) }

    private func recalculer() {
        let r = regles
        bilan = r.bilan(mesures)
        let t = r.utiles(mesures)
        etats12V = Dictionary(uniqueKeysWithValues: t.map { ($0.id, r.etat($0, dans: t)) })
    }

    func derniere(_ g: Grandeur) -> Mesure? { mesures.last { $0.grandeur == g } }
    var sante: Double? { GrosseBatterie(seuils: seuils).sante(mesures) ?? derniere(.sante)?.valeur }
    var auRepos: [Mesure] { mesures.filter { etats12V[$0.id] == .repos } }

    /// Le dernier relevé du boîtier qui attend « à l'arrêt depuis plus de 2 h ? ».
    var aConfirmer: Mesure? {
        guard let m = bilan.derniere, bilan.etatDerniere == .incertaine, m.contexte == nil, m.valeur < seuils.reposMax else { return nil }
        return m
    }

    func confirmer(_ m: Mesure, _ c: Contexte) {
        var n = m
        n.contexte = c
        enregistrer(n)
    }

    /// Ajoute ou remplace une mesure, puis décide s'il faut alerter.
    func enregistrer(_ m: Mesure) {
        mesures.removeAll { $0.id == m.id }
        ajouter([m])
    }

    private func ajouter(_ nouvelles: [Mesure]) {
        mesures = (mesures + nouvelles).sorted { $0.date < $1.date }
        recalculer()
        if let a = Alerte.pour(bilan, journal: alertes, seuils: seuils) { alertes.insert(a, at: 0) }
    }

    func supprimer(_ m: Mesure) {
        mesures.removeAll { $0.id == m.id }
        supprimee = m
        recalculer()
    }

    func annulerSuppression() {
        guard let m = supprimee else { return }
        supprimee = nil
        mesures = (mesures + [m]).sorted { $0.date < $1.date }
        recalculer()
    }

    func oublierSuppression() { supprimee = nil }

    var sauvegarde: Sauvegarde { Sauvegarde(mesures: mesures, alertes: alertes, seuils: seuils, carnet: carnet) }

    /// Fusionne une sauvegarde : les mesures déjà présentes ne sont pas doublées.
    func importer(_ s: Sauvegarde) -> Int {
        let connues = Set(mesures.map(\.id)), vues = Set(alertes.map(\.id))
        let nouvelles = s.mesures.filter { !connues.contains($0.id) }
        alertes = (alertes + s.alertes.filter { !vues.contains($0.id) }).sorted { $0.date > $1.date }
        seuils = s.seuils
        carnet = s.carnet
        mesures = (mesures + nouvelles).sorted { $0.date < $1.date }
        recalculer()
        return nouvelles.count
    }

    func relever() {
        guard tache == nil else { return }
        tache = Task {
            await lire()
            tache = nil
        }
    }

    private func lire() async {
        boitier = .recherche
        progression = 0
        let b = Simulateur(.normal, delai: .milliseconds(55))
        do {
            try await b.connecter()
            boitier = .lecture
            let r = try await Lecteur().relever(b, complet: true) { [weak self] p in
                await MainActor.run { withAnimation(.snappy) { self?.progression = p } }
            }
            journal = await b.recues
            manquantes = r.echecs.map(\.grandeur)
            withAnimation(.snappy) { ajouter(r.mesures); boitier = r.mesures.count == 1 ? .voitureMuette : .connecte }
        } catch {
            boitier = .endormi
        }
        await b.deconnecter()
    }
}
