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
    /// Valeurs de l'écran « En direct », avec les dernières puissances pour la courbe.
    private(set) var direct: [Grandeur: Double] = [:]
    private(set) var puissances: [Double] = []
    private(set) var journal = Journal()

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
            if session == nil { withAnimation(.snappy) { etat = .endormi } }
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
                vgate.liberer(reprise: 15 * 60)
            }
        } else {
            let b = Simulateur(directOuvert ? .conduite : magasin.options.scenario ?? .normal, delai: .milliseconds(directOuvert ? 13 : 34))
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
            guard let r = try? await lecteur.relever(b, complet: complet, seuils: magasin.seuils, progression: { await self.avancer($0) }),
                  let tension = r.mesures.first?.valeur else {
                guard !Task.isCancelled else { return }
                withAnimation(.snappy) { etat = vgate?.estConnecte == false ? .horsDePortee : .endormi }
                vgate?.liberer(reprise: 15 * 60)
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

            // Voiture éteinte, le direct s'arrête : ses lectures garderaient la voiture éveillée.
            if directOuvert, premierPlan, tension > magasin.seuils.enCharge {
                if await suivreEnDirect(b, lecteur) { continue }
                direct = [:]
            }
            guard vgate != nil else { return }
            switch Suite.apres(tension: tension, premierPlan: premierPlan, seuils: magasin.seuils) {
            case .relireDans(let s):
                let fin = Date().addingTimeInterval(s)
                while Date() < fin, premierPlan, !directOuvert, !demande, vgate?.estConnecte == true { try? await Task.sleep(for: .seconds(1)) }
                guard !Task.isCancelled else { return }
                if vgate?.estConnecte != true { etat = .horsDePortee; return }
                if !premierPlan { vgate?.liberer(reprise: 15 * 60); return }
            case .deconnecter(let reprise):
                if vgate?.estConnecte != true { etat = .horsDePortee }
                vgate?.liberer(reprise: reprise)
                return
            }
        }
    }

    /// Lit toutes les 2 secondes tant que l'écran est ouvert. Rend `true` quand un relevé complet est dû, une fois par minute.
    private func suivreEnDirect(_ b: some Boitier, _ lecteur: Lecteur) async -> Bool {
        let fin = Date().addingTimeInterval(60)
        do {
            try await lecteur.preparerDirect(b)
            while directOuvert, premierPlan, !Task.isCancelled {
                let v = try await lecteur.lireDirect(b)
                withAnimation(.smooth) {
                    direct = v
                    if let u = v[.tensionPack], let i = v[.courantPack] { puissances = puissances.suffix(59) + [u * i / 1000] }
                }
                if Date() > fin, vgate != nil { return true }
                try await Task.sleep(for: .seconds(vgate == nil ? 0.8 : 2))
            }
        } catch {}
        return false
    }

    private func avancer(_ p: Double) { withAnimation(.snappy) { progression = p } }
}
