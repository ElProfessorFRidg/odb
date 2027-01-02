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
                .tint(Color(Palette.marque))
                .preferredColorScheme(appli.options.theme ?? theme.schema)
        }
        .onChange(of: phase, initial: true) { appli.premierPlan(phase == .active) }
    }
}

/// iOS peut relancer l'app en arrière-plan quand le boîtier répond : le gestionnaire Bluetooth doit exister dès le lancement.
final class Lancement: NSObject, UIApplicationDelegate {
    func application(_: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = Appli.partagee
        // Les titres des pages ouvertes, avec les mêmes lettres larges que le reste.
        UINavigationBar.appearance().titleTextAttributes = [.font: UIFont.systemFont(ofSize: 17, weight: .heavy, width: .expanded), .foregroundColor: UIColor(Color(Palette.texte))]
        return true
    }
}

/// Les vraies données, et à côté une démo qui ne les touche jamais.
@MainActor @Observable
final class Appli {
    static let partagee = Appli(OptionsLancement())

    let options: OptionsLancement
    private let vrai: (Magasin, Liaison)?
    private var essai: (Magasin, Liaison)?

    private init(_ o: OptionsLancement) {
        options = o
        vrai = o.demoImposee ? nil : Self.creer(o, demo: false)
        if o.demoImposee { essai = Self.creer(o, demo: true) }
    }

    private static func creer(_ o: OptionsLancement, demo: Bool) -> (Magasin, Liaison) {
        let m = Magasin(o, demo: demo)
        return (m, Liaison(m))
    }

    var demo: Bool { essai != nil }
    private var actif: (Magasin, Liaison) { essai ?? vrai! }
    var magasin: Magasin { actif.0 }
    var liaison: Liaison { actif.1 }

    func basculerDemo() {
        essai = demo ? nil : Self.creer(options, demo: true)
        liaison.premierPlan(auPremierPlan)
    }

    private var horloge: Task<Void, Never>?
    private var auPremierPlan = false
    func premierPlan(_ oui: Bool) {
        auPremierPlan = oui
        vrai?.1.premierPlan(oui)
        essai?.1.premierPlan(oui)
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
/// `-scenario batterieFaible` branche le faux boîtier sur une vraie base, et `-base essai` choisit laquelle.
struct OptionsLancement {
    enum Ecran: String {
        case accueil, detail12V, detailPack, direct, historique, historiquePack, saisie, alertes, reglages, seuils, diagnostic, etalonnage, rapport, remplacement, boitiers, importation
    }
    var demo = Demo.bonne
    var demoImposee = false
    var ecran = Ecran.accueil
    var etat: EtatBoitier?
    var theme: ColorScheme?
    var scenario: Simulateur.Scenario?
    var base = "volta"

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
        base = valeur("base") ?? base
    }
}

enum Destination: Hashable { case detail12V, detailPack, alertes, seuils, diagnostic, etalonnage }

struct RacineVue: View {
    @Environment(Appli.self) private var appli
    @State private var onglet = 0
    @State private var chemin: [Destination] = []
    @State private var cheminReglages: [Destination] = []
    @Namespace private var espace

    /// La barre s'efface quand une page est ouverte par-dessus.
    private var barre: Bool { onglet == 0 ? chemin.isEmpty : onglet == 2 ? cheminReglages.isEmpty : true }

    var body: some View {
        TabView(selection: $onglet) {
            Group {
                NavigationStack(path: $chemin) { AccueilVue().navigationDestination(for: Destination.self, destination: page) }.tag(0)
                NavigationStack { HistoriqueVue() }.tag(1)
                NavigationStack(path: $cheminReglages) { ReglagesVue().navigationDestination(for: Destination.self, destination: page) }.tag(2)
            }
            .toolbar(.hidden, for: .tabBar)
        }
        .environment(\.espace, espace)
        .overlay(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                if barre {
                    LinearGradient(colors: [Color(Palette.fond).opacity(0), Color(Palette.fond)], startPoint: .top, endPoint: .bottom)
                        .frame(height: BarreOnglets.place + F.m).allowsHitTesting(false).transition(.opacity)
                    BarreOnglets(onglet: $onglet).padding(.bottom, F.m)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.35), value: barre)
            .ignoresSafeArea()
        }
        .task {
            switch appli.options.ecran {
            case .detail12V, .remplacement: chemin = [.detail12V]
            case .detailPack: chemin = [.detailPack]
            case .alertes: chemin = [.alertes]
            case .historique, .historiquePack: onglet = 1
            case .reglages, .rapport, .importation: onglet = 2
            case .seuils: (onglet, cheminReglages) = (2, [.seuils])
            case .diagnostic: (onglet, cheminReglages) = (2, [.diagnostic])
            case .etalonnage: (onglet, cheminReglages) = (2, [.etalonnage])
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
        }
    }
}
