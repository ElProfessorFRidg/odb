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
}

/// Courbe d'une grandeur. Un trou reste un trou. Un appui donne la valeur, la date et la source.
struct CourbeVue: View {
    let mesures: [Mesure]
    let grandeur: Grandeur
    let periode: Periode
    var incertaines: Set<UUID> = []
    var reperes: [(valeur: Double, nom: String, couleur: Teinte)] = []
    var trou: TimeInterval = 2.5 * 86400
    @State private var choix: Date?

    private var choisie: Mesure? {
        guard let choix else { return nil }
        return mesures.min { abs($0.date.timeIntervalSince(choix)) < abs($1.date.timeIntervalSince(choix)) }
    }

    private var domaine: ClosedRange<Double> {
        let v = mesures.map(\.valeur) + reperes.map(\.valeur)
        guard let a = v.min(), let b = v.max() else { return 0...1 }
        let marge = max((b - a) * 0.13, grandeur == .tension12V ? 0.05 : 1)
        return (a - marge)...(b + marge)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: F.xs) {
            entete
            if mesures.isEmpty {
                Text("Aucune mesure sur cette période").foregroundStyle(Color(Palette.texteDoux))
                    .frame(maxWidth: .infinity, minHeight: 233)
            } else {
                graphique.frame(height: 233)
            }
        }
    }

    /// Le point choisi, sinon le plus récent : la ligne ne change pas de hauteur.
    private var entete: some View {
        Group {
            if let m = choisie ?? mesures.last {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) { valeur(m); Spacer(); provenance(m) }
                    VStack(alignment: .leading, spacing: 2) { valeur(m); provenance(m) }
                }
            }
        }
    }

    private func valeur(_ m: Mesure) -> some View {
        Text(Textes.valeur(m.valeur, grandeur)).font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(Color(Palette.texte))
    }

    private func provenance(_ m: Mesure) -> some View {
        Text("\(m.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())), \(Textes.nom(m.source).lowercased())")
            .font(.subheadline).monospacedDigit().foregroundStyle(Color(Palette.texteDoux))
    }

    private var graphique: some View {
        let sures = mesures.filter { !incertaines.contains($0.id) }
        let segments = Courbe.segments(sures.map { (date: $0.date, valeur: $0.valeur) }, trou: trou)
        return Chart {
            ForEach(reperes, id: \.nom) { r in
                RuleMark(y: .value("Seuil", r.valeur))
                    .foregroundStyle(Color(r.couleur))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text(r.nom).font(.caption.weight(.medium)).foregroundStyle(Color(r.couleur))
                    }
            }
            ForEach(Array(segments.enumerated()), id: \.offset) { i, s in
                ForEach(s, id: \.date) { p in
                    LineMark(x: .value("Date", p.date), y: .value("Valeur", p.valeur), series: .value("Partie", i))
                        .foregroundStyle(Color(Palette.marque))
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
                if s.count == 1 {
                    PointMark(x: .value("Date", s[0].date), y: .value("Valeur", s[0].valeur)).foregroundStyle(Color(Palette.marque)).symbolSize(34)
                }
            }
            ForEach(mesures.filter { incertaines.contains($0.id) }) { m in
                PointMark(x: .value("Date", m.date), y: .value("Valeur", m.valeur))
                    .symbol(.circle.strokeBorder(lineWidth: 2))
                    .foregroundStyle(Color(Palette.texteDoux))
            }
            if let m = choisie {
                RuleMark(x: .value("Date", m.date)).foregroundStyle(Color(Palette.texteDoux)).lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Date", m.date), y: .value("Valeur", m.valeur)).foregroundStyle(Color(Palette.marque)).symbolSize(144)
            }
        }
        .chartYScale(domain: domaine)
        .chartXSelection(value: $choix)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(Color(Palette.trait))
                AxisValueLabel(format: periode == .an || periode == .tout ? .dateTime.month(.abbreviated) : .dateTime.day().month(.abbreviated))
                    .foregroundStyle(Color(Palette.texteDoux))
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(Color(Palette.trait))
                AxisValueLabel {
                    if let d = v.as(Double.self) { Text(Textes.nombre(d, max: 1)).monospacedDigit().foregroundStyle(Color(Palette.texteDoux)) }
                }
            }
        }
        .accessibilityLabel(resume)
    }

    private var resume: String {
        let v = mesures.map(\.valeur)
        guard let a = v.min(), let b = v.max(), let d = mesures.last else { return "Courbe vide" }
        return "\(Textes.nom(grandeur)), \(mesures.count) mesures, de \(Textes.valeur(a, grandeur)) à \(Textes.valeur(b, grandeur)), dernière \(Textes.valeur(d.valeur, grandeur)) \(Textes.age(d.date, long: true))"
    }
}

struct ChoixPeriode: View {
    @Binding var periode: Periode
    var body: some View {
        Picker("Période", selection: $periode) { ForEach(Periode.allCases, id: \.self) { Text($0.rawValue) } }
            .pickerStyle(.segmented)
    }
}
