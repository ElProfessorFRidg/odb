import SwiftUI
import VoltaCoeur

struct Detail12VVue: View {
    @Environment(Appli.self) private var appli
    @Environment(Magasin.self) private var magasin
    @State private var periode = Periode.mois
    @State private var remplacement = false

    var body: some View {
        @Bindable var magasin = magasin
        let a = Affichage12V(magasin.bilan), s = magasin.seuils
        ScrollView {
            VStack(spacing: F.s) {
                Pastilles(titre: "Période", choix: Periode.choix, valeur: $periode)
                CourbeVue(mesures: periode.garder(magasin.auRepos), grandeur: .tension12V, periode: periode, zones: [
                    (0, s.urgent, Color(Affichage12V.urgent.encre)), (s.urgent, s.faible, Color(Affichage12V.faible.encre)),
                    (s.faible, s.bonne, Color(Affichage12V.surveiller.encre)), (s.bonne, 20, Color(Affichage12V.bonne.encre)),
                ])
                Grille {
                    Tuile(nom: "État", valeur: a.mot) { Image(systemName: a.icone).font(.title2).symbolEffect(.bounce, value: a).foregroundStyle(Color(a.encre)).frame(height: F.l) }
                    let charge = magasin.bilan.derniereAuRepos.map { Batterie12V.chargeEstimee($0.valeur) }
                    Tuile(nom: "Charge", valeur: charge.map { "≈ \(Textes.nombre($0, max: 0)) %" } ?? "–") {
                        Anneau(part: (charge ?? 0) / 100, epaisseur: F.xxs) { EmptyView() }.frame(width: F.l)
                    }
                    tendance
                }
                Bloc {
                    Ligne(icone: "minus.plus.batteryblock.fill", nom: "Type", dessous: true) {
                        Picker("Type", selection: $magasin.carnet.type) {
                            Text("Inconnu").tag(Carnet.TypeBatterie.inconnu)
                            Text("Plomb").tag(Carnet.TypeBatterie.plomb)
                            Text("EFB").tag(Carnet.TypeBatterie.efb)
                            Text("AGM").tag(Carnet.TypeBatterie.agm)
                        }.labelsHidden().padding(.horizontal, -F.s)
                    }
                    Trait()
                    Button { remplacement = true } label: {
                        Ligne(icone: "calendar", nom: "Posée le", dessous: true) {
                            Text(magasin.carnet.pose?.formatted(date: .abbreviated, time: .omitted) ?? "Ajouter").foregroundStyle(Color(Palette.marque))
                        }
                    }.buttonStyle(.plain)
                }
                Text("Une tension normale ne prouve pas que la batterie est bonne.").font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            .padding(F.s)
        }
        .ecran("Batterie 12 V")
        .sheet(isPresented: $remplacement) { RemplacementVue() }
        .task { if appli.options.ecran == .remplacement { remplacement = true } }
    }

    @ViewBuilder private var tendance: some View {
        switch magasin.bilan.tendance {
        case .pasAssez(let n):
            Tuile(nom: "Tendance", valeur: "\(n)/\(magasin.seuils.joursTendance) j") {
                Anneau(part: Double(n) / Double(magasin.seuils.joursTendance), epaisseur: F.xxs) { EmptyView() }.frame(width: F.l)
            }
        case .mesuree(let v):
            Tuile(nom: "30 jours", valeur: abs(v) < 0.05 ? "Stable" : Textes.nombre(v, min: 1, max: 2) + " V",
                  icone: abs(v) < 0.05 ? "arrow.right" : v < 0 ? "arrow.down.right" : "arrow.up.right")
        }
    }
}

private struct RemplacementVue: View {
    @Environment(Magasin.self) private var magasin
    @Environment(\.dismiss) private var fermer
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Posée le", selection: $date, in: ...Date(), displayedComponents: .date).datePickerStyle(.graphical)
                    .listRowBackground(Color(Palette.surface))
                Section {} footer: { Text("La tendance repart de zéro à cette date. L’historique reste.") }
            }
            .formulaire("Pose de la batterie")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
                ToolbarItem(placement: .confirmationAction) {
                    // Le jour même compte en entier.
                    Button("Enregistrer") { magasin.carnet.remplacer(le: Calendar.current.startOfDay(for: date)); fermer() }
                }
            }
        }
        .onAppear { date = magasin.carnet.pose ?? Date() }
    }
}

struct DetailPackVue: View {
    @Environment(Magasin.self) private var magasin
    @Environment(Liaison.self) private var liaison
    @State private var periode = Periode.tout
    @State private var grandeur = Grandeur.sante

    var body: some View {
        let g = GrosseBatterie(seuils: magasin.seuils)
        ScrollView {
            VStack(spacing: F.s) {
                Pastilles(titre: "Valeur", choix: [(.sante, "Santé"), (.charge, "Charge"), (.energie, "Énergie"), (.temperature, "Temp.")], valeur: $grandeur)
                CourbeVue(mesures: periode.garder(magasin.mesures.filter { $0.grandeur == grandeur }), grandeur: grandeur, periode: periode,
                          repere: grandeur == .sante ? magasin.seuils.garantieSante : nil, trou: 10 * 86400)
                Pastilles(titre: "Période", choix: Periode.choix, valeur: $periode)
                Grille {
                    let sante = magasin.sante
                    Tuile(nom: "Santé (SOH)", valeur: sante.map { Textes.valeur($0, .sante) } ?? "–", age: age(.sante)) {
                        Anneau(part: (sante ?? 0) / 100, epaisseur: F.xxs) { EmptyView() }.frame(width: F.l)
                    }
                    Tuile(nom: "/ 10 000 km", valeur: g.perte(magasin.mesures).map { Textes.nombre(-$0) + " pts" } ?? "–", icone: "chart.line.downtrend.xyaxis")
                    Tuile(nom: "Écart cellules", valeur: g.ecartCellules(magasin.mesures).map { "\(Textes.nombre($0.ecart, max: 0)) mV" } ?? "–", icone: Grandeur.celluleMin.icone, age: age(.celluleMin))
                    Tuile(nom: "Charge (SOC)", valeur: lue(.charge) ?? "–", icone: Grandeur.charge.icone, age: age(.charge))
                    ForEach([Grandeur.energie, .temperature, .tensionPack, .courantPack, .kilometrage], id: \.self) { Tuile($0, lue($0), age: lue($0) == nil ? nil : age($0)) }
                }
                Text("Garantie : \(Textes.nombre(magasin.seuils.garantieSante)) %, \(Textes.compte(magasin.seuils.garantieAnnees, "an")) ou \(Textes.nombre(magasin.seuils.garantieKm)) km")
                    .font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            .padding(F.s)
        }
        .ecran("Grosse batterie")
    }

    /// Au-delà d'un jour, une valeur dit son âge.
    private func age(_ g: Grandeur) -> String? {
        magasin.derniere(g).flatMap { Date().timeIntervalSince($0.date) > 86400 ? Textes.age($0.date).replacingOccurrences(of: "il y a ", with: "") : nil }
    }

    private func lue(_ g: Grandeur) -> String? {
        liaison.manquantes.contains(g) ? nil : magasin.derniere(g).map { Textes.valeur($0.valeur, g) }
    }
}
