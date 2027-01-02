import SwiftUI
import VoltaCoeur

extension Trajet {
    /// « sam. 2, 08:12 – 08:34 ».
    var horaires: String {
        let h = Date.FormatStyle.dateTime.hour().minute()
        return "\(debut.formatted(.dateTime.weekday(.abbreviated).day())), \(debut.formatted(h)) – \((fin ?? debut).formatted(h))"
    }
}

/// La forme du trajet, du départ à l'arrivée. Un passage sans GPS reste vide.
struct Vignette: View {
    let trace: [[Position]]

    var body: some View {
        Canvas { c, t in
            let p = trace.joined()
            guard let a = p.first, let o = p.map(\.longitude).min(), let e = p.map(\.longitude).max(), let s = p.map(\.latitude).min(), let n = p.map(\.latitude).max() else { return }
            let k = cos(a.latitude * .pi / 180), m = CGFloat(7)
            let echelle = min((t.width - 2 * m) / max((e - o) * k, 1e-5), (t.height - 2 * m) / max(n - s, 1e-5))
            func point(_ q: Position) -> CGPoint {
                CGPoint(x: t.width / 2 + (q.longitude - (o + e) / 2) * k * echelle, y: t.height / 2 - (q.latitude - (s + n) / 2) * echelle)
            }
            for m in trace where m.count > 1 {
                c.stroke(Path { $0.addLines(m.map(point)) }, with: .color(Color(Palette.marque)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            if let b = trace.last?.last {
                let f = point(b)
                c.fill(Path(ellipseIn: CGRect(x: f.x - 3.5, y: f.y - 3.5, width: 7, height: 7)), with: .color(Color(Palette.texte)))
            }
        }
        .background(Color(Palette.relief), in: .rect(cornerRadius: F.s, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct LigneTrajet: View {
    @Environment(Suivi.self) private var suivi
    let trajet: Trajet
    /// Sur l'accueil : plus basse, avec un chevron.
    var seul = false
    @Environment(\.dynamicTypeSize) private var taille

    private var titre: String? {
        let (a, b) = (suivi.nom(trajet.depart), suivi.nom(trajet.arrivee))
        return a == nil && b == nil ? nil : "\(a ?? "…") → \(b ?? "…")"
    }

    var body: some View {
        let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: F.xxs)) : AnyLayout(HStackLayout(spacing: F.s))
        d {
            Vignette(trace: trajet.trace).frame(width: seul ? 45 : F.xl, height: seul ? 45 : F.xl)
            VStack(alignment: .leading, spacing: 2) {
                Text(titre ?? trajet.horaires).fontWeight(.semibold).foregroundStyle(Color(Palette.texte)).lineLimit(2).minimumScaleFactor(0.8)
                HStack(spacing: F.xxs) {
                    if trajet.debutManque || trajet.finManquee { Image(systemName: "scissors").accessibilityLabel(trajet.debutManque ? "Début manqué" : "Fin manquée") }
                    Text(titre == nil ? Textes.duree(trajet.duree) : trajet.horaires).lineLimit(1).minimumScaleFactor(0.8)
                }
                .font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            if !taille.isAccessibilitySize { Spacer(minLength: 0) }
            VStack(alignment: taille.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                Valeur(texte: Textes.distance(trajet.bilan.distance), police: .large(.headline), unite: .large(.caption)).foregroundStyle(Color(Palette.texte))
                if titre != nil { Text(Textes.duree(trajet.duree)).font(.footnote).foregroundStyle(Color(Palette.texteDoux)) }
            }
            .layoutPriority(1)
            if seul, !taille.isAccessibilitySize { Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Color(Palette.texteDoux)).accessibilityHidden(true) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trajet")
    }
}

/// « C'était la e-208 ? » Posée seulement quand le détecteur hésite.
struct QuestionTrajet: View {
    @Environment(Suivi.self) private var suivi
    let trajet: Trajet

    var body: some View {
        VStack(alignment: .leading, spacing: F.s) {
            LigneTrajet(trajet: trajet)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: F.xs) { question; Spacer(minLength: 0); boutons(court: true) }
                VStack(alignment: .leading, spacing: F.s) { question; HStack(spacing: F.xs) { boutons(court: false) } }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("questionTrajet")
    }

    private var question: some View { Text("Dans la e-208 ?").font(.headline.weight(.bold)).foregroundStyle(Color(Palette.texte)) }

    @ViewBuilder private func boutons(court: Bool) -> some View {
        Button("Oui") { withAnimation(.snappy) { suivi.confirmer(trajet, true) } }.buttonStyle(BoutonPlein(court: court))
        Button("Non") { withAnimation(.snappy) { suivi.confirmer(trajet, false) } }.buttonStyle(BoutonDoux(court: court))
    }
}

/// Le trajet en cours. Rien à faire : il s'arrête tout seul.
struct CarteEnRoute: View {
    @Environment(Suivi.self) private var suivi
    let trajet: Trajet

    var body: some View {
        HStack(spacing: F.s) {
            if suivi.attendLeDepart {
                Label { Text("Prêt à rouler").font(.headline.weight(.bold)) } icon: { Image(systemName: "location.fill").foregroundStyle(Color(Palette.marque)).symbolEffect(.pulse) }
            } else {
                Valeur(texte: suivi.vitesse.map(Textes.vitesse) ?? "– km/h", police: .large(42), unite: .large(.footnote)).contentTransition(.numericText())
                    .animation(.snappy, value: suivi.vitesse)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Valeur(texte: Textes.distance(trajet.bilan.distance), police: .large(.headline), unite: .large(.caption))
                    TimelineView(.periodic(from: trajet.debut, by: 60)) { t in
                        Text(Textes.duree(max(0, t.date.timeIntervalSince(trajet.debut)))).font(.footnote).foregroundStyle(Color(Palette.texteDoux))
                    }
                }
                .layoutPriority(1)
            }
            if suivi.attendLeDepart { Spacer(minLength: 0) }
            BoutonRond(icone: "stop.fill", nom: "Terminer le trajet") { suivi.terminer() }.background(Color(Palette.relief), in: .circle)
        }
        .foregroundStyle(Color(Palette.texte))
        .padding(.leading, F.xs)
        .carte(F.s)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("enRoute")
    }
}

/// Ce qui manque pour qu'un trajet démarre tout seul, et le seul geste qui débloque.
struct AccesPosition: View {
    @Environment(Suivi.self) private var suivi
    @Environment(\.openURL) private var ouvrir

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: F.xs) { texte; Spacer(minLength: 0); bouton.buttonStyle(BoutonPlein(court: true)) }
            VStack(alignment: .leading, spacing: F.s) { texte; bouton.buttonStyle(BoutonPlein()) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .carte(F.s)
    }

    private var texte: some View {
        Label { Text(mot).font(.body.weight(.semibold)).foregroundStyle(Color(Palette.texte)) } icon: {
            Image(systemName: "location.slash.fill").foregroundStyle(Color(Palette.marque))
        }
        .padding(.leading, F.xxs).frame(minHeight: F.xl)
    }

    private var mot: String {
        switch suivi.acces {
        case .refuse, .aDemander: "Position refusée"
        case .enUtilisation: "Choisis « Toujours »"
        case .approximatif: "Active la position exacte"
        case .toujours: ""
        }
    }

    private var bouton: some View {
        Button("Autoriser") {
            if suivi.acces == .aDemander { Task { await suivi.activer() } } else if let u = URL(string: UIApplication.openSettingsURLString) { ouvrir(u) }
        }
    }
}

/// Le carnet, mois par mois.
struct CarnetVue: View {
    @Environment(Suivi.self) private var suivi
    @Environment(\.dynamicTypeSize) private var taille

    var body: some View {
        List {
            Group {
                if suivi.bloque { AccesPosition() }
                if let t = suivi.enCours { CarteEnRoute(trajet: t) }
                if suivi.trajets.isEmpty, suivi.enCours == nil {
                    Vide(icone: "point.topleft.down.to.point.bottomright.curvepath.fill", texte: "Aucun trajet")
                    if !suivi.actif { Button("Activer les trajets") { Task { await suivi.activer() } }.buttonStyle(BoutonPlein()) }
                }
            }
            .listRowInsets(EdgeInsets(top: F.xxs, leading: F.s, bottom: F.xs, trailing: F.s))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            ForEach(parMois, id: \.mois) { bloc in
                Section {
                    ForEach(bloc.trajets) { t in
                        Group { if t.verdict == .aConfirmer { QuestionTrajet(trajet: t).padding(.vertical, F.xs) } else { LigneTrajet(trajet: t) } }
                            .swipeActions { Button("Supprimer", systemImage: "trash", role: .destructive) { withAnimation { suivi.supprimer(t) } } }
                    }
                } header: {
                    let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                    d {
                        Text(bloc.mois.formatted(.dateTime.month(.wide).year()).capitalized).foregroundStyle(Color(Palette.texte))
                        if !taille.isAccessibilitySize { Spacer() }
                        Valeur(texte: Textes.distance(bloc.distance), police: .large(.subheadline), unite: .large(.caption)).foregroundStyle(Color(Palette.texte))
                    }
                    .font(.large(.headline))
                }
                .listRowBackground(Color(Palette.fond))
                .listRowSeparatorTint(Color(Palette.trait))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .animation(.snappy, value: suivi.enCours?.id)
    }

    private var parMois: [(mois: Date, trajets: [Trajet], distance: Double)] {
        Dictionary(grouping: suivi.trajets) { Calendar.current.dateInterval(of: .month, for: $0.debut)?.start ?? $0.debut }
            .map { (mois: $0.key, trajets: $0.value, distance: $0.value.map(\.bilan.distance).reduce(0, +)) }.sorted { $0.mois > $1.mois }
    }
}

// MARK: Réglages

struct ReglagesTrajetsVue: View {
    @Environment(Suivi.self) private var suivi
    @Environment(\.openURL) private var ouvrir
    @State private var effacer = false
    @State private var enCours = false
    /// Une durée plus courte, qui effacerait des trajets.
    @State private var plusCourte: ReglagesTrajets.Conservation?

    private func concernes(_ c: ReglagesTrajets.Conservation) -> Int { c.limite.map { l in suivi.trajets.count { $0.debut < l } } ?? 0 }

    var body: some View {
        ScrollView {
            VStack(spacing: F.s) {
                Bloc {
                    Toggle(isOn: Binding(get: { suivi.actif }, set: basculer)) { Ligne(icone: "location.fill", nom: "Trajets automatiques") { EmptyView() } }.disabled(enCours)
                }
                if suivi.bloque, !enCours { AccesPosition() }
                if suivi.actif, suivi.mouvementRefuse {
                    Bloc { Button { if let u = URL(string: UIApplication.openSettingsURLString) { ouvrir(u) } } label: { Ligne("figure.walk", "Mouvements refusés", "Autoriser") }.buttonStyle(.plain) }
                }
                Bloc {
                    Menu {
                        Picker("Conserver", selection: Binding(get: { suivi.reglages.conservation }, set: { c in if concernes(c) > 0 { plusCourte = c } else { suivi.garder(c) } })) {
                            ForEach(ReglagesTrajets.Conservation.allCases, id: \.self) { Text($0.nom) }
                        }
                    } label: { Ligne("calendar", "Conserver", suivi.reglages.conservation.nom) }
                    Trait()
                    Button { effacer = true } label: { Ligne(icone: "trash.fill", nom: "Effacer les trajets", couleur: Affichage12V.urgent.encre) { EmptyView() } }
                        .disabled(suivi.trajets.isEmpty && suivi.lieux.isEmpty)
                }
                .buttonStyle(.plain)
            }
            .padding(F.s)
            .animation(.snappy, value: suivi.acces)
        }
        .ecran("Trajets")
        .confirmationDialog("Effacer les \(plusCourte.map(concernes) ?? 0) trajets plus anciens ?", isPresented: Binding(get: { plusCourte != nil }, set: { if !$0 { plusCourte = nil } }),
                            titleVisibility: .visible, presenting: plusCourte) { c in
            Button("Effacer", role: .destructive) { withAnimation { suivi.garder(c) } }
        }
        .confirmationDialog("Effacer les \(suivi.trajets.count) trajets et les lieux ?", isPresented: $effacer, titleVisibility: .visible) {
            Button("Tout effacer", role: .destructive) { withAnimation { suivi.toutEffacer() } }
        }
    }

    private func basculer(_ oui: Bool) {
        guard oui else { withAnimation(.snappy) { suivi.desactiver() }; return }
        enCours = true
        Task {
            await suivi.activer()
            enCours = false
        }
    }
}
