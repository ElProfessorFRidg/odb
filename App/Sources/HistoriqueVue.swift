import SwiftUI
import VoltaCoeur

struct HistoriqueVue: View {
    enum Page { case trajets, batteries }
    @Environment(Appli.self) private var appli
    @Environment(Suivi.self) private var suivi
    @State private var choix: Page?
    @State private var saisie = false
    @State private var exporter = false

    /// Le carnet d'abord, dès que les trajets sont activés.
    private var page: Page { choix ?? (suivi.actif && ![.historique, .historiquePack].contains(appli.options.ecran) || [.trajets, .exportTrajets].contains(appli.options.ecran) ? .trajets : .batteries) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: F.s) {
                titre("Trajets", .trajets)
                titre("Batteries", .batteries)
                Spacer(minLength: 0)
                if page == .batteries {
                    BoutonRond(icone: "plus", nom: "Ajouter") { saisie = true }.surface(Capsule()).transition(.scale.combined(with: .opacity))
                } else if !suivi.trajets.isEmpty {
                    BoutonRond(icone: "square.and.arrow.up", nom: "Exporter les trajets") { exporter = true }.surface(Capsule()).transition(.scale.combined(with: .opacity))
                }
            }
            .frame(minHeight: F.xl)
            .padding(.leading, F.m).padding(.trailing, F.s).padding(.vertical, F.xxs)
            .sensoryFeedback(.selection, trigger: page)
            Group { if page == .trajets { CarnetVue() } else { BatteriesVue() } }.transition(.opacity).racine("Historique")
        }
        .background(Color(Palette.fond))
        .sheet(isPresented: $saisie) { SaisieVue() }
        .sheet(isPresented: $exporter) { ExportTrajetsVue() }
        .task { if appli.options.ecran == .exportTrajets { exporter = true } }
    }

    /// Deux titres côte à côte : celui de la page est allumé.
    private func titre(_ nom: String, _ p: Page) -> some View {
        Button { withAnimation(.snappy(duration: 0.3)) { choix = p } } label: {
            Text(nom).font(.system(.title, weight: .black).width(.expanded)).foregroundStyle(Color(p == page ? Palette.texte : Palette.texteDoux))
                .lineLimit(1).minimumScaleFactor(0.5).frame(minHeight: F.xl).contentShape(.rect)
        }
        .buttonStyle(Pression())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityAddTraits(p == page ? [.isSelected, .isHeader] : [])
    }
}

private struct BatteriesVue: View {
    @Environment(Appli.self) private var appli
    @Environment(Magasin.self) private var magasin
    @State private var grandeur = Grandeur.tension12V
    @State private var periode = Periode.mois
    @State private var modifiee: Mesure?

    var body: some View {
        let toutes = periode.garder(magasin.mesures.filter { $0.grandeur == grandeur })
        // En charge, la tension écraserait l'échelle : ces mesures restent dans la liste.
        let courbe = toutes.filter { magasin.etats12V[$0.id] != .enCharge }
        List {
            VStack(spacing: F.s) {
                Pastilles(titre: "Valeur", choix: [(.tension12V, "12 V"), (.charge, "Charge"), (.sante, "Santé"), (.temperature, "Temp.")], valeur: $grandeur)
                CourbeVue(mesures: courbe, grandeur: grandeur, periode: periode,
                          incertaines: Set(courbe.filter { magasin.etats12V[$0.id] == .incertaine }.map(\.id)), trou: grandeur == .tension12V ? 2.5 * 86400 : 5 * 86400)
                Pastilles(titre: "Période", choix: Periode.choix, valeur: $periode)
            }
            .listRowInsets(EdgeInsets(top: F.xxs, leading: F.s, bottom: F.s, trailing: F.s))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            ForEach(parMois(toutes), id: \.mois) { bloc in
                Section {
                    ForEach(bloc.mesures) { m in
                        // Seule la 12 V se saisit, donc se corrige.
                        Group {
                            if m.grandeur == .tension12V { Button { modifiee = m } label: { ligne(m) }.buttonStyle(.plain) } else { ligne(m) }
                        }
                        .swipeActions {
                            Button("Supprimer", systemImage: "trash", role: .destructive) { withAnimation { magasin.supprimer(m) } }
                        }
                    }
                } header: {
                    Text(bloc.mois.formatted(.dateTime.month(.wide).year()).capitalized).font(.large(.headline)).foregroundStyle(Color(Palette.texte))
                }
                .listRowBackground(Color(Palette.fond))
                .listRowSeparatorTint(Color(Palette.trait))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .sheet(item: $modifiee) { SaisieVue(mesure: $0) }
        .task { if appli.options.ecran == .historiquePack { grandeur = .charge } }
    }

    private func parMois(_ m: [Mesure]) -> [(mois: Date, mesures: [Mesure])] {
        Dictionary(grouping: m) { Calendar.current.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
            .map { (mois: $0.key, mesures: Array($0.value.reversed())) }.sorted { $0.mois > $1.mois }
    }

    private func ligne(_ m: Mesure) -> some View {
        let etat = magasin.etats12V[m.id]
        return HStack(spacing: F.s) {
            Pictogramme(nom: etat == .enCharge ? "bolt.fill" : etat == .incertaine ? "questionmark" : m.grandeur.icone,
                        couleur: etat == .incertaine ? Palette.texteDoux : etat == .enCharge ? Affichage12V.enCharge.encre : Palette.marque)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(m.date.formatted(.dateTime.weekday(.abbreviated).day())), \(m.date.formatted(date: .omitted, time: .shortened))").fontWeight(.medium).foregroundStyle(Color(Palette.texte))
                Text(Textes.nom(m.source) + (etat == .incertaine ? ", incertaine" : etat == .enCharge ? ", en charge" : "")).font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            Spacer()
            Valeur(texte: Textes.valeur(m.valeur, m.grandeur), police: .large(.headline), unite: .large(.caption)).foregroundStyle(Color(Palette.texte))
        }
        .frame(minHeight: 45)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
