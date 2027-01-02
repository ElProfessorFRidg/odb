import Observation
import SwiftUI
import UIKit
import VoltaCoeur

/// Le lien avec le boîtier : recherche, relevés, direct. Décide quand lire et quand rendre la main.
@MainActor @Observable
final class Liaison {
    private let magasin: Magasin
    private let vgate: Vgate?

    private(set) var etat: EtatBoitier = .aucun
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

    var directOuvert = false { didSet { if directOuvert, !oldValue { lancer(manuel: true) } } }
    private var session: Task<Void, Never>?
    private var essai: Task<Void, Never>?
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
            nom = magasin.demo ? "IOS-Vlink" : connu?.nom
            etat = magasin.options.etat ?? (nom == nil ? .aucun : .connecte)
            if magasin.options.demo == .partielle { manquantes = [.sante, .temperature] }
            if etat == .lecture { progression = 0.6 }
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
        v.surConnexion = { [weak self] in self?.lancer(manuel: self?.essai != nil) }
        v.surDeconnexion = { [weak self] voulue in
            guard let self, self.session == nil, self.essai == nil, self.etat != .endormi, self.etat != .voitureMuette else { return }
            self.etat = voulue ? .attente : .horsDePortee
        }
        // Sans boîtier choisi, l'autorisation Bluetooth n'est pas encore demandée.
        if let b: BoitierConnu = magasin.base.lire("boitier") {
            nom = b.nom
            etat = .horsDePortee
            v.demarrer(b)
        }
    }

    var occupe: Bool { etat == .lecture || etat == .recherche }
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
        etat = .recherche
        vgate.demarrer(magasin.base.lire("boitier"))
        vgate.chercher()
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
        if etat == .recherche { etat = nom == nil ? .aucun : .horsDePortee }
    }

    func choisir(_ b: BoitierTrouve) {
        recherche?.cancel()
        recherche = nil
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
        guard !occupe else { return }
        guard nom != nil else { return }
        if session != nil { demande = true; return }
        guard let vgate else { lancer(manuel: true); return }
        if vgate.estConnecte { lancer(manuel: true) } else { essayer() }
    }

    /// Une demande de l'utilisateur ne reste pas sans réponse : après 13 secondes, on lui dit quoi faire.
    private func essayer() {
        guard let vgate else { return }
        if vgate.radio == .eteinte || vgate.radio == .refusee { radioChangee(vgate.radio); return }
        etat = .recherche
        essai?.cancel()
        essai = Task {
            vgate.attendreMaintenant()
            try? await Task.sleep(for: .seconds(13))
            guard !Task.isCancelled else { return }
            essai = nil
            if session == nil { withAnimation(.snappy) { etat = .endormi }; abandonner() }
        }
    }

    func premierPlan(_ actif: Bool) {
        guard premierPlan != actif else { return }
        premierPlan = actif
        guard let vgate, nom != nil else {
            if actif, directOuvert { lancer(manuel: false) }
            return
        }
        if actif {
            if session == nil { vgate.attendreMaintenant() }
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
        case .eteinte: etat = .bluetoothCoupe
        case .refusee: etat = .autorisationRefusee
        case .prete: if etat == .bluetoothCoupe || etat == .autorisationRefusee { etat = nom == nil ? .aucun : .horsDePortee }
        case .inconnue: break
        }
    }

    private func retenir() { if let b = vgate?.connu { try? magasin.base.ecrire("boitier", b) } }

    // MARK: Relevés

    private func lancer(manuel: Bool) {
        guard session == nil else { return }
        demande = manuel
        essai?.cancel()
        essai = nil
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
            abandonner()
            try? magasin.base.ecrire("journal", journal)
            if let r = vgate?.radio, r == .eteinte || r == .refusee { radioChangee(r) }
            // iOS ne doit pas suspendre l'app avant que la connexion suivante soit programmée.
            for _ in 0..<30 where vgate?.enLiberation == true { try? await Task.sleep(for: .milliseconds(100)) }
            finir()
        }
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
                withAnimation(.snappy) { etat = vgate.estConnecte ? .endormi : .horsDePortee }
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
        while !Task.isCancelled {
            // Après une coupure radio brève, le canal est à rouvrir. Sinon, ne fait rien.
            if let vgate { try? await vgate.connecter() }
            // Un relevé demandé à la main lit tout. Seul, l'app ne réveille pas une voiture éteinte.
            let complet: Bool? = demande ? true : nil
            demande = false
            progression = 0
            withAnimation(.snappy) { etat = .lecture }
            guard let r = try? await (lecture == .ecoute ? LecteurEcoute.relever(b, seuils: magasin.seuils, progression: { await self.avancer($0) })
                                      : lecteur.relever(b, complet: complet, seuils: magasin.seuils, progression: { await self.avancer($0) })),
                  let tension = r.mesures.first?.valeur else {
                guard !Task.isCancelled else { return }
                withAnimation(.snappy) { etat = vgate?.estConnecte == false ? .horsDePortee : .endormi }
                vgate?.liberer(reprise: enSuivi ? 60 : 15 * 60)
                return
            }
            guard !Task.isCancelled else { return }
            for e in r.echecs where e.erreur == .illisible { journal.noter("Valeur masquée, \(e.grandeur.rawValue) : \(e.brute)") }
            let partiel = complet == true || tension > magasin.seuils.enCharge
            withAnimation(.snappy) {
                manquantes = partiel && r.mesures.count > 1 ? r.echecs.map(\.grandeur) : []
                magasin.ajouter(r.mesures)
                etat = partiel && r.mesures.count == 1 ? .voitureMuette : .connecte
            }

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
            surVoiture(tension > magasin.seuils.enCharge && !branchee)
            // Voiture éteinte, le direct s'arrête : ses lectures garderaient la voiture éveillée.
            if enDirect || enSuivi, tension > magasin.seuils.enCharge, await suivreEnDirect(b, lecteur) { continue }
            guard vgate != nil else { return }
            switch Suite.apres(tension: tension, premierPlan: premierPlan, trajet: enSuivi, seuils: magasin.seuils) {
            case .relireDans(let s):
                let fin = Date().addingTimeInterval(s)
                while Date() < fin, premierPlan, !directOuvert, !enSuivi, !demande, vgate?.estConnecte == true { try? await Task.sleep(for: .seconds(1)) }
                guard !Task.isCancelled else { return }
                if vgate?.estConnecte != true { etat = .horsDePortee; return }
                if !premierPlan { vgate?.liberer(reprise: enSuivi ? 60 : 15 * 60); return }
            case .deconnecter(let reprise):
                if vgate?.estConnecte != true { etat = .horsDePortee }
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
