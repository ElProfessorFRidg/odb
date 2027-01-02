import SwiftUI
import VoltaCoeur

@main
struct Volta208App: App {
    @UIApplicationDelegateAdaptor private var lancement: Lancement
    @State private var appli = Appli.partagee
    @AppStorage("theme") private var theme = Theme.sombre
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RacineVue()
                .id(appli.demo)
                .environment(appli)
                .environment(appli.magasin)
                .environment(appli.liaison)
                .environment(appli.suivi)
                .environment(appli.labo)
                .tint(Color(Palette.marque))
                .preferredColorScheme(appli.options.theme ?? theme.schema)
        }
        .onChange(of: phase, initial: true) { appli.premierPlan(phase == .active, visible: phase != .background) }
    }
}

/// iOS peut relancer l'app en arrière-plan quand le boîtier répond ou que l'iPhone bouge : les gestionnaires Bluetooth et position doivent exister dès le lancement.
final class Lancement: NSObject, UIApplicationDelegate {
    func application(_: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = Appli.partagee
        Commandes.demarrer = { try Appli.partagee.vraiSuivi?.demarrerDepuisUnRaccourci() }
        Commandes.terminer = { Appli.partagee.vraiSuivi?.terminer() }
        return true
    }

    func applicationWillTerminate(_: UIApplication) { Appli.partagee.vraiSuivi?.sauver() }
}

/// Les vraies données, et à côté une démo qui ne les touche jamais.
@MainActor @Observable
final class Appli {
    static let partagee = Appli(OptionsLancement())

    let options: OptionsLancement
    private typealias Jeu = (magasin: Magasin, liaison: Liaison, suivi: Suivi, labo: Labo)
    private let vrai: Jeu?
    private var essai: Jeu?

    private init(_ o: OptionsLancement) {
        options = o
        vrai = o.demoImposee ? nil : Self.creer(o, demo: false)
        if o.demoImposee { essai = Self.creer(o, demo: true) }
    }

    private static func creer(_ o: OptionsLancement, demo: Bool) -> Jeu {
        let m = Magasin(o, demo: demo), l = Liaison.creer(m)
        return (m, l, Suivi(m, l), Labo(m, l))
    }

    var demo: Bool { essai != nil }
    private var actif: Jeu { essai ?? vrai! }
    var magasin: Magasin { actif.magasin }
    var liaison: Liaison { actif.liaison }
    var suivi: Suivi { actif.suivi }
    var labo: Labo { actif.labo }
    /// Même en démo, le vrai carnet continue.
    var vraiSuivi: Suivi? { vrai?.suivi }

    func basculerDemo() {
        essai = demo ? nil : Self.creer(options, demo: true)
        liaison.premierPlan(auPremierPlan)
    }

    private var horloge: Task<Void, Never>?
    private var auPremierPlan = false
    /// Le centre de contrôle ou une alerte rendent l'app inactive sans la cacher : le boîtier reste relié.
    func premierPlan(_ oui: Bool, visible: Bool) {
        auPremierPlan = visible
        vrai?.liaison.premierPlan(visible)
        essai?.liaison.premierPlan(visible)
        vrai?.suivi.premierPlan(oui)
        horloge?.cancel()
        guard oui else { return }
        horloge = Task {
            while !Task.isCancelled {
                magasin.rafraichir()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

enum Theme: String, CaseIterable {
    case sombre, clair, systeme
    var nom: String {
        switch self {
        case .systeme: "Auto"
        case .clair: "Clair"
        case .sombre: "Sombre"
        }
    }
    var schema: ColorScheme? {
        switch self {
        case .systeme: nil
        case .clair: .light
        case .sombre: .dark
        }
    }
}

/// Arguments des captures et des tests : `-demo faible -ecran detail12V -etat endormi -apparence sombre`.
/// `-scenario batterieFaible` branche le faux boîtier sur une vraie base, et `-base essai` choisit laquelle. `-radio eteinte` et `-panne absent` le gênent.
struct OptionsLancement {
    enum Ecran: String {
        case accueil, detail12V, detailPack, direct, historique, historiquePack, saisie, alertes, reglages, seuils, diagnostic, etalonnage, rapport, remplacement, boitiers, importation
        case trajets, trajet, couper, exportTrajets, reglagesTrajets, releves, labo
    }
    enum EtatTrajet: String { case enCours, aConfirmer }
    enum Panne: String { case absent, muet }
    var demo = Demo.bonne
    var demoImposee = false
    var ecran = Ecran.accueil
    var etat: EtatBoitier?
    var theme: ColorScheme?
    var scenario: Simulateur.Scenario?
    var radio = RadioBoitier.prete
    var panne: Panne?
    var base = "volta"
    var trajet: EtatTrajet?
    /// Un arrêt plus court, pour qu'un trajet simulé finisse vite.
    var arret: TimeInterval?
    /// Un script à essayer dans le labo, à la place du sien. En base64 : Xcode mange les guillemets et les retours à la ligne.
    var script: String?

    init(_ arguments: [String] = ProcessInfo.processInfo.arguments) {
        func valeur(_ nom: String) -> String? {
            guard let i = arguments.firstIndex(of: "-" + nom), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        if let d = valeur("demo").flatMap(Demo.init) { (demo, demoImposee) = (d, true) }
        ecran = valeur("ecran").flatMap(Ecran.init) ?? .accueil
        etat = valeur("etat").flatMap(EtatBoitier.init)
        theme = ["clair": .light, "sombre": .dark][valeur("apparence") ?? ""]
        scenario = valeur("scenario").flatMap(Simulateur.Scenario.init)
        radio = valeur("radio").flatMap(RadioBoitier.init) ?? .prete
        panne = valeur("panne").flatMap(Panne.init)
        base = valeur("base") ?? base
        trajet = valeur("trajet").flatMap(EtatTrajet.init)
        arret = valeur("arret").flatMap(TimeInterval.init)
        script = valeur("script").flatMap { Data(base64Encoded: $0) }.map { String(decoding: $0, as: UTF8.self) }
    }
}

enum Destination: Hashable { case detail12V, detailPack, alertes, seuils, diagnostic, etalonnage, releves, labo, trajets, trajet(UUID) }

struct RacineVue: View {
    @Environment(Appli.self) private var appli
    @State private var onglet = 0
    @State private var chemin: [Destination] = []
    @State private var cheminHistorique: [Destination] = []
    @State private var cheminReglages: [Destination] = []
    /// Un lien ouvert depuis Safari : rien ne change sans un oui.
    @State private var acces: AccesLabo?
    @Namespace private var espace

    /// La barre s'efface quand une page est ouverte par-dessus.
    private var barre: Bool { [chemin, cheminHistorique, cheminReglages][onglet].isEmpty }

    var body: some View {
        TabView(selection: $onglet) {
            Group {
                NavigationStack(path: $chemin) { AccueilVue().navigationDestination(for: Destination.self, destination: page) }.tag(0)
                NavigationStack(path: $cheminHistorique) { HistoriqueVue().navigationDestination(for: Destination.self, destination: page) }.tag(1)
                NavigationStack(path: $cheminReglages) { ReglagesVue().navigationDestination(for: Destination.self, destination: page) }.tag(2)
            }
            .toolbar(.hidden, for: .tabBar)
        }
        .environment(\.espace, espace)
        .overlay {
            ZStack(alignment: .bottom) {
                Color.clear.allowsHitTesting(false)
                if barre {
                    LinearGradient(colors: [Color(Palette.fond).opacity(0), Color(Palette.fond)], startPoint: .top, endPoint: .bottom)
                        .frame(height: BarreOnglets.place + F.m).allowsHitTesting(false).transition(.opacity)
                    VStack(spacing: F.s) {
                        Annulation()
                        BarreOnglets(onglet: $onglet)
                    }
                    .padding(.bottom, F.m)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.35), value: barre)
            .ignoresSafeArea()
        }
        .onOpenURL { acces = AccesLabo($0) }
        .alert("Relier le labo ?", isPresented: Binding(get: { acces != nil }, set: { if !$0 { acces = nil } }), presenting: acces) { a in
            Button("Relier") { appli.labo.relier(a); (onglet, cheminReglages) = (2, [.labo]) }
            Button("Annuler", role: .cancel) {}
        } message: { Text($0.hote) }
        .task {
            switch appli.options.ecran {
            case .detail12V, .remplacement: chemin = [.detail12V]
            case .detailPack: chemin = [.detailPack]
            case .alertes: chemin = [.alertes]
            case .historique, .historiquePack, .trajets, .exportTrajets: onglet = 1
            case .trajet, .couper: (onglet, cheminHistorique) = (1, appli.suivi.trajets.first { $0.bilan.energie != nil }.map { [.trajet($0.id)] } ?? [])
            case .reglagesTrajets: (onglet, cheminReglages) = (2, [.trajets])
            case .reglages, .rapport, .importation: onglet = 2
            case .seuils: (onglet, cheminReglages) = (2, [.seuils])
            case .diagnostic: (onglet, cheminReglages) = (2, [.diagnostic])
            case .etalonnage: (onglet, cheminReglages) = (2, [.etalonnage])
            case .releves: (onglet, cheminReglages) = (2, [.releves])
            case .labo: (onglet, cheminReglages) = (2, [.labo])
            case .accueil, .saisie, .direct, .boitiers: break
            }
        }
    }

    @ViewBuilder private func page(_ d: Destination) -> some View {
        if #available(iOS 18, *), [.detail12V, .detailPack].contains(d) { contenu(d).navigationTransition(.zoom(sourceID: d, in: espace)) } else { contenu(d) }
    }

    @ViewBuilder private func contenu(_ d: Destination) -> some View {
        switch d {
        case .detail12V: Detail12VVue()
        case .detailPack: DetailPackVue()
        case .alertes: AlertesVue()
        case .seuils: SeuilsVue()
        case .diagnostic: DiagnosticVue()
        case .etalonnage: EtalonnageVue()
        case .releves: RelevesVue()
        case .labo: LaboVue()
        case .trajets: ReglagesTrajetsVue()
        case .trajet(let id): DetailTrajetVue(id: id)
        }
    }
}
