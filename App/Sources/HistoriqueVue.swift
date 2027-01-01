import SwiftUI
import VoltaCoeur

struct HistoriqueVue: View {
    @Environment(Magasin.self) private var magasin
    @State private var grosse = false
    @State private var grandeur = Grandeur.charge
    @State private var periode = Periode.mois
    @State private var modifiee: Mesure?

    private var g: Grandeur { grosse ? grandeur : .tension12V }
    private var liste: [Mesure] { periode.garder(magasin.mesures.filter { $0.grandeur == g }) }

    var body: some View {
        let toutes = liste
        // En charge, la tension écraserait l'échelle : ces mesures restent dans la liste.
        let courbe = toutes.filter { magasin.etats12V[$0.id] != .enCharge }
        List {
            Section {
                VStack(alignment: .leading, spacing: F.s) {
                    Picker("Batterie", selection: $grosse) { Text("12 V").tag(false); Text("Grosse batterie").tag(true) }.pickerStyle(.segmented)
                    if grosse {
                        Picker("Valeur", selection: $grandeur) {
                            ForEach([Grandeur.charge, .sante, .energie, .temperature], id: \.self) { Text(Textes.nom($0)) }
                        }.pickerStyle(.segmented)
                    }
                    ChoixPeriode(periode: $periode)
                    CourbeVue(mesures: courbe, grandeur: g, periode: periode,
                              incertaines: Set(courbe.filter { magasin.etats12V[$0.id] == .incertaine }.map(\.id)), trou: grosse ? 5 * 86400 : 2.5 * 86400)
                        .padding(.top, F.xs)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            ForEach(parMois(toutes), id: \.mois) { bloc in
                Section(bloc.mois.formatted(.dateTime.month(.wide).year())) {
                    ForEach(bloc.mesures) { m in
                        Button { modifiee = m } label: { ligne(m) }
                            .disabled(m.grandeur != .tension12V)
                            .swipeActions {
                                Button("Supprimer", role: .destructive) { withAnimation { magasin.supprimer(m) } }
                            }
                    }
                }
                .listRowBackground(Color(Palette.surface))
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(Palette.fond))
        .navigationTitle("Historique")
        .sheet(item: $modifiee) { SaisieVue(mesure: $0) }
        .safeAreaInset(edge: .bottom) {
            if let m = magasin.supprimee {
                HStack {
                    Text("Mesure supprimée")
                    Spacer()
                    Button("Annuler") { withAnimation { magasin.annulerSuppression() } }.fontWeight(.semibold).frame(minHeight: F.xl)
                }
                .padding(.horizontal, F.m)
                .background(Color(Palette.surface))
                .overlay(alignment: .top) { Separateur() }
                .task(id: m.id) {
                    try? await Task.sleep(for: .seconds(8))
                    if !Task.isCancelled { withAnimation { magasin.oublierSuppression() } }
                }
            }
        }
        .task { if magasin.options.ecran == .historiquePack { grosse = true } }
    }

    private func parMois(_ m: [Mesure]) -> [(mois: Date, mesures: [Mesure])] {
        Dictionary(grouping: m) { Calendar.current.dateInterval(of: .month, for: $0.date)!.start }
            .map { (mois: $0.key, mesures: Array($0.value.reversed())) }.sorted { $0.mois > $1.mois }
    }

    private func ligne(_ m: Mesure) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(m.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())).foregroundStyle(Color(Palette.texte))
                Text(Textes.nom(m.source) + etat(m)).font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            Spacer()
            Text(Textes.valeur(m.valeur, m.grandeur)).fontWeight(.semibold).monospacedDigit().foregroundStyle(Color(Palette.texte))
        }
        .frame(minHeight: F.l)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func etat(_ m: Mesure) -> String {
        switch magasin.etats12V[m.id] {
        case .repos: ", au repos"
        case .incertaine: ", incertaine"
        case .enCharge: ", en charge"
        case nil: ""
        }
    }
}
