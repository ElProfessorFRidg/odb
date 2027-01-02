import Foundation
import Observation
import VoltaCoeur

/// Les données de l'app et ce qui s'en déduit. Chaque changement est écrit aussitôt dans la base.
@MainActor @Observable
final class Magasin {
    let options: OptionsLancement
    /// Données inventées, dans une base en mémoire : elles ne touchent jamais aux vraies.
    let demo: Bool
    let base: Base
    /// La base n'a pas pu s'ouvrir. L'app marche, mais rien ne sera gardé.
    private(set) var erreurBase: String?

    private(set) var mesures: [Mesure] = []
    private(set) var alertes: [Alerte] = []
    var seuils = Seuils() { didSet { garder("seuils", seuils); recalculer() } }
    var carnet = Carnet() { didSet { garder("carnet", carnet); recalculer() } }
    var etalonnage: Etalonnage? { didSet { garder("etalonnage", etalonnage) } }
    var rappel = Rappel() { didSet { garder("rappel", rappel); if !demo { Notifications.programmerRappel(rappel) } } }

    var decalage: Double { etalonnage?.decalage ?? 0 }

    private(set) var bilan = Bilan12V()
    private(set) var etats12V: [UUID: Etat12V] = [:]
    private(set) var supprimee: Mesure?

    init(_ options: OptionsLancement, demo: Bool) {
        self.options = options
        self.demo = demo
        do {
            base = try demo ? Base() : Base(Self.chemin(options.base))
        } catch {
            erreurBase = "\(error)"
            base = try! Base()
        }
        if demo {
            mesures = options.demo.mesures()
            try? base.enregistrer(mesures)
            recalculer()
            if let a = Alerte.pour(bilan, journal: [], seuils: seuils) { alertes = [a] }
        } else {
            seuils = base.lire("seuils") ?? Seuils()
            carnet = base.lire("carnet") ?? Carnet()
            etalonnage = base.lire("etalonnage")
            rappel = base.lire("rappel") ?? Rappel()
            mesures = (try? base.aAfficher()) ?? []
            alertes = (try? base.alertes()) ?? []
            recalculer()
            noterSilence()
        }
    }

    /// Lisible en arrière-plan après le premier déverrouillage, comme le demande la reconnexion Bluetooth.
    private static func chemin(_ nom: String) throws -> String {
        let d = URL.applicationSupportDirectory.appending(path: "Volta", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return d.appending(path: "\(nom).sqlite").path(percentEncoded: false)
    }

    private func garder(_ cle: String, _ v: some Encodable) { try? base.ecrire(cle, v) }

    var regles: Batterie12V { Batterie12V(seuils: seuils, pose: carnet.pose) }

    /// L'âge des mesures et le statut changent avec le temps, même sans nouvelle mesure.
    func rafraichir() { recalculer(); noterSilence() }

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
        guard let m = bilan.derniere, bilan.etatDerniere == .incertaine, m.contexte == nil, m.valeur < seuils.reposMax,
              Date().timeIntervalSince(m.date) < 86400 else { return nil }
        return m
    }

    /// « Oui » n'est proposé d'avance que si rien n'a été mesuré dans les 2 heures d'avant.
    func arretProbable(a date: Date, sauf m: Mesure? = nil) -> Bool {
        !mesures.contains {
            $0.source != .manuel && $0.id != m?.id && ($0.releve == nil || $0.releve != m?.releve)
                && $0.date <= date && date.timeIntervalSince($0.date) < seuils.dureeRepos
        }
    }

    // MARK: Changements

    func confirmer(_ m: Mesure, _ c: Contexte) {
        var n = m
        n.contexte = c
        enregistrer(n)
    }

    /// Ajoute ou remplace une mesure.
    func enregistrer(_ m: Mesure) {
        mesures.removeAll { $0.id == m.id }
        integrer([m])
    }

    /// Un relevé du boîtier, corrigé par l'étalonnage.
    /// `fini` est faux tant que le reste du relevé arrive : iOS ne demande pas l'accord pour les notifications par-dessus une lecture.
    func ajouter(_ nouvelles: [Mesure], fini: Bool = true) { integrer(nouvelles.map { etalonnage?.appliquer($0) ?? $0 }, fini: fini) }

    private var accordDu = false

    private func integrer(_ nouvelles: [Mesure], fini: Bool = true) {
        if !demo, mesures.isEmpty, !nouvelles.isEmpty { accordDu = true }
        let premiere = accordDu && fini
        if fini { accordDu = false }
        do { try base.enregistrer(nouvelles) } catch { erreurBase = "\(error)" }
        mesures = (mesures + nouvelles).sorted { $0.date < $1.date }
        recalculer()
        var envois = [Alerte.pour(bilan, journal: alertes, seuils: seuils)].compactMap { $0 }
        if let c = nouvelles.last(where: { $0.grandeur == .charge }), c.source != .csv {
            envois += [Alerte.chargeBasse(c.valeur, journal: alertes, seuils: seuils)].compactMap { $0 }
        }
        if !envois.isEmpty {
            alertes = envois + alertes
            try? base.enregistrer(envois)
        }
        guard !demo else { return }
        Task {
            if premiere { await Notifications.demander() }
            envois.forEach(Notifications.envoyer)
            Notifications.programmerAucuneMesure(depuis: bilan.derniereAuRepos?.date, seuils: seuils)
            if premiere { Notifications.programmerRappel(rappel) }
        }
    }

    func supprimer(_ m: Mesure) {
        mesures.removeAll { $0.id == m.id }
        try? base.supprimer(m.id)
        supprimee = m
        recalculer()
    }

    func annulerSuppression() {
        guard let m = supprimee else { return }
        supprimee = nil
        try? base.enregistrer([m])
        mesures = (mesures + [m]).sorted { $0.date < $1.date }
        recalculer()
    }

    func oublierSuppression() { supprimee = nil }

    /// Le rappel « aucune mesure » a été envoyé par iOS, app fermée : on l'inscrit au journal à sa vraie date.
    private func noterSilence() {
        guard let d = bilan.derniereAuRepos?.date.addingTimeInterval(seuils.joursInconnu), d < Date(),
              !alertes.contains(where: { $0.type == .aucuneMesure && $0.date >= d }) else { return }
        let a = Alerte(date: d, type: .aucuneMesure)
        alertes = (alertes + [a]).sorted { $0.date > $1.date }
        try? base.enregistrer([a])
    }

    // MARK: Fichiers

    /// Relue dans la base : l'export contient aussi les relevés que l'app n'affiche plus un par un.
    func sauvegarde() throws -> Sauvegarde { Sauvegarde(mesures: try base.toutes(), alertes: alertes, seuils: seuils, carnet: carnet, etalonnage: etalonnage) }

    /// Fusionne une sauvegarde : les mesures déjà présentes ne sont pas doublées.
    func importer(_ s: Sauvegarde) throws -> Int {
        let connues = Set(try base.toutes().map(\.id)), vues = Set(alertes.map(\.id))
        let nouvelles = s.mesures.filter { !connues.contains($0.id) && (demo || $0.source != .demo) }
        let nouvellesAlertes = s.alertes.filter { !vues.contains($0.id) }
        try base.enregistrer(nouvelles)
        try base.enregistrer(nouvellesAlertes)
        alertes = (alertes + nouvellesAlertes).sorted { $0.date > $1.date }
        mesures = try base.aAfficher()
        seuils = s.seuils
        carnet = s.carnet
        etalonnage = s.etalonnage ?? etalonnage
        return nouvelles.count
    }

    func importer(csv nouvelles: [Mesure]) throws {
        try base.enregistrer(nouvelles)
        mesures = try base.aAfficher()
        recalculer()
    }
}
