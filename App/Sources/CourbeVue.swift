import Charts
import SwiftUI
import VoltaCoeur

enum Periode: String, CaseIterable {
    case semaine = "7 j", mois = "30 j", an = "1 an", tout = "Tout"
    var duree: TimeInterval? {
        switch self {
        case .semaine: 7 * 86400
        case .mois: 30 * 86400
        case .an: 365 * 86400
        case .tout: nil
        }
    }
    func garder(_ m: [Mesure]) -> [Mesure] {
        guard let duree else { return m }
        let d = Date().addingTimeInterval(-duree)
        return m.filter { $0.date >= d }
    }
    static let choix = allCases.map { (valeur: $0, nom: $0.rawValue) }
}

/// Courbe d'une grandeur. Un trou reste un trou. Un appui donne la valeur, la date et la source.
struct CourbeVue: View {
    let mesures: [Mesure]
    let grandeur: Grandeur
    let periode: Periode
    var incertaines: Set<UUID> = []
    /// Bandes de couleur derrière la courbe.
    var zones: [(de: Double, a: Double, couleur: Color)] = []
    var repere: Double?
    var trou: TimeInterval = 2.5 * 86400
    @State private var choix: Date?
    @Environment(\.dynamicTypeSize) private var taille

    private var choisie: Mesure? {
        guard let choix else { return nil }
        return mesures.min { abs($0.date.timeIntervalSince(choix)) < abs($1.date.timeIntervalSince(choix)) }
    }

    /// Au plus 233 points : au-delà, l'écran ne les distingue plus. Chaque groupe garde sa mesure médiane, une vraie mesure.
    private var points: [Mesure] {
        let sures = mesures.filter { !incertaines.contains($0.id) }
        guard sures.count > 233 else { return sures }
        let pas = (sures.count + 232) / 233
        return stride(from: 0, to: sures.count, by: pas).map { i in
            let g = sures[i..<min(i + pas, sures.count)].sorted { $0.valeur < $1.valeur }
            return g[g.count / 2]
        }.sorted { $0.date < $1.date }
    }

    private var domaine: ClosedRange<Double> {
        let v = mesures.map(\.valeur) + [repere].compactMap { $0 }
        guard let a = v.min(), let b = v.max() else { return 0...1 }
        if grandeur == .tension12V { return min(a - 0.1, 12.1)...max(b + 0.1, 12.8) }
        if grandeur == .charge { return 0...100 }
        let marge = max((b - a) * 0.13, 1)
        return (a - marge)...(b + marge)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: F.s) {
            if let m = choisie ?? mesures.last {
                // Le point choisi, sinon le plus récent : la ligne garde sa place.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) { valeur(m); Spacer(); provenance(m) }
                    VStack(alignment: .leading, spacing: 2) { valeur(m); provenance(m) }
                }
                // Une autre grandeur ou une autre période : la courbe se redessine de gauche à droite.
                graphique.modifier(Dessin()).id("\(grandeur)\(periode)").dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(height: F.graphe)
            } else {
                Vide(icone: "chart.xyaxis.line", texte: "Aucune mesure")
            }
        }
        .sensoryFeedback(.selection, trigger: choisie?.id)
        .carte(17)
    }

    private func valeur(_ m: Mesure) -> some View {
        Valeur(texte: Textes.valeur(m.valeur, grandeur), police: .large(.largeTitle), unite: .large(.title3)).foregroundStyle(Color(Palette.texte))
    }

    private func provenance(_ m: Mesure) -> some View {
        Text("\(m.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())), \(Textes.nom(m.source).lowercased())")
            .font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(Color(Palette.texteDoux))
    }

    private var graphique: some View {
        let d = domaine
        let segments = Courbe.segments(points.map { (date: $0.date, valeur: $0.valeur) }, trou: max(trou, (periode.duree ?? 0) / 60))
        return Chart {
            ForEach(Array(zones.enumerated()), id: \.offset) { _, z in
                let bas = max(z.de, d.lowerBound), haut = min(z.a, d.upperBound)
                if haut > bas { RectangleMark(yStart: .value("De", bas), yEnd: .value("À", haut)).foregroundStyle(z.couleur.opacity(0.13)) }
            }
            if let repere {
                RuleMark(y: .value("Garantie", repere)).foregroundStyle(Color(Affichage12V.surveiller.encre)).lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                    .annotation(position: .top, alignment: .leading) { Text("Garantie").font(.caption.weight(.semibold)).foregroundStyle(Color(Affichage12V.surveiller.encre)) }
            }
            ForEach(Array(segments.enumerated()), id: \.offset) { i, s in
                ForEach(s, id: \.date) { p in
                    // Sur les bandes de couleur, un dégradé brouillerait les zones.
                    if zones.isEmpty {
                        AreaMark(x: .value("Date", p.date), yStart: .value("Bas", d.lowerBound), yEnd: .value("Valeur", p.valeur), series: .value("Partie", i))
                            .foregroundStyle(LinearGradient(colors: [Color(Palette.marqueVive).opacity(0.34), Color(Palette.marqueVive).opacity(0)], startPoint: .top, endPoint: .bottom))
                    }
                    LineMark(x: .value("Date", p.date), y: .value("Valeur", p.valeur), series: .value("Partie", i))
                        .foregroundStyle(Color(Palette.marque))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
                .interpolationMethod(.monotone)
                if s.count == 1 { PointMark(x: .value("Date", s[0].date), y: .value("Valeur", s[0].valeur)).foregroundStyle(Color(Palette.marque)).symbolSize(55) }
            }
            ForEach(mesures.filter { incertaines.contains($0.id) }) { m in
                PointMark(x: .value("Date", m.date), y: .value("Valeur", m.valeur)).symbol(.circle.strokeBorder(lineWidth: 2)).foregroundStyle(Color(Palette.texteDoux))
            }
            if choisie == nil, let m = points.last { Self.repere(m) }
            if let m = choisie {
                RuleMark(x: .value("Date", m.date)).foregroundStyle(Color(Palette.texteDoux)).lineStyle(StrokeStyle(lineWidth: 1))
                Self.repere(m)
            }
        }
        .chartYScale(domain: d)
        .chartXScale(range: .plotDimension(endPadding: taille > .xLarge ? F.l : 0))
        .chartXSelection(value: $choix)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: taille > .xLarge ? 2 : 4)) { _ in
                AxisValueLabel(format: periode == .an || periode == .tout ? .dateTime.month(.abbreviated)
                    : taille > .xLarge ? .dateTime.day().month(.defaultDigits) : .dateTime.day().month(.abbreviated))
                    .foregroundStyle(Color(Palette.texteDoux))
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(Color(Palette.trait))
                AxisValueLabel { if let x = v.as(Double.self) { Text(Textes.nombre(x, max: 1)).monospacedDigit().foregroundStyle(Color(Palette.texteDoux)) } }
            }
        }
        .accessibilityLabel(resume)
        .accessibilityIdentifier("courbe")
    }

    /// Le point que décrit la ligne du haut.
    @ChartContentBuilder private static func repere(_ m: Mesure) -> some ChartContent {
        PointMark(x: .value("Date", m.date), y: .value("Valeur", m.valeur)).foregroundStyle(Color(Palette.surface)).symbolSize(233)
        PointMark(x: .value("Date", m.date), y: .value("Valeur", m.valeur)).foregroundStyle(Color(Palette.texte)).symbolSize(89)
    }

    private var resume: String {
        let v = mesures.map(\.valeur)
        guard let a = v.min(), let b = v.max(), let d = mesures.last else { return "Courbe vide" }
        return "\(Textes.nom(grandeur)), \(Textes.compte(mesures.count, "mesure")), de \(Textes.valeur(a, grandeur)) à \(Textes.valeur(b, grandeur)), dernière \(Textes.valeur(d.valeur, grandeur)) \(Textes.age(d.date, long: true))"
    }
}

/// Découvre le tracé de gauche à droite, sans toucher aux axes.
private struct Dessin: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var calme
    @State private var visible = false
    func body(content: Content) -> some View {
        content
            .chartPlotStyle { $0.mask { Rectangle().padding(-F.s).scaleEffect(x: visible || calme ? 1 : 0, anchor: .leading) } }
            .onAppear { withAnimation(.easeInOut(duration: 0.7)) { visible = true } }
    }
}
