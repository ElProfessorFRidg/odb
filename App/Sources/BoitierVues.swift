import Charts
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

/// La grosse batterie en direct : ce qui sort, ce qui rentre.
struct DirectVue: View {
    @Environment(Liaison.self) private var liaison
    @Environment(\.dismiss) private var fermer

    private var puissance: Double? { liaison.direct.isEmpty ? nil : liaison.puissances.last }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: F.s) {
                    ZStack {
                        // De 50 kW récupérés à 100 kW fournis, avec le zéro au tiers.
                        JaugeArc(position: puissance.map { ($0 + 50) / 150 }, depart: 1.0 / 3,
                                 couleur: Color((puissance ?? 0) < 0 ? Affichage12V.bonne.encre : Palette.marqueVive), epaisseur: F.l)
                        VStack(spacing: F.xxs) {
                            Valeur(texte: puissance.map { Textes.nombre(abs($0), max: 0) + " kW" } ?? "–", police: .large(63), unite: .large(.title3))
                                .frame(maxWidth: 199)
                            if liaison.etat == .connecte, let puissance {
                                Label(puissance < 0 ? "Récupère" : "Consomme", systemImage: puissance < 0 ? "arrow.down.left" : "arrow.up.right")
                                    .font(.headline.weight(.bold)).foregroundStyle(Color(puissance < 0 ? Affichage12V.bonne.encre : Palette.marque))
                            } else {
                                Label(liaison.etat.texte, systemImage: liaison.etat.icone).font(.headline).foregroundStyle(Color(Palette.texteDoux))
                            }
                        }
                        .padding(.top, F.xxs)
                    }
                    .frame(height: 255)
                    .overlay(alignment: .bottom) { VoitureEnRoute(puissance: liaison.etat == .connecte ? puissance : nil, niveau: liaison.direct[.charge], lecture: liaison.etat == .lecture).frame(width: 178) }
                    .frame(maxWidth: .infinity)
                    .carte(17)
                    .accessibilityElement(children: .combine)

                    Chart(Array(liaison.puissances.enumerated()), id: \.offset) { i, p in
                        AreaMark(x: .value("Lecture", i), y: .value("Puissance", p)).foregroundStyle(Color(Palette.marqueVive).opacity(0.21))
                        if i == liaison.puissances.count - 1 { PointMark(x: .value("Lecture", i), y: .value("Puissance", p)).foregroundStyle(Color(Palette.texte)).symbolSize(89) }
                        LineMark(x: .value("Lecture", i), y: .value("Puissance", p)).foregroundStyle(Color(Palette.marque)).lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                    .chartXScale(domain: 0...59)
                    .chartYScale(domain: -50...100)
                    .chartXAxis(.hidden)
                    .chartYAxis { AxisMarks(values: [-50, 0, 50, 100]) { v in
                        AxisGridLine().foregroundStyle(Color(Palette.trait))
                        AxisValueLabel { if let d = v.as(Int.self) { Text("\(d)").foregroundStyle(Color(Palette.texteDoux)) } }
                    } }
                    .frame(height: 144)
                    .carte(17)
                    .accessibilityLabel("Puissance des deux dernières minutes")

                    Grille { ForEach(Lecteur.direct, id: \.self) { g in Tuile(g, liaison.direct[g].map { Textes.valeur($0, g) }) } }
                }
                .foregroundStyle(Color(Palette.texte))
                // Les valeurs changent sans cesse : un effet de transition les rendrait illisibles.
                .contentTransition(.identity)
                .padding(F.s)
            }
            .ecran("En direct")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { fermer() } } }
        }
        .onAppear { liaison.directOuvert = true; UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { liaison.directOuvert = false; UIApplication.shared.isIdleTimerDisabled = false }
    }
}

/// Dans l'ouverture de la jauge : les roues tournent, et l'énergie va vers elles ou en revient.
private struct VoitureEnRoute: View {
    let puissance: Double?
    let niveau: Double?
    let lecture: Bool
    @Environment(\.accessibilityReduceMotion) private var calme
    @State private var depart = Date()

    var body: some View {
        let roule = abs(puissance ?? 0) >= 1
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !roule || calme)) { t in
            Voiture(niveau: niveau ?? 0, statut: Color(Affichage12V.enCharge.encre.sombre), allumee: puissance != nil,
                    flux: !roule ? nil : (puissance ?? 0) < 0 ? .depuisRoues : .versRoues, lecture: lecture, avance: t.date.timeIntervalSince(depart) * 89, contour: true)
        }
    }
}
