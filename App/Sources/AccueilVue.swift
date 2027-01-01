import Charts
import SwiftUI
import VoltaCoeur

struct AccueilVue: View {
    @Environment(Magasin.self) private var magasin
    @State private var saisie = false

    var body: some View {
        ScrollView {
            VStack(spacing: F.m) {
                Bloc12V(saisie: $saisie)
                VStack(spacing: F.m) {
                    if let m = magasin.aConfirmer { ConfirmationRepos(mesure: m) }
                    BlocPack()
                    if let a = magasin.alertes.first { DerniereAlerte(alerte: a) }
                    ActionBoitier()
                }
                .padding(.horizontal, F.m)
            }
            .padding(.bottom, F.m)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(Palette.fond))
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle("Accueil")
        .sheet(isPresented: $saisie) { SaisieVue() }
        .task { if magasin.options.ecran == .saisie { saisie = true } }
    }
}

/// La 12 V occupe tout le haut de l'écran, à la couleur de son statut.
private struct Bloc12V: View {
    @Environment(Magasin.self) private var magasin
    @Environment(\.dynamicTypeSize) private var taille
    @Binding var saisie: Bool

    private var affichage: Affichage12V { Affichage12V(magasin.bilan) }
    private var mesure: Mesure? { magasin.bilan.enCharge ? magasin.bilan.derniere : magasin.bilan.derniereAuRepos }

    var body: some View {
        let encre = Color(affichage.encre)
        VStack(alignment: .leading, spacing: F.s) {
            HStack {
                Label(magasin.boitier.texte, systemImage: magasin.boitier.icone).font(.subheadline.weight(.medium))
                Spacer()
                Button { saisie = true } label: {
                    Image(systemName: "plus").font(.title2.weight(.semibold)).frame(width: F.xl, height: F.xl).contentShape(.rect)
                }
                .accessibilityLabel("Saisir une tension")
                .padding(.trailing, -F.s)
            }
            NavigationLink(value: RacineVue.Destination.detail12V) { contenu }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(vocal)
                .accessibilityAddTraits(.isButton)
        }
        .foregroundStyle(encre)
        .padding(.horizontal, F.m)
        .padding(.bottom, F.m)
        .background {
            UnevenRoundedRectangle(bottomLeadingRadius: F.l, bottomTrailingRadius: F.l)
                .fill(Color(affichage.aplat))
                .padding(.top, -1000)
        }
        .animation(.snappy, value: affichage.mot)
    }

    private var contenu: some View {
        VStack(alignment: .leading, spacing: F.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text("Batterie 12 V").font(.headline)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.bold))
            }
            Label(affichage.mot, systemImage: affichage.icone).font(.title.weight(.bold))
            if let m = mesure {
                GrandChiffre(valeur: Textes.nombre(m.valeur, min: 1, max: 2), unite: "V")
                let quand = Textes.age(m.date)
                let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: F.xxs)) : AnyLayout(HStackLayout())
                d {
                    Text(magasin.bilan.enCharge ? "Mesurée \(quand)" : "Au repos, \(quand)")
                        .fontWeight(ancienne(m) ? .bold : .regular)
                    if !taille.isAccessibilitySize { Spacer() }
                    if !magasin.bilan.enCharge { Text("≈ \(Textes.nombre(Batterie12V.chargeEstimee(m.valeur), max: 0)) %").monospacedDigit() }
                }
                .font(.subheadline)
                if !taille.isAccessibilitySize {
                    MiniCourbe(points: magasin.regles.parJour(magasin.auRepos.filter { $0.date > Date().addingTimeInterval(-30 * 86400) }), couleur: Color(affichage.encre))
                        .frame(height: F.xl)
                }
                Text(Textes.tendance(magasin.bilan.tendance)).font(.subheadline)
            } else {
                Text("Aucune mesure").font(.title3).padding(.vertical, F.l)
            }
        }
        .contentShape(.rect)
    }

    private func ancienne(_ m: Mesure) -> Bool { Date().timeIntervalSince(m.date) > magasin.seuils.donneesAnciennes }

    private var vocal: String {
        guard let m = mesure else { return "Batterie 12 volts, aucune mesure" }
        return "Batterie 12 volts, \(affichage.mot.lowercased()), \(Textes.nombre(m.valeur, max: 2)) volts, mesurée \(Textes.age(m.date, long: true)). \(Textes.tendance(magasin.bilan.tendance))"
    }
}

/// Les 30 derniers jours, sans axes : la forme suffit ici, les valeurs sont dans le détail.
private struct MiniCourbe: View {
    let points: [(jour: Date, tension: Double)]
    let couleur: Color

    var body: some View {
        let s = Courbe.segments(points.map { (date: $0.jour, valeur: $0.tension) }, trou: 2 * 86400)
        let v = points.map(\.tension)
        let bas = min(v.min() ?? 12, 12.3), haut = max(v.max() ?? 12.7, 12.7)
        Chart {
            ForEach(Array(s.enumerated()), id: \.offset) { i, segment in
                ForEach(segment, id: \.date) { p in
                    LineMark(x: .value("Jour", p.date), y: .value("Tension", p.valeur), series: .value("Partie", i))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
            }
            if let d = s.last?.last { PointMark(x: .value("Jour", d.date), y: .value("Tension", d.valeur)).symbolSize(89) }
        }
        .foregroundStyle(couleur)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: (bas - 0.05)...(haut + 0.05))
        .accessibilityHidden(true)
    }
}

private struct ConfirmationRepos: View {
    @Environment(Magasin.self) private var magasin
    let mesure: Mesure

    var body: some View {
        VStack(alignment: .leading, spacing: F.s) {
            Text("\(Textes.volts(mesure.valeur)) à \(mesure.date.formatted(date: .omitted, time: .shortened)). Voiture à l’arrêt depuis plus de 2 h ?")
                .font(.body.weight(.semibold)).foregroundStyle(Color(Palette.texte))
            HStack(spacing: F.s) {
                Button("Oui") { withAnimation(.snappy) { magasin.confirmer(mesure, .arretConfirme) } }.buttonStyle(BoutonPrincipal())
                Button("Non") { withAnimation(.snappy) { magasin.confirmer(mesure, .arretRecent) } }.buttonStyle(BoutonSecondaire())
            }
        }
        .padding(F.m)
        .background(Color(Palette.surface), in: .rect(cornerRadius: F.m))
    }
}

private struct BlocPack: View {
    @Environment(Magasin.self) private var magasin
    @Environment(\.dynamicTypeSize) private var taille

    var body: some View {
        NavigationLink(value: RacineVue.Destination.detailPack) {
            VStack(alignment: .leading, spacing: F.s) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Grosse batterie").font(.headline)
                    Spacer()
                    if let c = magasin.derniere(.charge) {
                        Text(Textes.age(c.date)).font(.subheadline)
                            .foregroundStyle(Color(Palette.texteDoux))
                    }
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Color(Palette.texteDoux))
                }
                if let c = magasin.derniere(.charge) {
                    let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: F.s)) : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: F.m))
                    d {
                        GrandChiffre(valeur: Textes.nombre(c.valeur, max: 0), unite: "%", taille: F.xl).foregroundStyle(Color(Palette.marque))
                        if !taille.isAccessibilitySize { Spacer(minLength: 0) }
                        petit("Énergie", magasin.derniere(.energie).map { Textes.valeur($0.valeur, .energie) })
                        petit("Santé", magasin.sante.map { Textes.valeur($0, .sante) })
                    }
                    JaugeBatterie(niveau: c.valeur)
                    if !magasin.manquantes.isEmpty {
                        Label("Lecture partielle", systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(Color(Palette.texteDoux))
                    }
                } else {
                    Text("Aucun relevé").foregroundStyle(Color(Palette.texteDoux)).frame(minHeight: F.xl)
                }
            }
            .foregroundStyle(Color(Palette.texte))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private func petit(_ nom: String, _ valeur: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(nom).font(.subheadline).foregroundStyle(Color(Palette.texteDoux))
            Text(valeur ?? "Non lue").font(.title3.weight(.semibold)).monospacedDigit()
        }
    }
}

private struct DerniereAlerte: View {
    let alerte: Alerte
    var body: some View {
        NavigationLink(value: RacineVue.Destination.alertes) {
            LigneAlerte(alerte: alerte).contentShape(.rect)
        }.buttonStyle(.plain)
    }
}

struct LigneAlerte: View {
    let alerte: Alerte
    var body: some View {
        let t = Textes.alerte(alerte)
        HStack(alignment: .firstTextBaseline, spacing: F.s) {
            Image(systemName: alerte.affichage.icone).foregroundStyle(Color(alerte.affichage.encre))
            VStack(alignment: .leading, spacing: 2) {
                Text(t.corps).foregroundStyle(Color(Palette.texte))
                Text("Alerte envoyée \(Textes.age(alerte.date))").font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: F.xl)
        .accessibilityElement(children: .combine)
    }
}

struct AlertesVue: View {
    @Environment(Magasin.self) private var magasin
    var body: some View {
        ScrollView {
            if magasin.alertes.isEmpty {
                ContentUnavailableView("Aucune alerte", systemImage: "bell")
            } else {
                Groupe { ForEach(magasin.alertes) { LigneAlerte(alerte: $0) } }.padding(F.m)
            }
        }
        .background(Color(Palette.fond))
        .navigationTitle("Alertes")
        .navigationBarTitleDisplayMode(.inline)
    }
}
