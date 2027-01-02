import SwiftUI
import VoltaCoeur

extension EtatBoitier {
    var texte: String {
        switch self {
        case .aucun: "Aucun boîtier"
        case .recherche: "Recherche"
        case .connecte: "Connecté"
        case .attente: "En attente"
        case .lecture: "Lecture"
        case .horsDePortee: "Hors de portée"
        case .endormi: "Endormi ?"
        case .bluetoothCoupe: "Bluetooth coupé"
        case .autorisationRefusee: "Bluetooth refusé"
        case .voitureMuette: "Voiture muette"
        }
    }

    var icone: String {
        switch self {
        case .connecte: "checkmark.circle.fill"
        case .attente: "circle.dotted"
        case .recherche, .lecture: "dot.radiowaves.left.and.right"
        case .aucun: "circle.dashed"
        case .horsDePortee: "location.slash"
        case .endormi: "moon.zzz.fill"
        case .bluetoothCoupe, .autorisationRefusee: "antenna.radiowaves.left.and.right.slash"
        case .voitureMuette: "car.fill"
        }
    }
}

/// Recherche et choix du boîtier, une seule fois.
struct ChoixBoitierVue: View {
    @Environment(Liaison.self) private var liaison
    @Environment(\.dismiss) private var fermer

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: F.m) {
                    Radar(actif: liaison.etat == .recherche || !liaison.trouves.isEmpty).frame(height: F.graphe)
                    if liaison.trouves.isEmpty {
                        switch liaison.etat {
                        case .recherche: Text("Approche-toi de la voiture").foregroundStyle(Color(Palette.texteDoux))
                        case .bluetoothCoupe: Text("Active le Bluetooth").font(.headline)
                        case .autorisationRefusee: Text("Autorise le Bluetooth dans Réglages, Volta 208").font(.headline)
                        default:
                            Text("Aucun boîtier trouvé. Débranche-le, rebranche-le, puis réessaie.").multilineTextAlignment(.center)
                            Button("Réessayer", action: liaison.chercher).buttonStyle(BoutonPlein())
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
                .foregroundStyle(Color(Palette.texte))
                .padding(F.m)
            }
            .ecran("Boîtier")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { fermer() } } }
        }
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
