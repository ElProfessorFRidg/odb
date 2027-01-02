import Foundation

public enum RadioBoitier: String, Sendable { case prete, eteinte, refusee, inconnue }

/// Un boîtier vu pendant la recherche.
public struct BoitierTrouve: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let nom: String
    public var signal: Int
    public init(id: UUID, nom: String, signal: Int) { (self.id, self.nom, self.signal) = (id, nom, signal) }
}

/// Ce que l'app retient du boîtier choisi.
public struct BoitierConnu: Codable, Equatable, Sendable {
    public var id: UUID
    public var nom: String
    /// Le service et les caractéristiques qui ont répondu la dernière fois, essayés en premier.
    public var ecriture, lecture: String?
    public init(id: UUID, nom: String) { (self.id, self.nom) = (id, nom) }
}

/// Le lien radio avec le boîtier. iOS garde une demande de connexion en attente jusqu'à ce qu'il réponde.
@MainActor
public protocol LienBoitier: AnyObject, Boitier {
    var radio: RadioBoitier { get }
    var connu: BoitierConnu? { get }
    var estConnecte: Bool { get }
    /// La déconnexion demandée n'est pas encore faite, donc la connexion suivante pas encore programmée.
    var enLiberation: Bool { get }

    var surRadio: (RadioBoitier) -> Void { get set }
    var surTrouve: (BoitierTrouve) -> Void { get set }
    /// Le lien est établi : un relevé peut commencer.
    var surConnexion: () -> Void { get set }
    /// `true` quand l'app a libéré le boîtier elle-même.
    var surDeconnexion: (Bool) -> Void { get set }
    var noter: (String) -> Void { get set }

    func demarrer(_ b: BoitierConnu?)
    func chercher()
    func arreterRecherche()
    func choisir(_ b: BoitierTrouve)
    func oublier()
    /// Appelle le boîtier tout de suite. Déjà relié, `surConnexion` est rappelé.
    func attendreMaintenant()
    /// Rend le boîtier, puis le rappelle après ce délai.
    func liberer(reprise: TimeInterval)

    /// Pour la démo seulement : la voiture roule, ou se met dans la situation demandée.
    func rouler(_ oui: Bool)
    func mimer(_ m: ReleveComplet.Moment) async
}

extension LienBoitier {
    public func rouler(_ oui: Bool) {}
    public func mimer(_ m: ReleveComplet.Moment) async {}
}

/// Un boîtier simulé, avec sa radio : il se fait attendre, se tait, se perd et revient.
@MainActor
public final class FauxLien: LienBoitier {
    public nonisolated let source = Source.demo
    public var surRadio: (RadioBoitier) -> Void = { _ in }
    public var surTrouve: (BoitierTrouve) -> Void = { _ in }
    public var surConnexion: () -> Void = {}
    public var surDeconnexion: (Bool) -> Void = { _ in }
    public var noter: (String) -> Void = { _ in }

    public private(set) var radio: RadioBoitier
    public private(set) var connu: BoitierConnu?
    public private(set) var estConnecte: Bool
    public var enLiberation: Bool { reprise != nil }
    /// La démo est toujours reliée, et sa voiture roule quand le tableau de bord s'ouvre.
    private let demo: Bool
    /// Plus petit que 1, le temps passe plus vite.
    private let echelle: Double

    public var aPortee = true
    /// Relié, il ne répond à rien.
    public var muet = false
    /// Une commande que ce boîtier ne connaît pas.
    public var refuse: String?
    /// En secondes.
    public var delaiConnexion = 0.8
    /// Perdu après ce nombre de commandes, une seule fois.
    public var perteApres: Int?
    public var scenario: Simulateur.Scenario { didSet { if scenario != oldValue { voiture = fabriquer() } } }
    /// Tout ce que le boîtier a reçu.
    public private(set) var recues: [String] = []

    private var voiture: Simulateur
    private var attente: Task<Void, Never>?
    private var reprise: TimeInterval?
    private var demarre = false

    public init(_ scenario: Simulateur.Scenario = .normal, radio: RadioBoitier = .prete, demo: Bool = false, echelle: Double = 1) {
        (self.scenario, self.radio, self.demo, self.echelle, estConnecte) = (scenario, radio, demo, echelle, demo)
        voiture = Simulateur(scenario, delai: .seconds(0.034 * echelle))
    }

    private func fabriquer() -> Simulateur { Simulateur(scenario, delai: .seconds((scenario == .conduite ? 0.045 : 0.034) * echelle)) }
    private func pause(_ s: Double) async throws { try await Task.sleep(for: .seconds(s * echelle)) }

    public func demarrer(_ b: BoitierConnu?) {
        connu = b
        guard !demarre else { return }
        demarre = true
        Task {
            surRadio(radio)
            attendre()
        }
    }

    public func chercher() {
        guard radio == .prete else { return }
        Task {
            try? await pause(0.5)
            if aPortee { surTrouve(BoitierTrouve(id: UUID(uuidString: "00000000-0000-4000-8000-000000000208")!, nom: "IOS-Vlink", signal: -58)) }
        }
    }

    public func arreterRecherche() {}

    public func choisir(_ b: BoitierTrouve) {
        oublier()
        connu = BoitierConnu(id: b.id, nom: b.nom)
        attendre()
    }

    public func oublier() {
        attente?.cancel()
        (connu, estConnecte, reprise) = (nil, demo, nil)
    }

    private func attendre(_ delai: TimeInterval = 0) {
        guard radio == .prete, connu != nil, !estConnecte else { return }
        attente?.cancel()
        attente = Task {
            do {
                try await pause(delai + delaiConnexion)
                while !aPortee { try await pause(0.2) }
            } catch { return }
            estConnecte = true
            surConnexion()
        }
    }

    public func attendreMaintenant() {
        if enLiberation { reprise = 0 } else if estConnecte { surConnexion() } else { attendre() }
    }

    public func liberer(reprise: TimeInterval) {
        guard estConnecte, !demo, !enLiberation else { return }
        self.reprise = reprise
        Task {
            try? await pause(0.1)
            guard let delai = self.reprise else { return }
            self.reprise = nil
            estConnecte = false
            surDeconnexion(true)
            attendre(delai)
        }
    }

    /// Hors de portée ou débranché, sans prévenir.
    public func perdre() {
        guard estConnecte else { return }
        estConnecte = false
        surDeconnexion(false)
        attendre()
    }

    public func changer(_ r: RadioBoitier) {
        radio = r
        if r != .prete { attente?.cancel(); (estConnecte, reprise) = (false, nil) }
        surRadio(r)
        attendre()
    }

    public func rouler(_ oui: Bool) { if demo { scenario = oui ? .conduite : .normal } }
    public func mimer(_ m: ReleveComplet.Moment) async { await voiture.changer(.init(m)) }

    public func connecter() async throws {
        guard estConnecte else { throw ErreurELM.deconnecte }
        if muet { try await pause(12); throw ErreurELM.delaiDepasse }
        try await voiture.connecter()
    }

    public func envoyer(_ c: CommandeELM) async throws -> String { try await echanger(c.texte) { try await $0.envoyer(c) } }
    public func ecouter(_ t: Trame?, delai: TimeInterval) async throws -> String {
        try await echanger(CommandeELM.ecouter.texte) { try await $0.ecouter(t, delai: delai) }
    }
    public func deconnecter() async { liberer(reprise: 0) }

    private func echanger(_ texte: String, _ faire: (Simulateur) async throws -> String) async throws -> String {
        guard estConnecte else { throw ErreurELM.deconnecte }
        recues.append(texte)
        noter("→ \(texte)")
        if let n = perteApres, recues.count > n { perteApres = nil; perdre() }
        do {
            if muet { try await pause(3); throw ErreurELM.delaiDepasse }
            // Une autre voiture a pu être branchée entre deux commandes.
            try await voiture.connecter()
            let reponse = try await faire(voiture), r = texte == refuse ? "?" : reponse
            guard estConnecte else { throw ErreurELM.deconnecte }
            noter("← \(r)")
            return r
        } catch ErreurELM.deconnecte {
            perdre()
            throw ErreurELM.deconnecte
        }
    }
}
