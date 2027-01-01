import SwiftUI
import VoltaCoeur

struct HistoriqueVue: View {
    @Environment(Appli.self) private var appli
    @Environment(Magasin.self) private var magasin
    @State private var grandeur = Grandeur.tension12V
    @State private var periode = Periode.mois
    @State private var modifiee: Mesure?
    @State private var saisie = false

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
            .listRowInsets(EdgeInsets(top: F.s, leading: F.s, bottom: F.s, trailing: F.s))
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
                    Text(bloc.mois.formatted(.dateTime.month(.wide).year()).capitalized).font(.headline).foregroundStyle(Color(Palette.texte))
                }
                .listRowBackground(Color(Palette.fond))
                .listRowSeparatorTint(Color(Palette.trait))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .ecran("Historique")
        .toolbar { Button("Ajouter", systemImage: "plus") { saisie = true } }
        .sheet(item: $modifiee) { SaisieVue(mesure: $0) }
        .sheet(isPresented: $saisie) { SaisieVue() }
        .overlay(alignment: .bottom) { annulation }
        .task { if appli.options.ecran == .historiquePack { grandeur = .charge } }
    }

    @ViewBuilder private var annulation: some View {
        if let m = magasin.supprimee {
            HStack {
                Text("Mesure supprimée").foregroundStyle(Color(Palette.texte))
                Spacer()
                Button("Annuler") { withAnimation { magasin.annulerSuppression() } }.fontWeight(.bold).frame(minHeight: F.xl)
            }
            .padding(.horizontal, F.m)
            .background(Color(Palette.relief), in: .capsule)
            .padding(F.s)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: m.id) {
                try? await Task.sleep(for: .seconds(13))
                if !Task.isCancelled { withAnimation { magasin.oublierSuppression() } }
            }
        }
    }

    private func parMois(_ m: [Mesure]) -> [(mois: Date, mesures: [Mesure])] {
        Dictionary(grouping: m) { Calendar.current.dateInterval(of: .month, for: $0.date)?.start ?? $0.date }
            .map { (mois: $0.key, mesures: Array($0.value.reversed())) }.sorted { $0.mois > $1.mois }
    }

    private func ligne(_ m: Mesure) -> some View {
        let etat = magasin.etats12V[m.id]
        return HStack(spacing: F.s) {
            Image(systemName: etat == .enCharge ? "bolt.fill" : etat == .incertaine ? "questionmark.circle" : m.grandeur.icone)
                .foregroundStyle(Color(etat == .incertaine ? Palette.texteDoux : etat == .enCharge ? Affichage12V.enCharge.encre : Palette.marque)).frame(width: F.l)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(m.date.formatted(.dateTime.weekday(.abbreviated).day())), \(m.date.formatted(date: .omitted, time: .shortened))").foregroundStyle(Color(Palette.texte))
                Text(Textes.nom(m.source) + (etat == .incertaine ? ", incertaine" : etat == .enCharge ? ", en charge" : "")).font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            Spacer()
            Text(Textes.valeur(m.valeur, m.grandeur)).font(.body.weight(.bold)).monospacedDigit().foregroundStyle(Color(Palette.texte))
        }
        .frame(minHeight: 45)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
