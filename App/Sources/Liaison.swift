import Observation
import SwiftUI
import UIKit
import VoltaCoeur

/// Le lien avec le boîtier : recherche, relevés, direct. Décide quand lire et quand rendre la main.
@MainActor @Observable
final class Liaison {
    private let magasin: Magasin
    private let vgate: Vgate?

    /// Le seul état du boîtier. Tous les écrans montrent celui-ci.
    private(set) var etat: EtatBoitier = .aucun
    /// La liste des boîtiers se remplit. Chercher ne change rien au boîtier déjà relié.
    private(set) var enRecherche = false
    private(set) var progression = 0.0
    /// Données que le dernier relevé n'a pas pu lire.
    private(set) var manquantes: [Grandeur] = []
    private(set) var trouves: [BoitierTrouve] = []
    private(set) var nom: String?
    /// Les valeurs de l'écran « En direct », avec leur dernière minute.
    private(set) var tableau = TableauDeBord()
    private(set) var journal = Journal()
    /// Comment lire la voiture. Absent tant que le choix n'a pas été fait.
    private(set) var choixLecture: ModeLecture?
    /// La démo montre tout.
    var lecture: ModeLecture { choixLecture ?? (magasin.demo ? .freins : .traction) }
    /// En écoute seule, rien n'est passé sur la prise.
    private(set) var silence = false

    /// Le relevé complet en cours, et ceux qui sont gardés.
    private(set) var copie: (moment: ReleveComplet.Moment, part: Double)?
    private(set) var releves: [ReleveComplet.Fiche] = []
    /// Le dernier n'a rien pu lire.
    private(set) var copieVide = false

    /// Pour le carnet de trajets : la voiture est-elle allumée, et ce que dit la grosse batterie en roulant.
    var surVoiture: (Bool) -> Void = { _ in }
    var surEnergie: (PointEnergie) -> Void = { _ in }
    /// Un trajet est en cours ou se vérifie : le boîtier est lu même en arrière-plan.
    private var enSuivi = false

    var directOuvert = false { didSet { if directOuvert, !oldValue { ouvrirDirect() } } }
    private var session: Task<Void, Never>?
    private var essai: Task<Void, Never>?
    /// L'essai en cours vient d'un appui, pas du retour dans l'app.
    private var essaiManuel = false
    private var recherche: Task<Void, Never>?
    private var premierPlan = false
    /// Un relevé demandé pendant l'attente entre deux relevés automatiques.
    private var demande = false

    init(_ magasin: Magasin) {
        self.magasin = magasin
        journal = magasin.base.lire("journal") ?? Journal()
        releves = magasin.base.fichesReleves
        choixLecture = magasin.base.lire("lecture")
        guard !magasin.demo, magasin.options.scenario == nil else {
            vgate = nil
            let connu: BoitierConnu? = magasin.base.lire("boitier")
            nom = magasin.demo ? (magasin.options.etat == .aucun ? nil : "IOS-Vlink") : connu?.nom
            etat = magasin.options.etat ?? (nom == nil ? .aucun : .connecte)
            if magasin.options.demo == .partielle { manquantes = [.sante, .temperature] }
            if etat == .lecture { progression = 0.6 }
            reprend = etat == .connexion
            return
        }
        let v = Vgate()
        vgate = v
        v.noter = { [weak self] in self?.journal.noter($0) }
        v.surRadio = { [weak self] r in self?.radioChangee(r) }
        v.surTrouve = { [weak self] b in
            guard let self else { return }
            withAnimation(.snappy) { self.trouves.removeAll { $0.id == b.id }; self.trouves.append(b); self.trouves.sort { $0.signal > $1.signal } }
        }
        v.surConnexion = { [weak self] in self?.lancer(manuel: self?.essaiManuel == true) }
        v.surDeconnexion = { [weak self] voulue in
            guard let self, self.session == nil, self.essai == nil, self.etat != .endormi, self.etat != .voitureMuette else { return }
            self.passer(voulue ? .attente : .horsDePortee)
        }
        // Sans boîtier choisi, l'autorisation Bluetooth n'est pas encore demandée.
        if let b: BoitierConnu = magasin.base.lire("boitier") {
            nom = b.nom
            etat = .connexion
            v.demarrer(b)
        }
    }

    var demo: Bool { magasin.demo }
    var occupe: Bool { etat == .lecture || etat == .recherche || etat == .connexion }
    /// Une relecture automatique ne change pas l'état : seul un changement réel se voit.
    private func passer(_ e: EtatBoitier) {
        guard etat != e else { return }
        withAnimation(.snappy(duration: 0.35)) {
            etat = e
            if !occupe { reprend = false }
        }
    }
    /// Un nouvel essai après un échec : la consigne reste en place et montre où il en est.
    private(set) var reprend = false

    struct Statut { let texte, icone: String; let couleur: Teinte }
    /// Le mot, l'icône et la couleur du boîtier, les mêmes sur tous les écrans.
    var statut: Statut {
        if magasin.demo, etat == .connecte { return Statut(texte: "Démo", icone: "play.circle.fill", couleur: Palette.marque) }
        return Statut(texte: etat.texte, icone: etat.icone, couleur: etat.encre)
    }
    /// L'avancement du relevé. Absent pendant la connexion : sa durée ne se devine pas.
    var part: Double? { etat == .lecture ? progression : nil }
    /// La voiture était allumée au dernier relevé, il y a moins de 3 minutes.
    var voitureAllumee: Bool {
        guard let m = magasin.bilan.derniere else { return false }
        return m.valeur > magasin.seuils.enCharge && Date().timeIntervalSince(m.date) < 180
    }

    // MARK: Actions

    func chercher() {
        trouves = []
        guard let vgate else {
            trouves = [BoitierTrouve(id: UUID(), nom: "IOS-Vlink", signal: -58)]
            return
        }
        enRecherche = true
        if nom == nil { passer(.recherche) }
        vgate.demarrer(magasin.base.lire("boitier"))
        vgate.chercher()
        if vgate.radio == .eteinte || vgate.radio == .refusee { radioChangee(vgate.radio) }
        recherche?.cancel()
        recherche = Task {
            try? await Task.sleep(for: .seconds(21))
            guard !Task.isCancelled else { return }
            arreterRecherche()
        }
    }

    func arreterRecherche() {
        recherche?.cancel()
        recherche = nil
        vgate?.arreterRecherche()
        enRecherche = false
        if etat == .recherche { passer(.aucun) }
    }

    func choisir(_ b: BoitierTrouve) {
        recherche?.cancel()
        (recherche, enRecherche) = (nil, false)
        session?.cancel()
        nom = b.nom
        guard let vgate else {
            try? magasin.base.ecrire("boitier", BoitierConnu(id: b.id, nom: b.nom))
            lancer(manuel: true)
            return
        }
        vgate.choisir(b)
        retenir()
        essayer()
    }

    func oublier() {
        session?.cancel()
        essai?.cancel()
        essai = nil
        vgate?.oublier()
        try? magasin.base.ecrire("boitier", BoitierConnu?.none)
        (nom, etat) = (nil, .aucun)
    }

    func lire(_ m: ModeLecture) {
        withAnimation(.snappy) { (choixLecture, silence, tableau) = (m, false, TableauDeBord()) }
        try? magasin.base.ecrire("lecture", m)
    }

    /// Le bouton « relever ».
    func relever() {
        guard etat != .lecture, etat != .recherche, nom != nil else { return }
        reprend = reprend || etat.bloque
        if session != nil {
            demande = true
            progression = 0
            // Pendant la connexion, la lecture suit d'elle-même.
            if !enDirect, etat != .connexion { passer(.lecture) }
            return
        }
        guard let vgate else { lancer(manuel: true); return }
        if vgate.estConnecte { lancer(manuel: true) } else { essayer() }
    }

    /// Le tableau de bord s'ouvre : le boîtier en veille est rappelé tout de suite.
    private func ouvrirDirect() {
        guard session == nil, nom != nil else { return }
        if let vgate, !vgate.estConnecte { essayer() } else { lancer(manuel: true) }
    }

    /// Une demande ne reste jamais sans réponse : après 8 secondes, l'écran dit où ça en est.
    private func essayer(manuel: Bool = true) {
        guard let vgate else { return }
        if vgate.radio == .eteinte || vgate.radio == .refusee { radioChangee(vgate.radio); return }
        progression = 0
        passer(.connexion)
        essai?.cancel()
        essaiManuel = manuel
        essai = Task {
            vgate.attendreMaintenant()
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            (essai, essaiManuel) = (nil, false)
            guard session == nil else { return }
            // iOS continue de l'attendre : il se reliera seul en approchant.
            if etat == .connexion { passer(manuel ? .endormi : .horsDePortee) }
            abandonner()
        }
    }

    func premierPlan(_ actif: Bool) {
        guard premierPlan != actif else { return }
        premierPlan = actif
        guard let vgate, nom != nil else {
            if actif, directOuvert, nom != nil { lancer(manuel: false) }
            return
        }
        if actif {
            if session == nil { essayer(manuel: false) }
        } else {
            try? magasin.base.ecrire("journal", journal)
        }
    }

    /// Sans boîtier, ou s'il ne répond pas, le trajet continue sans lui.
    func suivre(_ oui: Bool) {
        enSuivi = oui
        guard oui, nom != nil, session == nil else { return }
        if let vgate { vgate.attendreMaintenant() } else if magasin.options.scenario != nil { lancer(manuel: false) }
    }

    // MARK: Relevés complets

    /// À l'arrêt seulement : plusieurs centaines de questions d'affilée n'ont rien à faire sur une voiture qui roule.
    func copier(_ m: ReleveComplet.Moment) {
        guard copie == nil, nom != nil, !enSuivi, lecture != .ecoute, tableau.vitesse()?.valeur ?? 0 < 1 else { return }
        withAnimation(.snappy) { (copie, copieVide) = ((moment: m, part: 0), false) }
        // Une session ouverte le fera à son prochain tour.
        if session == nil { relever() } else { demande = true }
        if session == nil, essai == nil { abandonner() }
    }

    /// Le boîtier n'est pas venu, ou a été perdu en route : rien n'est gardé à moitié.
    private func abandonner() {
        if copie != nil { withAnimation(.snappy) { (copie, copieVide) = (nil, true) } }
        rendre(false)
    }

    // MARK: Labo

    /// Le boîtier, prêté au labo jusqu'à la fin du script. `false` s'il n'a pas pu l'être.
    private var pret: (faire: (any Boitier) async -> Void, fin: CheckedContinuation<Bool, Never>)?

    func preter(_ faire: @escaping (any Boitier) async -> Void) async -> Bool {
        guard pret == nil, copie == nil, nom != nil, !enSuivi else { return false }
        return await withCheckedContinuation { k in
            pret = (faire, k)
            if session == nil { relever() } else { demande = true }
            if session == nil, essai == nil { abandonner() }
        }
    }

    private func rendre(_ fait: Bool) {
        let p = pret
        pret = nil
        p?.fin.resume(returning: fait)
    }

    func releve(_ id: UUID) -> ReleveComplet? { magasin.base.releve(id) }
    func supprimerReleve(_ id: UUID) {
        try? magasin.base.supprimerReleve(id)
        releves = magasin.base.fichesReleves
    }

    func exporterReleves() -> Data? {
        try? ReleveComplet.exporter(releves.compactMap { magasin.base.releve($0.id) }, app: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
    }

    private func photographier(_ b: some Boitier, _ m: ReleveComplet.Moment) async throws {
        defer { withAnimation(.snappy) { copie = nil } }
        if let s = b as? Simulateur { await s.changer(.init(m)) }
        let r = try await Lecteur(profil: lecture.profil).releverTout(b, m, progression: { await self.avancerCopie($0) })
        copieVide = r.lues == 0
        guard r.lues > 0 else { return }
        try? magasin.base.garder(r)
        withAnimation(.snappy) { releves = magasin.base.fichesReleves }
    }

    private func avancerCopie(_ p: Double) { copie?.part = p }

    private func radioChangee(_ r: Vgate.Radio) {
        switch r {
        case .eteinte: passer(.bluetoothCoupe)
        case .refusee: passer(.autorisationRefusee)
        case .prete:
            guard etat == .bluetoothCoupe || etat == .autorisationRefusee else { break }
            if nom == nil { passer(enRecherche ? .recherche : .aucun) } else if premierPlan, session == nil { essayer(manuel: false) } else { passer(.horsDePortee) }
        case .inconnue: break
        }
    }

    private func retenir() { if let b = vgate?.connu { try? magasin.base.ecrire("boitier", b) } }

    // MARK: Relevés

    private func lancer(manuel: Bool) {
        guard session == nil else { return }
        demande = manuel
        essai?.cancel()
        (essai, essaiManuel) = (nil, false)
        // Une demande faite pendant que le boîtier est déjà relié passe droit à la lecture.
        if vgate != nil, ![.connecte, .lecture].contains(etat) { passer(.connexion) }
        session = Task {
            // Quelques secondes de plus pour finir un relevé quand l'app passe en arrière-plan.
            var fond = UIBackgroundTaskIdentifier.invalid
            @MainActor func finir() {
                if fond != .invalid { UIApplication.shared.endBackgroundTask(fond) }
                fond = .invalid
            }
            fond = UIApplication.shared.beginBackgroundTask { finir() }
            await conduire()
            session = nil
            // Un appui pendant que le boîtier se libérait. Sinon, aucun état ne reste en suspens.
            if etat == .lecture || etat == .connexion, essai == nil { demande ? relancer() : passer(.horsDePortee) }
            if essai == nil { abandonner() }
            try? magasin.base.ecrire("journal", journal)
            if let r = vgate?.radio, r == .eteinte || r == .refusee { radioChangee(r) }
            // iOS ne doit pas suspendre l'app avant que la connexion suivante soit programmée.
            for _ in 0..<30 where vgate?.enLiberation == true { try? await Task.sleep(for: .milliseconds(100)) }
            finir()
        }
    }

    private func relancer() {
        demande = false
        if vgate == nil { lancer(manuel: true) } else { essayer() }
    }

    private func conduire() async {
        if let vgate {
            do {
                try await vgate.connecter()
                retenir()
                await boucle(vgate)
            } catch {
                // Boîtier oublié ou changé pendant la connexion.
                guard !Task.isCancelled else { return }
                demande = false
                passer(vgate.estConnecte ? .endormi : .horsDePortee)
                vgate.liberer(reprise: enSuivi ? 60 : 15 * 60)
            }
        } else {
            let b = Simulateur(directOuvert || enSuivi ? .conduite : magasin.options.scenario ?? .normal, delai: .milliseconds(directOuvert ? 45 : 34))
            try? await b.connecter()
            await boucle(b)
            if !directOuvert { for c in await b.recues { journal.noter("→ \(c)") } }
        }
    }

    private func boucle(_ b: some Boitier) async {
        let lecteur = Lecteur()
        // Le boîtier sort d'un relevé ordinaire : ses réglages tiennent encore.
        var chaud = false, premier = true
        while !Task.isCancelled {
            // Après une coupure radio brève, le canal est à rouvrir. Sinon, ne fait rien.
            if let vgate { try? await vgate.connecter() }
            // Un relevé demandé à la main lit tout. Seul, l'app ne réveille pas une voiture éteinte.
            // Un relevé complet ou un script attend : la tension suffit avant de lui laisser la place. Pareil pour le tableau de bord, voiture allumée.
            let attendu = pret != nil || copie != nil, rapide = premier && enDirect
            let complet: Bool? = attendu ? false : demande ? true : nil
            if demande { passer(.lecture) }
            (demande, premier) = (false, false)
            progression = 0
            let avancer: @Sendable (Double) async -> Void = { await self.avancer($0) }, premiere: @Sendable (Mesure) async -> Void = { await self.recevoirTension($0) }
            guard let r = try? await (lecture == .ecoute ? LecteurEcoute.relever(b, rapide: rapide, seuils: magasin.seuils, premiere: premiere, progression: avancer)
                                      : lecteur.relever(b, complet: complet, rapide: rapide, chaud: chaud, seuils: magasin.seuils, premiere: premiere, progression: avancer)),
                  let tension = r.mesures.first?.valeur else {
                guard !Task.isCancelled else { return }
                demande = false
                passer(vgate?.estConnecte == false ? .horsDePortee : .endormi)
                vgate?.liberer(reprise: enSuivi ? 60 : 15 * 60)
                return
            }
            guard !Task.isCancelled else { return }
            for e in r.echecs where e.erreur == .illisible { journal.noter("Valeur masquée, \(e.grandeur.rawValue) : \(e.brute)") }
            chaud = lecture != .ecoute && r.mesures.count > 1
            let allumee = tension > magasin.seuils.enCharge
            // La voiture a été interrogée, au-delà du boîtier.
            let interrogee = !attendu && !(rapide && allumee) && (complet == true || allumee)
            withAnimation(.snappy(duration: 0.35)) {
                if interrogee || !allumee { manquantes = interrogee && r.mesures.count > 1 ? r.echecs.map(\.grandeur) : [] }
                // La tension est déjà gardée.
                magasin.ajouter(Array(r.mesures.dropFirst()))
            }
            // En écoute, une voiture allumée peut ne rien diffuser : elle ne dort pas pour autant.
            passer(interrogee && r.mesures.count == 1 && !(allumee && lecture == .ecoute) ? .voitureMuette : .connecte)

            if pret != nil || copie != nil || enDirect || enSuivi { chaud = false }
            if let p = pret {
                await p.faire(b)
                rendre(true)
                guard !Task.isCancelled else { return }
                continue
            }
            if let m = copie?.moment {
                do { try await photographier(b, m) } catch { continue }
                guard !Task.isCancelled else { return }
            }

            // Branchée, la 12 V monte aussi : ce n'est pas un départ.
            let branchee = r.mesures.contains { $0.grandeur == .cableBranche && $0.valeur > 0 }
            if interrogee || !allumee { surVoiture(allumee && !branchee) }
            // Voiture éteinte, le direct s'arrête : ses lectures garderaient la voiture éveillée.
            if enDirect || enSuivi, allumee, await suivreEnDirect(b, lecteur) { continue }
            guard vgate != nil else { return }
            // Un appui pendant une relecture automatique.
            if demande { continue }
            switch Suite.apres(tension: tension, premierPlan: premierPlan, trajet: enSuivi, seuils: magasin.seuils) {
            case .relireDans(let s):
                let fin = Date().addingTimeInterval(s)
                while Date() < fin, premierPlan, !directOuvert, !enSuivi, !demande, vgate?.estConnecte == true { try? await Task.sleep(for: .seconds(1)) }
                guard !Task.isCancelled else { return }
                if vgate?.estConnecte != true { passer(.horsDePortee); return }
                if !premierPlan { vgate?.liberer(reprise: enSuivi ? 60 : 15 * 60); return }
            case .deconnecter(let reprise):
                if vgate?.estConnecte != true { passer(.horsDePortee) } else if etat == .connecte, premierPlan {
                    // Le temps de voir que le relevé a réussi.
                    try? await Task.sleep(for: .seconds(1.5))
                    if demande { continue }
                }
                if etat != .voitureMuette, etat != .horsDePortee { passer(.attente) }
                vgate?.liberer(reprise: reprise)
                return
            }
        }
    }

    private var enDirect: Bool { directOuvert && premierPlan }

    /// Écran ouvert, lit sans pause pour le tableau de bord. Sinon, pendant un trajet, une lecture toutes les 2 secondes suffit.
    /// Rend `true` quand un relevé complet est dû, et `false` quand plus personne n'attend de valeurs ou que la voiture s'éteint.
    private func suivreEnDirect(_ b: some Boitier, _ lecteur: Lecteur) async -> Bool {
        do {
            while !Task.isCancelled, enDirect || enSuivi {
                if copie != nil { return true }
                let ecoute = lecture == .ecoute
                if let fini = enDirect ? try await (ecoute ? entendre(b) : montrer(b)) : try await (ecoute ? guetter(b) : veiller(b, lecteur)) { return fini }
            }
        } catch {}
        return false
    }

    private func montrer(_ b: some Boitier) async throws -> Bool? {
        let fin = Date().addingTimeInterval(300)
        let mode = lecture
        var l = LecteurDirect(profil: mode.profil), tours = 0
        try await l.preparer(b)
        while enDirect, mode == lecture, !Task.isCancelled {
            try await l.tourner(b) { await self.recevoir($0) }
            if let e = PointEnergie(tableau) { surEnergie(e) }
            tours += 1
            if l.muet { return false }
            // Le boîtier redonne la 12 V sans interroger la voiture : dès qu'elle s'éteint, les lectures cessent, pour ne pas la garder éveillée.
            if tours % 13 == 0 {
                let allumee = try await lecteur12V(b)
                surVoiture(allumee)
                if !allumee { return false }
            }
            if Date() > fin, vgate != nil { return true }
        }
        return nil
    }

    /// Le tableau de bord en écoute seule.
    private func entendre(_ b: some Boitier) async throws -> Bool? {
        let fin = Date().addingTimeInterval(300)
        var l = LecteurEcoute(), tours = 0
        do { try await l.preparer(b) } catch ErreurELM.commandeInconnue { return await rienEntendu() }
        while enDirect, lecture == .ecoute, !Task.isCancelled {
            try await l.tourner(b) { await self.recevoir($0) }
            if let e = PointEnergie(tableau) { surEnergie(e) }
            tours += 1
            if l.muet { return await rienEntendu() }
            if silence { withAnimation(.snappy) { silence = false } }
            if tours % 13 == 0 {
                let allumee = try await lecteur12V(b)
                surVoiture(allumee)
                if !allumee { return false }
            }
            if Date() > fin, vgate != nil { return true }
        }
        return nil
    }

    /// La voiture dort, ou ne diffuse rien sur sa prise. Une pause avant de réessayer.
    private func rienEntendu() async -> Bool {
        withAnimation(.snappy) { silence = true }
        for _ in 0..<13 where enDirect && lecture == .ecoute && !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
        return false
    }

    private func guetter(_ b: some Boitier) async throws -> Bool? {
        let fin = Date().addingTimeInterval(600)
        var l = LecteurEcoute(), tours = 0
        try await l.preparer(b)
        while enSuivi, !enDirect, copie == nil, lecture == .ecoute, !Task.isCancelled {
            try await l.veiller(b) { await self.recevoir($0) }
            if let e = PointEnergie(tableau) { surEnergie(e) }
            tours += 1
            if l.chargeMuette { return false }
            if tours % 8 == 0 {
                let allumee = try await lecteur12V(b)
                surVoiture(allumee)
                if !allumee { return false }
            }
            if Date() > fin, vgate != nil { return true }
            try await Task.sleep(for: .seconds(5))
        }
        return nil
    }

    private func lecteur12V(_ b: some Boitier) async throws -> Bool { try await Lecteur().tension(b).valeur > magasin.seuils.enCharge }

    private func recevoir(_ l: LecteurDirect.Lecture) { tableau.recevoir(l) }
    /// La 12 V s'affiche dès qu'elle est connue, sans attendre le reste.
    private func recevoirTension(_ m: Mesure) {
        guard !Task.isCancelled else { return }
        withAnimation(.snappy(duration: 0.35)) { magasin.ajouter([m], fini: false) }
        if m.valeur > magasin.seuils.enCharge, etat != .connecte { passer(.lecture) }
    }
    /// Le GPS donne la vitesse quand le boîtier se tait.
    func vitesseGPS(_ v: Double?) { tableau.recevoirGPS(v) }

    private func veiller(_ b: some Boitier, _ lecteur: Lecteur) async throws -> Bool? {
        let fin = Date().addingTimeInterval(600)
        var lectures = 0
        try await lecteur.preparerDirect(b)
        while enSuivi, !enDirect, copie == nil, lecture != .ecoute, !Task.isCancelled {
            surEnergie(PointEnergie(date: Date(), try await lecteur.lireDirect(b)))
            lectures += 1
            if lectures % 8 == 0 {
                let allumee = try await lecteur12V(b)
                surVoiture(allumee)
                if !allumee { return false }
            }
            if Date() > fin, vgate != nil { return true }
            try await Task.sleep(for: .seconds(2))
        }
        return nil
    }

    private func avancer(_ p: Double) { withAnimation(.snappy) { progression = p } }
}
