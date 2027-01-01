import SwiftUI
import VoltaCoeur

struct Detail12VVue: View {
    @Environment(Magasin.self) private var magasin
    @State private var periode = Periode.mois
    @State private var remplacement = false

    var body: some View {
        @Bindable var magasin = magasin
        let a = Affichage12V(magasin.bilan)
        let s = magasin.seuils
        ScrollView {
            VStack(alignment: .leading, spacing: F.m) {
                Label(a.mot, systemImage: a.icone).font(.title.weight(.bold)).foregroundStyle(Color(a.encre))
                ChoixPeriode(periode: $periode)
                CourbeVue(mesures: periode.garder(magasin.auRepos), grandeur: .tension12V, periode: periode, reperes: [
                    (s.bonne, "À surveiller sous \(Textes.volts(s.bonne))", Affichage12V.surveiller.encre),
                    (s.faible, "Faible sous \(Textes.volts(s.faible))", Affichage12V.faible.encre),
                    (s.urgent, "Urgent sous \(Textes.volts(s.urgent))", Affichage12V.urgent.encre),
                ])
                Groupe {
                    if let m = magasin.bilan.derniereAuRepos {
                        LigneValeur(nom: "Charge estimée", valeur: "≈ \(Textes.nombre(Batterie12V.chargeEstimee(m.valeur), max: 0)) %")
                        Separateur()
                    }
                    LigneValeur(nom: "Tendance", valeur: tendance)
                }
                Groupe(titre: "Carnet") {
                    if let p = magasin.carnet.pose {
                        LigneValeur(nom: "Posée le", valeur: p.formatted(date: .long, time: .omitted))
                        Separateur()
                    }
                    HStack {
                        Text("Type").foregroundStyle(Color(Palette.texte))
                        Spacer()
                        Picker("Type", selection: $magasin.carnet.type) {
                            Text("Je ne sais pas").tag(Carnet.TypeBatterie.inconnu)
                            Text("Plomb").tag(Carnet.TypeBatterie.plomb)
                            Text("EFB").tag(Carnet.TypeBatterie.efb)
                            Text("AGM").tag(Carnet.TypeBatterie.agm)
                        }.labelsHidden()
                    }.frame(minHeight: F.xl)
                    Separateur()
                    Button("J’ai changé la batterie") { remplacement = true }
                        .frame(maxWidth: .infinity, minHeight: F.xl, alignment: .leading)
                }
                Text("Une tension normale ne prouve pas que la batterie est bonne. Un test en garage reste plus sûr.")
                    .font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            .padding(F.m)
        }
        .background(Color(Palette.fond))
        .navigationTitle("Batterie 12 V")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $remplacement) { RemplacementVue() }
    }

    private var tendance: String {
        if case .pasAssez(let n) = magasin.bilan.tendance { return "Pas assez de données, \(n) jours sur \(magasin.seuils.joursTendance)" }
        return Textes.tendance(magasin.bilan.tendance)
    }
}

private struct RemplacementVue: View {
    @Environment(Magasin.self) private var magasin
    @Environment(\.dismiss) private var fermer
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Posée le", selection: $date, in: ...Date(), displayedComponents: .date).frame(minHeight: F.l)
                Section {} footer: { Text("La tendance repart de zéro. L’historique reste.") }
            }
            .scrollContentBackground(.hidden)
            .background(Color(Palette.fond))
            .navigationTitle("Nouvelle batterie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer") { magasin.carnet.remplacer(le: date); fermer() } }
            }
        }
        .presentationDetents([.medium])
    }
}

struct DetailPackVue: View {
    @Environment(Magasin.self) private var magasin
    @State private var periode = Periode.tout

    var body: some View {
        let g = GrosseBatterie(seuils: magasin.seuils)
        let s = magasin.seuils
        ScrollView {
            VStack(alignment: .leading, spacing: F.m) {
                Text("Santé (SOH)").font(.title2.weight(.bold)).foregroundStyle(Color(Palette.texte)).accessibilityAddTraits(.isHeader)
                ChoixPeriode(periode: $periode)
                CourbeVue(mesures: periode.garder(magasin.mesures.filter { $0.grandeur == .sante }), grandeur: .sante, periode: periode,
                          reperes: [(s.garantieSante, "Garantie : \(Textes.nombre(s.garantieSante)) %, \(s.garantieAnnees) ans ou \(Textes.nombre(s.garantieKm)) km", Affichage12V.surveiller.encre)],
                          trou: 10 * 86400)
                Groupe {
                    LigneValeur(nom: "Médiane sur 30 jours", valeur: g.sante(magasin.mesures).map { Textes.valeur($0, .sante) } ?? "Pas assez de données")
                    Separateur()
                    LigneValeur(nom: "Perte par 10 000 km", valeur: g.perte(magasin.mesures).map { Textes.nombre($0) + " points" } ?? "Pas assez de données")
                }
                Groupe(titre: "Dernier relevé") {
                    ligne(.charge, detail: "SOC")
                    ligne(.energie)
                    ligne(.temperature)
                    ligne(.tensionPack)
                    ligne(.courantPack)
                    if let e = g.ecartCellules(magasin.mesures) {
                        LigneValeur(nom: "Écart entre cellules", valeur: "\(Textes.nombre(e.ecart, max: 0)) mV")
                        Separateur()
                    }
                    ligne(.kilometrage, dernier: true)
                }
            }
            .padding(F.m)
        }
        .background(Color(Palette.fond))
        .navigationTitle("Grosse batterie")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func ligne(_ x: Grandeur, detail: String? = nil, dernier: Bool = false) -> some View {
        LigneValeur(nom: Textes.nom(x), detail: detail,
                    valeur: magasin.manquantes.contains(x) ? "Non lue" : magasin.derniere(x).map { Textes.valeur($0.valeur, x) } ?? "Non lue")
        if !dernier { Separateur() }
    }
}
