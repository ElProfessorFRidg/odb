import Foundation
import Observation

/// Ce dont la liaison a besoin : la base, les seuils, et où ranger ce qu'elle mesure.
@MainActor
public protocol DepotLiaison: AnyObject {
    var base: Base { get }
    var seuils: Seuils { get }
    /// La dernière mesure de la 12 V.
    var tension: Mesure? { get }
    /// Ce que l'étalonnage ajoute aux tensions du boîtier, en volts.
    var decalage: Double { get }
    /// `fini` est faux tant que le reste du relevé arrive.
    func ajouter(_ m: [Mesure], fini: Bool)
}

extension DepotLiaison { public var decalage: Double { 0 } }

/// Le boîtier, tant que rien ne s'y oppose. La condition est revue avant chaque commande : un autre mode de lecture, ou une voiture qui démarre, arrête tout de suite ce qui est en cours.
private struct Garde: Boitier {
    let lien: any LienBoitier
    let verifier: @MainActor @Sendable () throws -> Void
    var source: Source { lien.source }
    func connecter() async throws { try await lien.connecter() }
    @MainActor func envoyer(_ c: CommandeELM) async throws -> String { try verifier(); return try await lien.envoyer(c) }
    @MainActor func ecouter(_ t: Trame?, delai: TimeInterval) async throws -> String { try verifier(); return try await lien.ecouter(t, delai: delai) }
    func deconnecter() async { await lien.deconnecter() }
}

/// Le lien avec le boîtier : recherche, relevés, direct. Décide quand lire et quand rendre la main.
@MainActor @Observable
public final class Liaison {
    /// Le seul état du boîtier. Tous les écrans montrent celui-ci.
    public private(set) var etat: EtatBoitier = .aucun
    /// La liste des boîtiers se remplit. Chercher ne change rien au boîtier déjà relié.
    public private(set) var enRecherche = false
    public private(set) var trouves: [BoitierTrouve] = []
    public private(set) var nom: String?
    /// Un nouvel essai après un échec : la consigne reste en place et montre où il en est.
    public private(set) var reprend = false
    /// Données que le dernier relevé n'a pas pu lire.
    public private(set) var manquantes: [Grandeur] = []
    /// Les valeurs de l'écran « En direct », avec leur dernière minute.
    public private(set) var tableau = TableauDeBord()
    /// Ce qui vient d'être lu. L'écran le reprend dix fois par seconde au plus : tout redessiner à chaque valeur ralentirait la lecture.
    @ObservationIgnored private var vif = TableauDeBord()
    @ObservationIgnored private var affiche = (date: Date.distantPast, bientot: false)
    public private(set) var journal = Journal()
    /// Comment lire la voiture. Absent tant que le choix n'a pas été fait : rien ne lui est demandé.
    public private(set) var choixLecture: ModeLecture?
    /// Pourquoi l'écoute seule ne donne rien.
    public private(set) var silence: Silence?
    public enum Silence: Sendable, Equatable { case voiture, boitier }
    public let demo: Bool

    /// Le relevé complet en cours, et ceux qui sont gardés.
    public private(set) var copie: (moment: ReleveComplet.Moment, part: Double)?
    public private(set) var releves: [ReleveComplet.Fiche] = []
    /// Pourquoi le dernier relevé complet n'a rien donné.
    public private(set) var echec: Echec?
    public enum Echec: Sendable, Equatable { case horsDePortee, boitierMuet, voitureMuette, perdu, mouvement }

    /// Pour le carnet de trajets : la voiture est-elle allumée, et ce que dit la grosse batterie en roulant.
    public var surVoiture: (Bool) -> Void = { _ in }
    public var surEnergie: (PointEnergie) -> Void = { _ in }
    /// Un relevé vient de finir.
    public var surReleve: () -> Void = {}

    @ObservationIgnored private let depot: any DepotLiaison
    @ObservationIgnored private let lien: any LienBoitier
    @ObservationIgnored private let animer: @MainActor (() -> Void) -> Void
    /// Demande à iOS quelques secondes de plus, et rend de quoi les libérer.
    @ObservationIgnored private let prolonger: @MainActor () -> @MainActor () -> Void
    /// Plus petit que 1, le temps passe plus vite : pour les tests.
    @ObservationIgnored private let echelle: Double

    private var progression = 0.0
    private var pret: Pret?
    private struct Pret { let faire: (any Boitier) async -> Void; let fin: CheckedContinuation<Issue, Never> }
    /// Le dernier essai demandé à la main n'a pas trouvé le boîtier.
    private var insiste = false
    /// Tableau de bord ouvert, voiture éteinte.
    private var attendContact = false
    /// Ce que la dernière lecture de la 12 V a dit de la voiture, même sans être gardée.
    private var vue: (date: Date, allumee: Bool)?

    /// Un trajet est en cours ou se vérifie : le boîtier est lu même en arrière-plan.
    @ObservationIgnored private var enSuivi = false
    @ObservationIgnored private var session: Task<Void, Never>?
    @ObservationIgnored private var essai: Task<Void, Never>?
    /// L'essai en cours doit finir par un relevé complet.
    @ObservationIgnored private var essaiComplet = false
    @ObservationIgnored private var recherche: Task<Void, Never>?
    @ObservationIgnored private var premierPlan = false
    /// Un relevé demandé à la main pendant une session.
    @ObservationIgnored private var demande = false
    /// Cette demande a déjà été reprise après une coupure. Une fois suffit.
    @ObservationIgnored private var redemande = false
    /// Le mode de lecture a changé : la suite se lit avec le nouveau, sans attendre.
    @ObservationIgnored private var relire = false

    public var directOuvert = false {
        didSet {
            if directOuvert, !oldValue { ouvrirDirect() }
            if !directOuvert { attendContact = false }
        }
    }

    /// `etat` et `manquantes` imposent ce que montre la démo.
    public init(_ depot: any DepotLiaison, _ lien: any LienBoitier, demo: Bool = false, etat impose: EtatBoitier? = nil, manquantes: [Grandeur] = [], echelle: Double = 1,
                animer: @escaping @MainActor (() -> Void) -> Void = { $0() }, prolonger: @escaping @MainActor () -> @MainActor () -> Void = { {} }) {
        (self.depot, self.lien, self.demo, self.echelle, self.animer, self.prolonger) = (depot, lien, demo, echelle, animer, prolonger)
        journal = depot.base.lire("journal") ?? Journal()
        releves = depot.base.fichesReleves
        choixLecture = depot.base.lire("lecture")
        lien.noter = { [weak self] in self?.journal.noter($0) }
        lien.surRadio = { [weak self] in self?.radioChangee($0) }
        lien.surTrouve = { [weak self] b in
            guard let self else { return }
            self.animer { self.trouves = (self.trouves.filter { $0.id != b.id } + [b]).sorted { $0.signal > $1.signal } }
        }
        lien.surConnexion = { [weak self] in self?.lancer(manuel: self?.essaiComplet == true) }
        lien.surDeconnexion = { [weak self] voulue in
            guard let self, self.session == nil, self.essai == nil, self.nom != nil, self.etat != .endormi, self.etat != .voitureMuette else { return }
            self.passer(voulue ? .attente : .horsDePortee)
        }
        if demo {
            nom = impose == .aucun ? nil : "IOS-Vlink"
            etat = impose ?? .connecte
            insiste = etat == .horsDePortee
            reprend = etat == .connexion
            if etat == .lecture { progression = 0.6 }
            self.manquantes = manquantes
        } else if let b: BoitierConnu = depot.base.lire("boitier") {
            // Sans boîtier choisi, l'autorisation Bluetooth n'est pas encore demandée.
            nom = b.nom
            etat = .connexion
            lien.demarrer(b)
        }
    }

    // MARK: Ce que montrent les écrans

    /// La démo montre tout.
    public var lecture: ModeLecture { choixLecture ?? (demo ? .freins : .traction) }
    public var occupe: Bool { etat == .lecture || etat == .recherche || etat == .connexion }
    /// L'avancement de la lecture. Absent quand sa durée ne se devine pas : connexion, script du labo.
    public var part: Double? { etat != .lecture || pret != nil ? nil : copie?.part ?? progression }

    /// La voiture était allumée à la dernière mesure, il y a moins de 3 minutes.
    public var voitureAllumee: Bool {
        var v = vue
        if let m = depot.tension, m.date >= v?.date ?? .distantPast { v = (m.date, m.valeur > depot.seuils.enCharge) }
        return v.map { $0.allumee && Date().timeIntervalSince($0.date) < 180 } ?? false
    }

    /// Ce qui attend un geste. Rien quand tout avance seul.
    public enum Blocage: Sendable, Equatable { case aucunBoitier, modeLecture, contact, boitierMuet, voitureEndormie, horsDePortee, bluetoothCoupe, bluetoothRefuse }
    public var blocage: Blocage? {
        switch etat {
        case .aucun: .aucunBoitier
        case .bluetoothCoupe: .bluetoothCoupe
        case .autorisationRefusee: .bluetoothRefuse
        case _ where choixLecture == nil && !demo && nom != nil: .modeLecture
        case .endormi: .boitierMuet
        case .voitureMuette: .voitureEndormie
        case .horsDePortee where insiste: .horsDePortee
        case .connecte where attendContact, .attente where directOuvert: .contact
        default: nil
        }
    }

    /// Ce qui interdit maintenant un relevé complet ou un script.
    public enum Empechement: Sendable, Equatable { case aucunBoitier, modeLecture, ecouteSeule, mouvement }
    public func empechement(ecoutePermise: Bool = false) -> Empechement? {
        if nom == nil { return .aucunBoitier }
        if choixLecture == nil, !demo { return .modeLecture }
        if lecture == .ecoute, !ecoutePermise { return .ecouteSeule }
        return roule ? .mouvement : nil
    }
    /// Au-dessus de 3 km/h : à l'arrêt, le GPS tremble un peu. Sans GPS ni tableau de bord, la vitesse du dernier relevé vaut jusqu'au suivant.
    private var roule: Bool {
        let gps = tableau.vitesseGPS.flatMap { -$0.date.timeIntervalSinceNow <= 5 ? $0.valeur : nil }
        let boitier = tableau.lue(.vitesse, age: gps != nil || !voitureAllumee ? 5 : 75)
        return max(gps ?? 0, boitier ?? 0) > 3
    }

    private func passer(_ e: EtatBoitier) {
        guard etat != e || reprend && !occupe else { return }
        // Une relecture automatique ne change pas l'état : seul un changement réel se voit.
        animer {
            etat = e
            if !occupe { reprend = false }
            if e != .horsDePortee { insiste = false }
        }
    }

    // MARK: Boîtier

    public func chercher() {
        trouves = []
        enRecherche = true
        if nom == nil { passer(.recherche) }
        lien.demarrer(depot.base.lire("boitier"))
        lien.chercher()
        if radioCoupee { radioChangee(lien.radio) }
        recherche?.cancel()
        recherche = Task {
            try? await pause(21)
            if !Task.isCancelled { arreterRecherche() }
        }
    }

    public func arreterRecherche() {
        recherche?.cancel()
        recherche = nil
        lien.arreterRecherche()
        enRecherche = false
        if etat == .recherche { passer(.aucun) }
    }

    public func choisir(_ b: BoitierTrouve) {
        recherche?.cancel()
        (recherche, enRecherche, redemande) = (nil, false, false)
        session?.cancel()
        animer { (nom, manquantes) = (b.nom, []) }
        lien.choisir(b)
        retenir()
        essayer(manuel: true)
    }

    public func oublier() {
        session?.cancel()
        essai?.cancel()
        essai = nil
        lien.oublier()
        try? depot.base.ecrire("boitier", BoitierConnu?.none)
        animer { (nom, copie, echec, reprend, insiste, demande, attendContact) = (nil, nil, nil, false, false, false, false) }
        passer(.aucun)
        rendre(.horsDePortee)
    }

    /// En roulant, l'app peut devenir plus discrète, jamais l'inverse.
    public func permis(_ m: ModeLecture) -> Bool { !roule || m <= choixLecture ?? (demo ? .freins : .ecoute) }

    public func lire(_ m: ModeLecture) {
        guard permis(m), m != choixLecture else { return }
        animer {
            (choixLecture, silence) = (m, nil)
            vif.recommencer()
            afficher()
            // Un relevé complet n'existe pas en écoute seule.
            if m == .ecoute { copie = nil }
        }
        relire = session != nil
        try? depot.base.ecrire("lecture", m)
    }

    private func retenir() { if let b = lien.connu { try? depot.base.ecrire("boitier", b) } }

    // MARK: Demandes

    /// Le bouton « relever ».
    public func relever() {
        guard nom != nil, etat != .lecture, etat != .recherche else { return }
        reprend = reprend || etat.bloque || insiste
        redemande = false
        if session != nil {
            demande = true
            progression = 0
            // Pendant la connexion, la lecture suit d'elle-même.
            if !enDirect, etat != .connexion { passer(.lecture) }
        } else if relie { lancer(manuel: true) } else { essayer(manuel: true) }
    }

    /// Le tableau de bord s'ouvre : le boîtier en veille est rappelé tout de suite.
    private func ouvrirDirect() {
        guard session == nil, nom != nil else { return }
        if relie { lancer(manuel: false) } else { essayer(manuel: true, complet: false) }
    }

    /// Une demande ne reste jamais sans réponse : après 8 secondes, l'écran dit où ça en est.
    private func essayer(manuel: Bool, complet: Bool? = nil) {
        if radioCoupee {
            reprend = false
            radioChangee(lien.radio)
            abandonner(.horsDePortee)
            return
        }
        progression = 0
        passer(.connexion)
        essai?.cancel()
        essaiComplet = complet ?? manuel
        essai = Task {
            lien.attendreMaintenant()
            try? await pause(8)
            guard !Task.isCancelled else { return }
            (essai, essaiComplet) = (nil, false)
            guard session == nil else { return }
            // iOS continue de l'attendre : il se reliera seul en approchant.
            if etat == .connexion { passer(.horsDePortee); insiste = manuel }
            abandonner(.horsDePortee)
        }
    }

    public func premierPlan(_ actif: Bool) {
        guard premierPlan != actif else { return }
        premierPlan = actif
        guard nom != nil else { return }
        if demo {
            if actif, directOuvert, session == nil { lancer(manuel: false) }
        } else if actif {
            if session == nil { essayer(manuel: false) }
        } else {
            try? depot.base.ecrire("journal", journal)
        }
    }

    /// Sans boîtier, ou s'il ne répond pas, le trajet continue sans lui.
    public func suivre(_ oui: Bool) {
        enSuivi = oui && !demo
        if enSuivi, nom != nil, session == nil { lien.attendreMaintenant() }
    }

    /// Le GPS donne la vitesse quand le boîtier se tait.
    public func vitesseGPS(_ v: Double?) { vif.recevoirGPS(v); afficher() }

    // MARK: Relevés complets

    /// À l'arrêt seulement : plusieurs centaines de questions d'affilée n'ont rien à faire sur une voiture qui roule.
    public func copier(_ m: ReleveComplet.Moment) {
        guard copie == nil, pret == nil, empechement() == nil else { return }
        animer { (copie, echec) = ((moment: m, part: 0), nil) }
        occuper()
    }

    public func releve(_ id: UUID) -> ReleveComplet? { depot.base.releve(id) }
    public func supprimerReleve(_ id: UUID) {
        try? depot.base.supprimerReleve(id)
        releves = depot.base.fichesReleves
    }

    // MARK: Labo

    public enum Issue: Sendable, Equatable { case fait, horsDePortee, boitierMuet, mouvement, occupe }

    /// Prête le boîtier au labo jusqu'à la fin du script.
    public func preter(_ faire: @escaping (any Boitier) async -> Void) async -> Issue {
        guard empechement(ecoutePermise: true) != .mouvement else { return .mouvement }
        guard pret == nil, copie == nil, empechement(ecoutePermise: true) == nil else { return .occupe }
        return await withCheckedContinuation { k in
            pret = Pret(faire: faire, fin: k)
            occuper()
        }
    }

    /// Le script n'a pas encore commencé, et n'est plus attendu.
    public func reprendre() { rendre(.occupe) }

    private func rendre(_ i: Issue) {
        let p = pret
        pret = nil
        p?.fin.resume(returning: i)
    }

    /// Une session ouverte s'en occupe à son prochain tour. Sinon, le boîtier est appelé.
    private func occuper() {
        redemande = false
        if session != nil { passer(.lecture) } else { relever() }
    }

    /// Le boîtier n'est pas venu, ou a été perdu : rien n'est gardé à moitié.
    private func abandonner(_ e: Echec) {
        if copie != nil { animer { (copie, echec) = (nil, e) } }
        rendre(e == .boitierMuet ? .boitierMuet : .horsDePortee)
    }

    private func photographier(_ m: ReleveComplet.Moment, _ mode: ModeLecture) async {
        var e: Echec?
        await lien.mimer(m)
        do {
            let r = try await Lecteur(profil: mode.profil).releverTout(garde(mode, arret: true), m, progression: { await self.avancerCopie($0) })
            if r.lues == 0 { e = .voitureMuette } else { try depot.base.garder(r) }
        } catch RefusLabo.modeChange { return avancerCopie(0) } catch RefusLabo.roule { e = .mouvement } catch { e = .perdu }
        guard copie != nil else { return }
        animer { (copie, echec, releves) = (nil, e, depot.base.fichesReleves) }
    }

    private func avancerCopie(_ p: Double) { copie?.part = p }

    // MARK: Session

    private func pause(_ s: Double) async throws { try await Task.sleep(for: .seconds(s * echelle)) }
    /// S'arrête plus tôt si quelqu'un demande quelque chose.
    private func patienter(_ s: Double, tant condition: () -> Bool = { true }) async {
        let fin = Date().addingTimeInterval(s * echelle)
        while Date() < fin, !interrompu, condition(), lien.estConnecte, !Task.isCancelled { try? await pause(0.5) }
    }
    private var sollicite: Bool { demande || copie != nil || pret != nil }
    private var interrompu: Bool { sollicite || relire }
    private var enDirect: Bool { directOuvert && premierPlan }
    /// Un boîtier qui se libère ne répondra plus : il faut le rappeler.
    private var relie: Bool { lien.estConnecte && !lien.enLiberation }
    /// `nil` tant que le choix n'est pas fait.
    private var mode: ModeLecture? { choixLecture != nil || demo ? lecture : nil }
    /// À partir de cette tension lue par le boîtier, la voiture est allumée, ou en charge.
    private var seuilAllumee: Double { depot.seuils.enCharge - depot.decalage }

    private func garde(_ m: ModeLecture?, arret: Bool = false) -> Garde {
        Garde(lien: lien) { [weak self] in
            guard let self, self.mode == m else { throw RefusLabo.modeChange }
            if arret, self.roule { throw RefusLabo.roule }
        }
    }
    private var radioCoupee: Bool { lien.radio == .eteinte || lien.radio == .refusee }

    private func radioChangee(_ r: RadioBoitier) {
        switch r {
        case .eteinte: passer(.bluetoothCoupe)
        case .refusee: passer(.autorisationRefusee)
        case .prete:
            guard etat == .bluetoothCoupe || etat == .autorisationRefusee else { break }
            if nom == nil { passer(enRecherche ? .recherche : .aucun) } else if premierPlan, session == nil { essayer(manuel: false) } else { passer(.horsDePortee) }
        case .inconnue: break
        }
    }

    private func lancer(manuel: Bool) {
        guard session == nil, nom != nil else { return }
        demande = manuel
        essai?.cancel()
        (essai, essaiComplet) = (nil, false)
        // Une demande faite pendant que le boîtier est déjà relié passe droit à la lecture.
        if etat != .connecte, etat != .lecture { passer(.connexion) }
        let finir = prolonger()
        session = Task {
            await conduire()
            session = nil
            cloturer()
            try? depot.base.ecrire("journal", journal)
            // iOS ne doit pas suspendre l'app avant que la connexion suivante soit programmée.
            for _ in 0..<30 where lien.enLiberation { try? await pause(0.1) }
            finir()
        }
    }

    /// Aucun état ne reste en suspens après une session.
    private func cloturer() {
        guard nom != nil else { return }
        // Un autre boîtier a été choisi pendant que celui-ci se libérait.
        if essai != nil { if relie { lancer(manuel: essaiComplet) }; return }
        // Un appui pendant que le boîtier se libérait.
        if demande { demande = false; essayer(manuel: true); return }
        if etat == .lecture || etat == .connexion { passer(.horsDePortee) }
        abandonner(etat == .endormi ? .boitierMuet : .perdu)
        if radioCoupee { radioChangee(lien.radio) }
    }

    private func conduire() async {
        do {
            lien.rouler(directOuvert)
            try await lien.connecter()
            retenir()
            await boucle()
        } catch {
            // Boîtier oublié ou changé pendant la connexion.
            guard !Task.isCancelled else { return }
            lacher()
        }
    }

    /// Relié mais muet, ou perdu.
    private func lacher() {
        let voulu = demande || reprend || sollicite
        // Le lien est tombé pendant l'appui : la demande repart avec la connexion suivante.
        if sollicite, !lien.estConnecte, !redemande, !radioCoupee, !Task.isCancelled { (demande, redemande) = (true, true); return }
        demande = false
        passer(lien.estConnecte ? .endormi : .horsDePortee)
        if etat == .horsDePortee { insiste = voulu }
        lien.liberer(reprise: rappel)
    }

    /// En trajet, le boîtier est retrouvé dès la minute suivante.
    private var rappel: TimeInterval { enSuivi ? 60 : 15 * 60 }

    private func boucle() async {
        let lecteur = Lecteur()
        // `chaud` : le boîtier sort d'un relevé ordinaire, ses réglages tiennent encore. `vite` : le tableau de bord attend. `sourd` : il refuse l'écoute, inutile d'insister.
        var chaud = false, vite = true, essais = 0, sourd = false, dernier: ModeLecture?
        while !Task.isCancelled {
            // Après une coupure radio brève, le canal est à rouvrir. Sinon, ne fait rien.
            try? await lien.connecter()
            // Le mode vaut pour tout le tour. Un autre choix l'arrête, et le suivant repart d'un boîtier remis à zéro.
            let mode = mode, boitier = garde(mode)
            if mode != dernier { (chaud, sourd, dernier) = (false, false, mode) }
            relire = false
            // Un relevé demandé à la main lit tout. Seul, l'app ne réveille pas une voiture éteinte.
            // Un relevé complet ou un script attend : la tension suffit avant de lui laisser la place. Pareil pour le tableau de bord, voiture allumée.
            // Tant que le mode de lecture n'est pas choisi, rien n'est demandé à la voiture.
            let manuel = demande, attendu = pret != nil || copie != nil, rapide = vite && enDirect
            let complet: Bool? = attendu || mode == nil ? false : manuel ? true : nil
            if manuel || attendu { passer(.lecture) }
            (demande, vite) = (false, false)
            progression = 0
            let suite = complet != false && !rapide
            let avancer: @Sendable (Double) async -> Void = { await self.avancer($0) }, premiere: @Sendable (Mesure) async -> Void = { await self.recevoirTension($0, suite: suite) }
            var seuils = depot.seuils
            seuils.enCharge = seuilAllumee
            let r: Releve
            do {
                r = mode == .ecoute ? try await LecteurEcoute.relever(boitier, rapide: rapide || attendu || sourd, seuils: seuils, premiere: premiere, progression: avancer)
                    : try await lecteur.relever(boitier, complet: complet, rapide: rapide, chaud: chaud, seuils: seuils, premiere: premiere, progression: avancer)
            } catch RefusLabo.modeChange {
                demande = demande || manuel
                continue
            } catch {
                guard !Task.isCancelled else { return }
                demande = manuel
                lacher()
                return
            }
            guard !Task.isCancelled, let tension = r.mesures.first?.valeur else { return }
            for e in r.echecs where e.erreur == .illisible { journal.noter("Valeur masquée, \(e.grandeur.rawValue) : \(e.brute)") }
            let allumee = tension > seuils.enCharge, perdu = !lien.estConnecte || r.echecs.contains { $0.erreur == .deconnecte }
            voir(tension)
            if let v = r.vitesse { recevoir(.init(quoi: .vitesse, valeur: v)) }
            if r.sourd { sourd = true }
            if mode == .ecoute, sourd { animer { silence = .boitier } }
            // La voiture a été interrogée, au-delà du boîtier.
            let interrogee = !attendu && !perdu && !(rapide && allumee) && mode != nil && (complet == true || allumee)
            chaud = interrogee && mode != .ecoute && r.mesures.count > 1
            animer {
                if interrogee || !allumee, !attendu, !perdu { manquantes = interrogee && r.mesures.count > 1 ? r.echecs.map(\.grandeur) : [] }
                // La tension est déjà gardée.
                depot.ajouter(Array(r.mesures.dropFirst()), fini: mode != nil)
            }
            surReleve()
            if perdu {
                // Ce qui a été lu reste. Revenu tout de suite, le boîtier est relu.
                essais += 1
                demande = manuel || demande
                if lien.estConnecte, essais < 3 { continue }
                lacher()
                return
            }
            // Branchée, la 12 V monte aussi : ce n'est pas un départ.
            let branchee = r.mesures.contains { $0.grandeur == .cableBranche && $0.valeur > 0 }
            if interrogee || !allumee { surVoiture(allumee && !branchee) }

            if let p = pret {
                chaud = false
                await p.faire(garde(mode, arret: true))
                rendre(.fait)
                guard !Task.isCancelled else { return }
                if lien.estConnecte { passer(.connecte) }
                continue
            }
            if let m = copie?.moment, let mode {
                chaud = false
                await photographier(m, mode)
                guard !Task.isCancelled else { return }
                guard lien.estConnecte else { lacher(); return }
                if copie != nil { continue }
                passer(.connecte)
            } else {
                // En écoute, une voiture allumée peut ne rien diffuser : elle ne dort pas pour autant.
                passer(interrogee && r.mesures.count == 1 && !(allumee && mode == .ecoute) ? .voitureMuette : .connecte)
            }

            if enDirect, !allumee {
                let fin = await attendreContact(boitier)
                guard !Task.isCancelled else { return }
                switch fin {
                case .relire: vite = true; continue
                case .erreur: continue
                case .eteinte, .muette, .sourde, .personne: break
                }
            }
            // Avant le choix du mode, ou quand le boîtier refuse l'écoute, seule la tension se lit, de loin en loin.
            var suivable: Bool { mode != nil && !(mode == .ecoute && sourd) }
            // Voiture éteinte, le direct s'arrête : ses lectures garderaient la voiture éveillée.
            if let mode, suivable, allumee, enDirect || enSuivi {
                chaud = false
                let fin = await suivreEnDirect(lecteur, mode, boitier)
                guard !Task.isCancelled else { return }
                switch fin {
                case .relire: continue
                case .eteinte: vite = true; continue
                case .muette: await patienter(enDirect ? 5 : 21) { self.enDirect || self.enSuivi }; continue
                case .erreur:
                    guard lien.estConnecte else { passer(.horsDePortee); return }
                    await patienter(2)
                    continue
                case .sourde: sourd = true; animer { silence = .boitier }
                case .personne: break
                }
            }
            if demo { return }
            // Un appui pendant une relecture automatique.
            if interrompu { continue }
            switch Suite.apres(tension: tension, premierPlan: premierPlan, trajet: enSuivi, seuils: seuils) {
            case .relireDans(let s):
                let suivable = suivable
                await patienter(s) { suivable ? !self.enDirect && !self.enSuivi && self.premierPlan : self.premierPlan || self.enSuivi }
                guard !Task.isCancelled else { return }
                guard lien.estConnecte else { passer(.horsDePortee); return }
                if !premierPlan, !enSuivi, !sollicite { veille(rappel); return }
            case .deconnecter(let reprise):
                // Le temps de voir que le relevé a réussi.
                if etat == .connecte, premierPlan { await patienter(1.5) }
                guard !Task.isCancelled else { return }
                if interrompu || enDirect { continue }
                guard lien.estConnecte else { passer(.horsDePortee); return }
                veille(reprise)
                return
            }
        }
    }

    private func veille(_ reprise: TimeInterval) {
        if etat != .voitureMuette { passer(.attente) }
        lien.liberer(reprise: reprise)
    }

    private func voir(_ tension: Double) {
        let allumee = tension > seuilAllumee
        vue = (Date(), allumee)
        // Pour le trajet : ce qui n'a pas été lu voiture éteinte n'a rien coûté.
        if !allumee { surEnergie(PointEnergie(date: Date(), tension: tension)) }
    }
    private func avancer(_ p: Double) { animer { progression = p } }

    /// La 12 V s'affiche dès qu'elle est connue, sans attendre le reste.
    private func recevoirTension(_ m: Mesure, suite: Bool) {
        guard !Task.isCancelled else { return }
        animer { depot.ajouter([m], fini: false) }
        if suite, m.valeur > seuilAllumee, etat != .connecte { passer(.lecture) }
    }

    // MARK: Direct

    private enum Fin { case relire, eteinte, muette, sourde, erreur, personne }

    /// Tableau de bord ouvert, voiture éteinte : la 12 V suffit à voir le contact se mettre. Elle vient du boîtier, la voiture n'est pas dérangée.
    /// Dure autant que l'écran reste ouvert, mais plus calmement après 10 minutes.
    private func attendreContact(_ b: Garde) async -> Fin {
        animer { attendContact = true }
        defer { animer { attendContact = false } }
        let calme = Date().addingTimeInterval(600 * echelle)
        while enDirect {
            await patienter(Date() < calme ? 3 : 13) { self.enDirect }
            if interrompu { return .relire }
            guard !Task.isCancelled, let allumee = try? await lire12V(b) else { return .erreur }
            if allumee { return .relire }
        }
        return .personne
    }

    /// Écran ouvert, lit sans pause pour le tableau de bord. Sinon, pendant un trajet, une lecture toutes les 2 secondes suffit.
    private func suivreEnDirect(_ lecteur: Lecteur, _ mode: ModeLecture, _ b: Garde) async -> Fin {
        do {
            while !Task.isCancelled, enDirect || enSuivi {
                if interrompu { return .relire }
                if let fini = mode == .ecoute ? try await (enDirect ? entendre(b) : guetter(b)) : try await (enDirect ? montrer(lecteur, mode, b) : veiller(lecteur, b)) { return fini }
            }
            return .personne
        } catch RefusLabo.modeChange { return .relire } catch ErreurELM.commandeInconnue { return .sourde } catch { return .erreur }
    }

    private func montrer(_ lecteur: Lecteur, _ mode: ModeLecture, _ b: Garde) async throws -> Fin? {
        let fin = Date().addingTimeInterval(300 * echelle)
        var l = LecteurDirect(profil: mode.profil), tours = 0
        try await l.preparer(b)
        while enDirect, !interrompu, !Task.isCancelled {
            try await l.tourner(b) { await self.recevoir($0) }
            if let e = PointEnergie(vif) { surEnergie(e) }
            tours += 1
            if l.muet { return .muette }
            // Le boîtier redonne la 12 V sans interroger la voiture : dès qu'elle s'éteint, les lectures cessent, pour ne pas la garder éveillée.
            if tours % 13 == 0 {
                guard try await encoreAllumee(b, cable: { try await lecteur.branchee(b) }) else { return .eteinte }
                l.oublierCalculateur()
            }
            if Date() > fin, !demo { return .relire }
        }
        return nil
    }

    /// Le tableau de bord en écoute seule.
    private func entendre(_ b: Garde) async throws -> Fin? {
        let fin = Date().addingTimeInterval(300 * echelle)
        var l = LecteurEcoute(), tours = 0
        try await l.preparer(b)
        while enDirect, !interrompu, !Task.isCancelled {
            try await l.tourner(b) { await self.recevoir($0) }
            if let e = PointEnergie(vif) { surEnergie(e) }
            tours += 1
            if l.muet {
                // La voiture dort, ou ne diffuse rien sur sa prise. Une pause avant de réessayer.
                animer { silence = .voiture }
                await patienter(13) { self.enDirect }
                return .relire
            }
            if silence != nil { animer { silence = nil } }
            if tours % 13 == 0, try await !encoreAllumee(b, cable: { try await LecteurEcoute.branchee(b) }) { return .eteinte }
            if Date() > fin, !demo { return .relire }
        }
        return nil
    }

    private func guetter(_ b: Garde) async throws -> Fin? {
        let fin = Date().addingTimeInterval(600 * echelle)
        var l = LecteurEcoute(), tours = 0
        try await l.preparer(b)
        while enSuivi, !enDirect, !interrompu, !Task.isCancelled {
            try await l.veiller(b) { await self.recevoir($0) }
            if let e = PointEnergie(vif) { surEnergie(e) }
            tours += 1
            if l.chargeMuette { return .muette }
            if tours % 8 == 0, try await !encoreAllumee(b, cable: { try await LecteurEcoute.branchee(b) }) { return .eteinte }
            if Date() > fin { return .relire }
            await patienter(5) { self.enSuivi && !self.enDirect }
        }
        return nil
    }

    private func veiller(_ lecteur: Lecteur, _ b: Garde) async throws -> Fin? {
        let fin = Date().addingTimeInterval(600 * echelle)
        var lectures = 0
        try await lecteur.preparerDirect(b)
        while enSuivi, !enDirect, !interrompu, !Task.isCancelled {
            let e = PointEnergie(date: Date(), try await lecteur.lireDirect(b))
            lectures += 1
            if e.puissance != nil || e.charge != nil { surEnergie(e) } else if try await !lire12V(b) { surVoiture(false); return .eteinte }
            if lectures % 8 == 0 {
                guard try await encoreAllumee(b, cable: { try await lecteur.branchee(b) }) else { return .eteinte }
                try await lecteur.reprendreDirect(b)
            }
            if Date() > fin { return .relire }
            await patienter(2) { self.enSuivi && !self.enDirect }
        }
        return nil
    }

    private func lire12V(_ b: Garde) async throws -> Bool {
        let v = try await Lecteur().tension(b).valeur
        voir(v)
        return v > seuilAllumee
    }

    /// Branchée, la 12 V monte aussi : le câble dit si c'est une recharge.
    private func encoreAllumee(_ b: Garde, cable: () async throws -> Bool?) async throws -> Bool {
        guard try await lire12V(b) else { surVoiture(false); return false }
        surVoiture(try await cable() != true)
        return true
    }

    private func recevoir(_ l: LecteurDirect.Lecture) {
        vif.recevoir(l)
        // La vitesse décide de ce qui est permis : elle n'attend pas.
        if l.quoi == .vitesse || -affiche.date.timeIntervalSinceNow >= 0.1 * echelle { return afficher() }
        guard !affiche.bientot else { return }
        affiche.bientot = true
        Task { try? await pause(0.1); if affiche.bientot { afficher() } }
    }

    private func afficher() { (tableau, affiche) = (vif, (Date(), false)) }
}
