import SwiftUI
import VoltaCoeur

extension EtatBoitier {
    var texte: String {
        switch self {
        case .aucun: "Aucun boîtier"
        case .recherche: "Recherche"
        case .connexion: "Connexion"
        case .connecte: "Connecté"
        case .attente: "En veille"
        case .lecture: "Lecture"
        case .horsDePortee: "Hors de portée"
        case .endormi: "Ne répond pas"
        case .bluetoothCoupe: "Bluetooth coupé"
        case .autorisationRefusee: "Bluetooth refusé"
        case .voitureMuette: "Voiture endormie"
        }
    }

    var icone: String {
        switch self {
        case .connecte: "checkmark.circle.fill"
        case .attente: "pause.circle.fill"
        case .recherche, .connexion: "dot.radiowaves.left.and.right"
        case .lecture: "waveform"
        case .aucun: "circle.dashed"
        case .horsDePortee: "location.slash.fill"
        case .endormi: "exclamationmark.circle.fill"
        case .bluetoothCoupe, .autorisationRefusee: "antenna.radiowaves.left.and.right.slash"
        case .voitureMuette: "moon.zzz.fill"
        }
    }

    var encre: Teinte {
        switch self {
        case .connecte: Affichage12V.bonne.encre
        case .recherche, .connexion, .lecture: Palette.marque
        case .aucun, .attente, .horsDePortee: Palette.texteDoux
        case .endormi, .voitureMuette, .bluetoothCoupe, .autorisationRefusee: Affichage12V.surveiller.encre
        }
    }

    /// Rien n'avance sans un geste.
    var bloque: Bool { [.endormi, .voitureMuette, .bluetoothCoupe, .autorisationRefusee].contains(self) }
}

/// L'état du boîtier : la même icône, le même mot et la même couleur sur tous les écrans.
struct StatutBoitier: View {
    @Environment(Liaison.self) private var liaison

    var body: some View {
        let s = liaison.statut
        HStack(spacing: F.xxs) {
            Image(systemName: s.icone).symbolEffect(.variableColor.iterative, isActive: liaison.occupe)
                .contentTransition(.symbolEffect(.replace)).foregroundStyle(Color(s.couleur))
            Text(s.texte).foregroundStyle(Color(Palette.texteDoux)).contentTransition(.opacity)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(s.texte)
        .accessibilityIdentifier("statut")
    }
}

/// Le boîtier : où en est le lien, et de quoi en changer. L'ouvrir ne relance rien.
struct BoitierVue: View {
    @Environment(Liaison.self) private var liaison
    @Environment(Magasin.self) private var magasin
    @Environment(\.dismiss) private var fermer
    @Environment(\.openURL) private var ouvrir
    /// La recherche d'un autre boîtier, à la demande.
    @State private var changer = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: F.s) {
                    if let nom = liaison.nom, !changer { relie(nom).transition(.opacity) } else { Recherche(fermer: { fermer() }).transition(.opacity) }
                }
                .foregroundStyle(Color(Palette.texte))
                .padding(F.s)
            }
            .ecran("Boîtier")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { fermer() } } }
        }
    }

    @ViewBuilder private func relie(_ nom: String) -> some View {
        VStack(spacing: F.m) {
            Lien(statut: liaison.statut, occupe: liaison.occupe, relie: liaison.etat == .connecte)
            VStack(spacing: F.xxs) {
                Text(nom).font(.large(.title2)).multilineTextAlignment(.center)
                StatutBoitier().font(.headline)
            }
            action
        }
        .frame(maxWidth: .infinity)
        .carte(F.m)
        if let m = magasin.bilan.derniere {
            Bloc {
                Ligne(icone: "clock.fill", nom: "Dernier relevé", valeur: m.date.formatted(.relative(presentation: .named))) { EmptyView() }
            }
        }
        if !liaison.demo {
            Bloc {
                Button { withAnimation(.snappy) { changer = true } } label: { Ligne("arrow.left.arrow.right", "Changer de boîtier") }
                Trait()
                Button { withAnimation(.snappy) { liaison.oublier() } } label: { Ligne(icone: "xmark.circle.fill", nom: "Oublier ce boîtier", couleur: Affichage12V.urgent.encre) { EmptyView() } }
            }
        }
    }

    /// La place ne bouge pas : le bouton devient une barre, puis revient.
    private var action: some View {
        ZStack {
            if liaison.occupe {
                Avancee(part: liaison.part).transition(.opacity)
            } else if liaison.etat == .autorisationRefusee {
                Button("Autoriser") { if let u = URL(string: UIApplication.openSettingsURLString) { ouvrir(u) } }.buttonStyle(BoutonPlein())
            } else if liaison.etat != .bluetoothCoupe {
                Button(liaison.etat.bloque || liaison.etat == .horsDePortee ? "Réessayer" : "Faire un relevé", action: liaison.relever).buttonStyle(BoutonPlein()).transition(.opacity)
            }
        }
        .frame(minHeight: F.xl)
    }
}

/// La voiture et l'iPhone, reliés par un trait : des points y circulent pendant l'échange, il devient plein une fois connecté.
private struct Lien: View {
    let statut: Liaison.Statut
    let occupe, relie: Bool

    var body: some View {
        HStack(spacing: F.s) {
            bulle(Palette.marqueVive) { Voiture(niveau: 0, statut: Color(0x8A6A50)).frame(width: 63) }
            ZStack {
                if occupe { Points(couleur: Color(statut.couleur)) } else {
                    Horizontale().stroke(Color(relie ? statut.couleur : Palette.lisereHaut), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: relie ? [] : [0.1, 11]))
                }
                Image(systemName: statut.icone).font(.title3.weight(.bold)).foregroundStyle(Color(statut.couleur)).contentTransition(.symbolEffect(.replace))
                    .frame(width: F.l + F.xs, height: F.l + F.xs).background(Color(Palette.surface), in: .circle)
            }
            .frame(height: F.l)
            bulle(Palette.relief) { Image(systemName: "iphone").font(.system(size: F.l, weight: .semibold)).foregroundStyle(Color(Palette.texte)) }
        }
        .accessibilityHidden(true)
    }

    private func bulle(_ fond: Teinte, @ViewBuilder _ contenu: () -> some View) -> some View {
        Circle().fill(Color(fond)).frame(width: F.xxl, height: F.xxl).overlay { contenu() }
    }

    /// Les données vont de la voiture vers l'iPhone.
    private struct Points: View {
        let couleur: Color
        @Environment(\.accessibilityReduceMotion) private var calme
        @State private var phase: CGFloat = 0
        var body: some View {
            Horizontale().stroke(couleur, style: StrokeStyle(lineWidth: F.xxs, lineCap: .round, dash: [0.1, 13], dashPhase: phase))
                .onAppear { if !calme { withAnimation(.linear(duration: 0.5).repeatForever(autoreverses: false)) { phase = -13.1 } } }
        }
    }

    private struct Horizontale: Shape {
        func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: r.minX, y: r.midY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

/// Recherche et choix du boîtier, une seule fois.
private struct Recherche: View {
    let fermer: () -> Void
    @Environment(Liaison.self) private var liaison

    var body: some View {
        VStack(spacing: F.m) {
            Radar(actif: liaison.enRecherche || !liaison.trouves.isEmpty).frame(height: F.graphe)
            if liaison.trouves.isEmpty {
                switch liaison.etat {
                case .bluetoothCoupe: Text("Active le Bluetooth").font(.headline)
                case .autorisationRefusee: Text("Autorise le Bluetooth dans Réglages, Volta 208").font(.headline)
                default:
                    if liaison.enRecherche {
                        Text("Approche-toi de la voiture").foregroundStyle(Color(Palette.texteDoux))
                    } else {
                        Text("Aucun boîtier trouvé. Débranche-le, rebranche-le, puis réessaie.").multilineTextAlignment(.center)
                        Button("Réessayer", action: liaison.chercher).buttonStyle(BoutonPlein())
                    }
                }
            }
            ForEach(liaison.trouves) { b in
                Button {
                    liaison.choisir(b)
                    fermer()
                } label: {
                    HStack {
                        Pictogramme(nom: "powerplug.fill")
                        Text(b.nom).font(.large(.headline)).foregroundStyle(Color(Palette.texte))
                        Spacer()
                        Image(systemName: "cellularbars", variableValue: Double(min(max(b.signal + 100, 10), 60)) / 60).foregroundStyle(Color(Palette.texte))
                    }
                    .frame(minHeight: F.l)
                    .carte(F.s, rayon: F.m)
                }
                .buttonStyle(Pression())
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.top, F.xs)
        .sensoryFeedback(.success, trigger: liaison.trouves.count) { $1 > $0 }
        .onAppear { liaison.chercher() }
        .onDisappear { liaison.arreterRecherche() }
    }
}

/// Des ondes partent de la voiture tant que la recherche dure.
private struct Radar: View {
    let actif: Bool
    @Environment(\.accessibilityReduceMotion) private var calme

    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                Circle().stroke(Color(Palette.lisere), lineWidth: 2).frame(width: F.xxl + CGFloat(i) * 72)
            }
            if actif, !calme { ForEach(0..<3) { Onde(attente: Double($0) * 0.8) } }
            Circle().fill(Color(Palette.marqueVive)).frame(width: F.xxl)
            Voiture(niveau: 0, statut: Color(0x8A6A50)).frame(width: 63)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private struct Onde: View {
        let attente: Double
        @State private var loin = false
        var body: some View {
            Circle().stroke(Color(Palette.marque), lineWidth: 3).frame(width: F.xxl).scaleEffect(loin ? 2.6 : 1).opacity(loin ? 0 : 0.9)
                .onAppear { withAnimation(.easeOut(duration: 2.4).repeatForever(autoreverses: false).delay(attente)) { loin = true } }
        }
    }
}
