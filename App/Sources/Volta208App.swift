import SwiftUI
import VoltaCoeur

@main
struct Volta208App: App {
    @State private var magasin = Magasin(OptionsLancement())
    @AppStorage("theme") private var theme = Theme.systeme

    var body: some Scene {
        WindowGroup {
            RacineVue()
                .environment(magasin)
                .tint(Color(Palette.marque))
                .preferredColorScheme(magasin.options.theme ?? theme.schema)
        }
    }
}

enum Theme: String, CaseIterable {
    case systeme, clair, sombre
    var nom: String {
        switch self {
        case .systeme: "Système"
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

/// Arguments de lancement des captures : `-demo faible -ecran detail12V -etat endormi -theme sombre`.
struct OptionsLancement {
    enum Ecran: String {
        case accueil, detail12V, detailPack, historique, historiquePack, mesures, saisie, alertes, reglages, seuils, diagnostic
    }
    var demo = Demo.bonne
    var ecran = Ecran.accueil
    var etat: EtatBoitier?
    var theme: ColorScheme?

    init(_ arguments: [String] = ProcessInfo.processInfo.arguments) {
        func valeur(_ nom: String) -> String? {
            guard let i = arguments.firstIndex(of: "-" + nom), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        demo = valeur("demo").flatMap(Demo.init) ?? .bonne
        ecran = valeur("ecran").flatMap(Ecran.init) ?? .accueil
        etat = valeur("etat").flatMap(EtatBoitier.init)
        theme = ["clair": .light, "sombre": .dark][valeur("apparence") ?? ""]
    }
}

struct RacineVue: View {
    @Environment(Magasin.self) private var magasin
    @State private var onglet = 0
    @State private var cheminAccueil: [Destination] = []

    enum Destination: Hashable { case detail12V, detailPack, alertes }

    var body: some View {
        TabView(selection: $onglet) {
            NavigationStack(path: $cheminAccueil) {
                AccueilVue()
                    .navigationDestination(for: Destination.self) { d in
                        switch d {
                        case .detail12V: Detail12VVue()
                        case .detailPack: DetailPackVue()
                        case .alertes: AlertesVue()
                        }
                    }
            }
            .tabItem { Label("Accueil", systemImage: "car.fill") }.tag(0)
            NavigationStack { HistoriqueVue() }
                .tabItem { Label("Historique", systemImage: "chart.xyaxis.line") }.tag(1)
            NavigationStack { ReglagesVue() }
                .tabItem { Label("Réglages", systemImage: "gearshape.fill") }.tag(2)
        }
        .task {
            switch magasin.options.ecran {
            case .detail12V: cheminAccueil = [.detail12V]
            case .detailPack: cheminAccueil = [.detailPack]
            case .alertes: cheminAccueil = [.alertes]
            case .historique, .historiquePack, .mesures: onglet = 1
            case .reglages, .seuils, .diagnostic: onglet = 2
            case .accueil, .saisie: break
            }
        }
    }
}
