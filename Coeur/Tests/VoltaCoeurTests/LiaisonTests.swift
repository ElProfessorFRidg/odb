import Foundation
import Testing
@testable import VoltaCoeur

@MainActor private final class Carton: DepotLiaison {
    let base = try! Base()
    var seuils = Seuils()
    var mesures: [Mesure] = []
    var tension: Mesure? { mesures.last { $0.grandeur == .tension12V } }
    func ajouter(_ m: [Mesure], fini: Bool) { mesures += m }
    func compter(_ g: Grandeur) -> Int { mesures.count { $0.grandeur == g } }
}

/// La liaison entière avec un boîtier simulé, cent fois plus vite que la réalité.
@MainActor @Suite(.serialized) struct LiaisonTests {
    private let depot = Carton()
    private let vue = UUID()

    /// Le boîtier est déjà connu et le mode de lecture choisi.
    private func monter(_ s: Simulateur.Scenario = .normal, mode: ModeLecture? = .traction, radio: RadioBoitier = .prete, regler: (FauxLien) -> Void = { _ in }) -> (Liaison, FauxLien) {
        try? depot.base.ecrire("boitier", BoitierConnu(id: vue, nom: "Essai"))
        if let mode { try? depot.base.ecrire("lecture", mode) }
        let f = FauxLien(s, radio: radio, echelle: 0.01)
        regler(f)
        return (Liaison(depot, f, echelle: 0.01), f)
    }

    private func jusqua(_ s: Double = 6, _ c: () -> Bool) async -> Bool {
        let fin = Date().addingTimeInterval(s)
        while Date() < fin { if c() { return true }; try? await Task.sleep(for: .milliseconds(2)) }
        return c()
    }
    private func questions(_ f: FauxLien) -> Int { f.recues.count { $0.hasPrefix("22") } }

    // MARK: Premier branchement

    /// Avant le choix du mode, seule la tension du boîtier est lue. La voiture n'est pas interrogée.
    @Test func rienNEstDemandeAvantLeChoix() async {
        let f = FauxLien(.silencieuse, echelle: 0.01), l = Liaison(depot, f, echelle: 0.01)
        #expect(l.etat == .aucun && l.blocage == .aucunBoitier)
        l.premierPlan(true)
        l.chercher()
        #expect(l.etat == .recherche)
        #expect(await jusqua { !l.trouves.isEmpty })
        l.choisir(l.trouves[0])
        #expect(await jusqua { l.etat == .connecte })
        l.relever()
        l.suivre(true)
        l.directOuvert = true
        #expect(await jusqua { l.etat == .connecte && depot.compter(.tension12V) > 2 })
        // Voiture allumée, tableau de bord ouvert et trajet en cours : toujours rien, et pas de lecture en boucle non plus.
        let n = f.recues.count
        try? await Task.sleep(for: .milliseconds(100))
        #expect(f.recues.count - n < 12, "\(f.recues.count - n) commandes en 10 secondes simulées")
        #expect(l.blocage == .modeLecture && l.empechement() == .modeLecture)
        #expect(f.recues.allSatisfy { ["ATRV", "ATZ", "ATI"].contains($0) }, "\(Set(f.recues))")
        #expect(depot.mesures.allSatisfy { $0.grandeur == .tension12V })
        l.suivre(false)
        l.directOuvert = false
        l.lire(.traction)
        #expect(l.blocage == nil)
        l.relever()
        #expect(await jusqua { depot.compter(.charge) > 0 })
        #expect(depot.base.lire("boitier", BoitierConnu.self)?.nom == "IOS-Vlink")
    }

    @Test func voitureEteinteLeBoitierSeRepose() async {
        let (l, f) = monter()
        #expect(l.etat == .connexion)
        l.premierPlan(true)
        #expect(await jusqua { l.etat == .connecte })
        #expect(await jusqua { l.etat == .attente && !f.estConnecte })
        #expect(l.blocage == nil && questions(f) == 0)
        // Un quart d'heure plus tard, une autre mesure.
        #expect(await jusqua(15) { depot.compter(.tension12V) == 2 })
    }

    @Test func unAppuiLitToutEtRevient() async {
        let (l, _) = monter()
        l.premierPlan(true)
        _ = await jusqua { l.etat == .attente }
        l.relever()
        #expect(l.etat == .connexion && l.part == nil)
        #expect(await jusqua { l.etat == .lecture })
        #expect(l.part != nil)
        #expect(await jusqua { depot.compter(.charge) == 1 })
        #expect(await jusqua { l.etat == .attente })
        #expect(l.manquantes.isEmpty)
    }

    // MARK: Pendant un trajet

    /// « Faire un relevé » en roulant passe entre deux lectures du trajet, au lieu de rester sur « Lecture ».
    @Test(arguments: [ModeLecture.traction, .ecoute]) func releveManuelPendantUnTrajet(_ m: ModeLecture) async {
        let (l, _) = monter(.conduite, mode: m)
        var energies = 0
        l.surEnergie = { _ in energies += 1 }
        l.premierPlan(true)
        l.suivre(true)
        #expect(await jusqua { energies > 3 })
        let avant = depot.compter(.charge)
        l.relever()
        #expect(l.etat == .lecture)
        #expect(await jusqua(3) { l.etat == .connecte && depot.compter(.charge) > avant })
        let e = energies
        #expect(await jusqua { energies > e + 3 }, "Le trajet n'est plus suivi")
    }

    @Test func releveCompletPendantUneVerification() async {
        let (l, _) = monter(.silencieuse)
        l.premierPlan(true)
        l.suivre(true)
        #expect(await jusqua { l.etat == .connecte })
        l.copier(.prete)
        #expect(l.copie != nil && l.etat == .lecture)
        #expect(await jusqua(12) { l.copie == nil })
        #expect(l.releves.count == 1 && l.echec == nil)
        #expect(await jusqua { l.etat == .connecte })
    }

    @Test func releveCompletRefuseEnRoulant() async {
        let (l, f) = monter(.silencieuse)
        l.premierPlan(true)
        _ = await jusqua { l.etat == .connecte }
        l.vitesseGPS(14)
        #expect(l.empechement() == .mouvement)
        l.copier(.prete)
        #expect(l.copie == nil)
        #expect(await l.preter { _ in } == .mouvement)
        // La voiture part pendant la copie : elle s'arrête, et rien n'est gardé à moitié.
        l.vitesseGPS(0)
        l.copier(.prete)
        #expect(await jusqua { l.copie?.part ?? 0 > 0.1 })
        l.vitesseGPS(14)
        #expect(await jusqua { l.copie == nil })
        #expect(l.echec == .mouvement && l.releves.isEmpty)
        // Sans GPS, la voiture le dit elle-même.
        f.scenario = .conduite
        l.vitesseGPS(0)
        l.copier(.frein)
        #expect(await jusqua(12) { l.copie == nil })
        #expect(l.echec == .mouvement && l.releves.isEmpty)
    }

    /// En roulant, on peut couper les questions, pas en ajouter.
    @Test func enRoulantLaLectureNePeutQueSeFaireDiscrete() {
        let (l, _) = monter(mode: .traction)
        l.vitesseGPS(14)
        l.lire(.freins)
        #expect(l.lecture == .traction && !l.permis(.freins))
        l.lire(.ecoute)
        #expect(l.lecture == .ecoute)
        l.lire(.traction)
        #expect(l.lecture == .ecoute)
        l.vitesseGPS(0)
        l.lire(.freins)
        #expect(l.lecture == .freins)
        // Premier choix fait en roulant : l'écoute, rien d'autre.
        try? depot.base.ecrire("lecture", ModeLecture?.none)
        let (neuve, _) = monter(mode: nil)
        neuve.vitesseGPS(14)
        #expect(ModeLecture.allCases.filter(neuve.permis) == [.ecoute])
    }

    /// Le boîtier confirme que la voiture roule : elle reste « allumée » bien après le dernier relevé gardé.
    @Test func voitureAllumeeTantQueLeTrajetDure() async {
        let (l, _) = monter(.conduite)
        depot.mesures = [Mesure(date: Date().addingTimeInterval(-600), source: .vgate, grandeur: .tension12V, brute: "", valeur: 14.4)]
        #expect(!l.voitureAllumee)
        l.suivre(true)
        #expect(await jusqua { l.voitureAllumee })
    }

    // MARK: Ce qui échoue

    @Test func horsDePortee() async {
        let (l, f) = monter { $0.aPortee = false }
        l.premierPlan(true)
        // Loin de la voiture, c'est normal : rien à faire, rien à dire.
        #expect(await jusqua { l.etat == .horsDePortee })
        #expect(l.blocage == nil)
        // Demandé à la main, l'échec se dit, et le nouvel essai garde sa place.
        l.relever()
        #expect(!l.reprend)
        #expect(await jusqua { l.etat == .horsDePortee })
        #expect(l.blocage == .horsDePortee)
        l.relever()
        #expect(l.etat == .connexion && l.reprend)
        f.aPortee = true
        #expect(await jusqua { depot.compter(.charge) == 1 })
        #expect(!l.reprend && l.blocage == nil)
    }

    @Test func boitierMuet() async {
        let (l, f) = monter { $0.muet = true }
        l.premierPlan(true)
        #expect(await jusqua { l.etat == .endormi })
        #expect(l.blocage == .boitierMuet)
        f.muet = false
        l.relever()
        #expect(l.reprend)
        #expect(await jusqua { l.etat == .connecte })
        #expect(!l.reprend)
    }

    @Test func voitureEndormie() async {
        let (l, _) = monter(.sansReponse)
        l.premierPlan(true)
        _ = await jusqua { l.etat == .attente }
        l.relever()
        #expect(await jusqua { l.etat == .voitureMuette })
        #expect(l.blocage == .voitureEndormie)
        #expect(await jusqua { true })
        l.relever()
        #expect(l.reprend)
        #expect(await jusqua { l.etat == .voitureMuette && !l.reprend })
    }

    /// « Réessayer » avec le Bluetooth coupé ou refusé ne laisse pas une barre tourner sans fin.
    @Test(arguments: [(RadioBoitier.eteinte, Liaison.Blocage.bluetoothCoupe), (.refusee, .bluetoothRefuse)]) func radioIndisponible(_ r: RadioBoitier, _ b: Liaison.Blocage) async {
        let (l, f) = monter(radio: r)
        l.premierPlan(true)
        #expect(await jusqua { l.blocage == b })
        l.relever()
        #expect(l.blocage == b && !l.reprend && !l.occupe)
        l.copier(.prete)
        #expect(l.copie == nil)
        f.changer(.prete)
        #expect(await jusqua { l.etat == .connecte })
        f.changer(r)
        #expect(await jusqua { l.blocage == b })
    }

    /// Perdu au milieu d'un relevé : jamais « Connecté », ce qui a été lu reste, et le boîtier est retrouvé.
    @Test func perduPendantUnReleve() async {
        let (l, f) = monter()
        l.premierPlan(true)
        _ = await jusqua { l.etat == .attente }
        f.perteApres = f.recues.count + 25
        f.aPortee = true
        l.relever()
        _ = await jusqua { l.etat == .lecture }
        f.aPortee = false
        var etats: [EtatBoitier] = []
        #expect(await jusqua { if etats.last != l.etat { etats.append(l.etat) }; return l.etat == .horsDePortee })
        // Il est rappelé une fois avant de renoncer.
        #expect(etats == [.lecture, .connexion, .horsDePortee])
        #expect(l.blocage == .horsDePortee)
        let lues = depot.mesures.count
        #expect(lues > 2)
        f.aPortee = true
        #expect(await jusqua { l.etat == .connecte })
        #expect(depot.mesures.count > lues)
    }

    /// Le lien tombe pendant le relevé demandé, puis revient tout de suite : le relevé est repris, une seule fois.
    @Test func demandeReprisePuisAbandonnee() async {
        let (l, f) = monter()
        l.premierPlan(true)
        _ = await jusqua { l.etat == .attente }
        let avant = depot.compter(.kilometrage)
        f.perteApres = f.recues.count + 12
        l.relever()
        #expect(await jusqua { depot.compter(.kilometrage) > avant })
        #expect(await jusqua { l.etat == .attente })
        // Perdu chaque fois : deux essais, puis l'écran le dit.
        l.relever()
        let fin = Date().addingTimeInterval(4)
        var essais = 0
        while Date() < fin, l.blocage != .horsDePortee {
            if f.estConnecte, l.etat == .lecture { f.perdre(); essais += 1 }
            try? await Task.sleep(for: .milliseconds(1))
        }
        #expect(l.blocage == .horsDePortee && essais == 2, "\(essais) essais, \(l.etat)")
    }

    @Test func perduPendantUneCopieOuUnScript() async {
        let (l, f) = monter(.silencieuse)
        l.premierPlan(true)
        _ = await jusqua { l.etat == .connecte }
        l.copier(.prete)
        _ = await jusqua { l.copie?.part ?? 0 > 0.05 }
        f.aPortee = false
        f.perdre()
        #expect(await jusqua { l.copie == nil && l.etat == .horsDePortee })
        #expect(l.echec == .perdu && l.releves.isEmpty)
        // Hors de portée, un script ne démarre pas, et le dit.
        #expect(await l.preter { _ in Issue.record("Le script a démarré") } == .horsDePortee)
        l.copier(.prete)
        #expect(await jusqua { l.copie == nil })
        #expect(l.echec == .horsDePortee && l.blocage == .horsDePortee)
        // Relié mais muet : ce n'est pas la même panne.
        (f.aPortee, f.muet) = (true, true)
        #expect(await l.preter { _ in } == .boitierMuet)
    }

    // MARK: Labo

    @Test func leLaboEmprunteLeBoitier() async {
        let (l, _) = monter()
        l.premierPlan(true)
        _ = await jusqua { l.etat == .attente }
        var lu: Double?
        let i = await l.preter { b in
            #expect(l.etat == .lecture && l.part == nil)
            lu = try? await HoteLabo(b, .traction).lire("BMS D410")?.valeur
        }
        #expect(i == .fait && lu == 72)
        #expect(await jusqua { l.etat == .attente })
    }

    /// « Arrêter » avant que le boîtier soit venu.
    @Test func scriptAbandonneAvantDeCommencer() async {
        let (l, _) = monter { $0.delaiConnexion = 3 }
        l.premierPlan(true)
        Task { try? await Task.sleep(for: .milliseconds(10)); l.reprendre() }
        #expect(await l.preter { _ in Issue.record("Le script a démarré") } == .occupe)
        #expect(await jusqua { l.etat == .attente })
    }

    // MARK: Direct

    /// Ouvert avant le contact, le tableau de bord se remplit dès que la voiture démarre. En attendant, elle n'est pas dérangée.
    @Test func directOuvertAvantLeContact() async {
        let (l, f) = monter()
        l.premierPlan(true)
        l.directOuvert = true
        #expect(await jusqua { l.blocage == .contact })
        try? await Task.sleep(for: .milliseconds(200))
        #expect(l.etat == .connecte && f.estConnecte && questions(f) == 0)
        f.scenario = .conduite
        #expect(await jusqua { l.tableau.vitesse() != nil && l.tableau.puissance() != nil })
        #expect(l.blocage == nil)
        // Contact coupé : les questions cessent, le boîtier guette.
        f.scenario = .normal
        #expect(await jusqua { l.blocage == .contact })
        l.directOuvert = false
        #expect(await jusqua { l.etat == .attente })
        #expect(l.blocage == nil)
    }

    /// Dix minutes sans contact : le boîtier est rendu, et l'écran propose de reprendre.
    @Test func directOublieVoitureEteinte() async {
        let (l, f) = monter()
        l.premierPlan(true)
        l.directOuvert = true
        #expect(await jusqua(10) { l.etat == .attente && !f.estConnecte })
        #expect(l.blocage == .contact)
        f.scenario = .conduite
        l.relever()
        #expect(await jusqua { l.tableau.vitesse() != nil })
    }

    @Test func directHorsDePortee() async {
        let (l, f) = monter(.conduite) { $0.aPortee = false }
        l.premierPlan(true)
        _ = await jusqua { l.etat == .horsDePortee }
        l.directOuvert = true
        #expect(l.etat == .connexion)
        #expect(await jusqua { l.blocage == .horsDePortee })
        f.aPortee = true
        #expect(await jusqua { l.tableau.vitesse() != nil })
        f.perdre()
        #expect(await jusqua { l.etat != .connecte })
        let d = f.recues.count
        #expect(await jusqua { l.etat == .connecte && f.recues.count > d + 30 }, "Le direct ne reprend pas")
    }

    @Test func directEnEcouteSeuleSurUneVoitureSilencieuse() async {
        let (l, f) = monter(.silencieuse, mode: .ecoute)
        l.premierPlan(true)
        l.directOuvert = true
        #expect(await jusqua { l.silence })
        #expect(questions(f) == 0 && !f.recues.contains { $0.hasPrefix("ATSH") })
    }

    // MARK: Oublier et changer

    @Test func oublierArreteTout() async {
        let (l, f) = monter(.silencieuse)
        l.premierPlan(true)
        _ = await jusqua { l.etat == .connecte }
        l.copier(.prete)
        _ = await jusqua { l.copie?.part ?? 0 > 0.05 }
        l.oublier()
        try? await Task.sleep(for: .milliseconds(150))
        #expect(l.etat == .aucun && l.nom == nil && l.copie == nil && l.echec == nil && !f.estConnecte && l.releves.isEmpty)
        #expect(depot.base.lire("boitier", BoitierConnu.self) == nil)
        // Pendant la seconde où « Connecté » se voit.
        let (m, _) = monter()
        m.premierPlan(true)
        _ = await jusqua { m.etat == .connecte }
        m.oublier()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(m.etat == .aucun)
    }

    @Test func changerDeBoitierPendantUneLecture() async {
        let (l, _) = monter()
        l.premierPlan(true)
        _ = await jusqua { l.etat == .attente }
        l.relever()
        _ = await jusqua { l.etat == .lecture }
        l.choisir(BoitierTrouve(id: UUID(), nom: "Autre", signal: -40))
        #expect(l.nom == "Autre")
        let avant = depot.compter(.charge)
        #expect(await jusqua { depot.compter(.charge) > avant })
        #expect(await jusqua { l.etat == .attente })
    }

    // MARK: Au hasard

    /// Des centaines de gestes et de pannes dans le désordre. Une fois le calme revenu, rien ne tourne dans le vide.
    @Test(arguments: [1, 2, 3, 4, 5, 6, 152, 367]) func aucunEtatNeResteBloque(_ graine: UInt64) async {
        var g = Hasard(graine)
        let (l, f) = monter([.normal, .conduite, .silencieuse, .sansReponse].randomElement(using: &g)!, mode: [.traction, .freins, .ecoute, nil].randomElement(using: &g)!)
        var prets = 0, rendus = 0, trace: [String] = []
        l.premierPlan(true)
        for _ in 0..<60 {
            let a = Int.random(in: 0..<20, using: &g)
            trace.append("\(a)")
            switch a {
            case 0...3: l.relever()
            case 4: l.premierPlan(false)
            case 5...6: l.premierPlan(true)
            case 7: l.directOuvert = true
            case 8: l.directOuvert = false
            case 9: l.suivre(true)
            case 10: l.suivre(false)
            case 11: f.perdre()
            case 12: f.aPortee.toggle()
            case 13: f.changer(f.radio == .prete ? .eteinte : .prete)
            case 14: l.copier(.prete)
            case 15: prets += 1; Task { _ = await l.preter { _ in try? await Task.sleep(for: .milliseconds(3)) }; rendus += 1 }
            case 16: f.scenario = [.normal, .conduite, .silencieuse].randomElement(using: &g)!
            case 17: l.lire([.traction, .ecoute].randomElement(using: &g)!)
            case 18: if Bool.random(using: &g) { l.oublier() } else { l.reprendre() }
            default: l.choisir(BoitierTrouve(id: UUID(), nom: "Autre", signal: -40))
            }
            try? await Task.sleep(for: .milliseconds(Int.random(in: 0..<25, using: &g)))
        }
        l.directOuvert = false
        l.suivre(false)
        l.premierPlan(true)
        (f.aPortee, f.scenario) = (true, .normal)
        f.changer(.prete)
        #expect(await jusqua(8) { !l.occupe && l.copie == nil && rendus == prets && !l.reprend }, "Graine \(graine) : \(l.etat), reprend \(l.reprend), copie \(l.copie != nil), rendus \(rendus)/\(prets), \(trace.suffix(20).joined(separator: " "))")
        guard l.nom != nil else { #expect(l.etat == .aucun); return }
        l.lire(.traction)
        let n = depot.compter(.charge)
        l.relever()
        #expect(await jusqua(8) { depot.compter(.charge) > n && !l.occupe }, "Graine \(graine) : plus aucun relevé, \(l.etat)")
    }
}

private struct Hasard: RandomNumberGenerator {
    var x: UInt64
    init(_ g: UInt64) { x = g &* 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x }
}
