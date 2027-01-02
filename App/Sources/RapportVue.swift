import Charts
import PDFKit
import SwiftUI
import VoltaCoeur

/// Le rapport d'une page, au format A4, à donner à un garage.
@MainActor
struct RapportPDF: Identifiable {
    let id = UUID()
    let url: URL
    private static let page = CGRect(x: 0, y: 0, width: 595, height: 842)

    init?(_ m: Magasin) {
        url = URL.temporaryDirectory.appending(path: "Volta 208 \(Date().formatted(.iso8601.year().month().day())).pdf")
        let rendu = ImageRenderer(content: RapportVue(magasin: m).frame(width: Self.page.width, height: Self.page.height)
            .environment(\.colorScheme, .light).environment(\.locale, Locale(identifier: "fr_FR")).environment(\.dynamicTypeSize, .medium))
        var page = Self.page
        guard let pdf = CGContext(url as CFURL, mediaBox: &page, nil) else { return nil }
        rendu.render { _, dessiner in
            pdf.beginPDFPage(nil)
            dessiner(pdf)
            pdf.endPDFPage()
        }
        pdf.closePDF()
    }
}

struct RapportApercuVue: View {
    let rapport: RapportPDF
    @Environment(\.dismiss) private var fermer
    var body: some View {
        NavigationStack {
            Page(url: rapport.url)
                .ecran("Rapport")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Fermer") { fermer() } }
                    ToolbarItem(placement: .confirmationAction) { ShareLink(item: rapport.url) }
                }
        }
    }

    private struct Page: UIViewRepresentable {
        let url: URL
        func makeUIView(context: Context) -> PDFView {
            let v = PDFView()
            (v.document, v.autoScales, v.backgroundColor) = (PDFDocument(url: url), true, .clear)
            return v
        }
        func updateUIView(_: PDFView, context: Context) {}
    }
}

/// Toujours en clair, pour l'impression.
private struct RapportVue: View {
    let magasin: Magasin

    private func c(_ t: Teinte) -> Color {
        Color(red: Double(t.clair >> 16 & 0xFF) / 255, green: Double(t.clair >> 8 & 0xFF) / 255, blue: Double(t.clair & 0xFF) / 255)
    }

    var body: some View {
        let b = magasin.bilan, a = Affichage12V(b), g = GrosseBatterie(seuils: magasin.seuils)
        VStack(alignment: .leading, spacing: F.m) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: F.xxs) {
                    Text("Batteries de la e-208").font(.large(21))
                    Text(Date().formatted(date: .long, time: .omitted)).fontWeight(.medium)
                }
                Spacer()
                Voiture(niveau: magasin.derniere(.charge)?.valeur, statut: Color(a.encre.sombre)).frame(width: 144)
            }
            .foregroundStyle(c(Palette.surMarque))
            .padding(.horizontal, F.m).padding(.vertical, F.s)
            .background(c(Palette.marqueVive), in: .rect(cornerRadius: F.m))
            if magasin.demo { Text("Données de démonstration").font(.headline).foregroundStyle(c(Affichage12V.urgent.encre)) }

            bloc("Batterie 12 V", [
                ("État", a.mot), (date("Au repos", b.derniereAuRepos), b.derniereAuRepos.map { Textes.volts($0.valeur) } ?? "–"),
                ("Charge", b.derniereAuRepos.map { "≈ \(Textes.nombre(Batterie12V.chargeEstimee($0.valeur), max: 0)) %" } ?? "–"),
                ("30 jours", { if case .mesuree(let v) = b.tendance { return abs(v) < 0.05 ? "Stable" : Textes.nombre(v, min: 1, max: 2) + " V" } else { return "–" } }()),
                ("Posée le", magasin.carnet.pose?.formatted(.dateTime.day().month().year()) ?? "–"),
            ])
            graphe(magasin.regles.parJour(magasin.auRepos).filter { $0.jour > Date().addingTimeInterval(-90 * 86400) }.map { (date: $0.jour, valeur: $0.tension) },
                   "Tension au repos, 90 jours (V)", trou: 2 * 86400, repere: magasin.seuils.faible, nom: "Faible")

            bloc("Grosse batterie", [
                (date("Santé", magasin.derniere(.sante)), magasin.sante.map { Textes.valeur($0, .sante) } ?? "–"), ("Perte / 10 000 km", g.perte(magasin.mesures).map { Textes.nombre($0) + " pts" } ?? "–"),
                ("Écart cellules", g.ecartCellules(magasin.mesures).map { "\(Textes.nombre($0.ecart, max: 0)) mV" } ?? "–"),
                (date("Charge", magasin.derniere(.charge)), magasin.derniere(.charge).map { Textes.valeur($0.valeur, .charge) } ?? "–"),
                (date("Kilométrage", magasin.derniere(.kilometrage)), magasin.derniere(.kilometrage).map { Textes.valeur($0.valeur, .kilometrage) } ?? "–"),
            ])
            graphe(magasin.mesures.filter { $0.grandeur == .sante }.map { (date: $0.date, valeur: $0.valeur) }, "Santé calculée par la voiture (%)", trou: 30 * 86400,
                   repere: magasin.seuils.garantieSante, nom: "Garantie")
            Spacer(minLength: 0)
            Text("Relevés faits sur la prise diagnostic, en lecture seule. La tension au repos ne remplace pas un test de la 12 V en charge. Formules : EscoEvObdScanner, Esa Pelttari, CC BY 4.0. Volta 208 \(ReglagesVue.version).")
                .fixedSize(horizontal: false, vertical: true)
                .font(.system(size: 9)).foregroundStyle(c(Palette.texteDoux))
        }
        .font(.system(size: 12))
        .foregroundStyle(c(Palette.texte))
        .padding(F.l)
        .background(.white)
    }

    /// Le jour de la mesure, si ce n'est pas celui du rapport.
    private func date(_ nom: String, _ m: Mesure?) -> String {
        m.flatMap { Calendar.current.isDateInToday($0.date) ? nil : "\(nom), \($0.date.formatted(.dateTime.day().month(.abbreviated)))" } ?? nom
    }

    private func bloc(_ titre: String, _ v: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: F.xs) {
            Text(titre).font(.large(15)).foregroundStyle(c(Palette.marque))
            HStack(alignment: .top) {
                ForEach(v, id: \.0) { nom, valeur in
                    VStack(alignment: .leading, spacing: 2) {
                        Valeur(texte: valeur, police: .large(14), unite: .large(9), douce: c(Palette.texteDoux))
                        Text(nom).font(.system(size: 10)).foregroundStyle(c(Palette.texteDoux))
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(F.s)
            .background(c(Palette.fond), in: .rect(cornerRadius: F.s))
        }
    }

    private func graphe(_ p: [(date: Date, valeur: Double)], _ titre: String, trou: TimeInterval, repere: Double, nom: String) -> some View {
        let v = p.map(\.valeur) + [repere]
        let s = Courbe.segments(p, trou: trou)
        return VStack(alignment: .leading, spacing: F.xxs) {
            Text(titre).font(.system(size: 10)).foregroundStyle(c(Palette.texteDoux))
            Chart {
                RuleMark(y: .value("Repère", repere)).foregroundStyle(c(Affichage12V.urgent.encre)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .leading) { Text(nom).font(.system(size: 9)).foregroundStyle(c(Affichage12V.urgent.encre)) }
                ForEach(Array(s.enumerated()), id: \.offset) { i, seg in
                    ForEach(seg, id: \.date) { LineMark(x: .value("Date", $0.date), y: .value("Valeur", $0.valeur), series: .value("Partie", i)).foregroundStyle(c(Palette.marque)) }
                }
            }
            .chartYScale(domain: ((v.min() ?? 0) - 0.2)...((v.max() ?? 1) + 0.2))
            // Le dernier mois garde la place de son nom.
            .chartXScale(range: .plotDimension(endPadding: 26))
            .frame(height: 178)
        }
    }
}
