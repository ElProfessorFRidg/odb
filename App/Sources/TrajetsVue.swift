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

    @ViewBuilder private var faits: some View {
        Text(Textes.dureeTrajet(trajet.dureeAffichee))
        if let c = trajet.bilan.consommation { Text("\(Textes.consommation(c)) kWh/100 km") }
        if trajet.debutManque || trajet.finManquee { Text(trajet.debutManque ? "début manqué" : "fin manquée").foregroundStyle(Color(Affichage12V.surveiller.encre)) }
    }

    /// À droite, ou sous le reste quand le texte est agrandi.
    @ViewBuilder private var mesures: some View {
        Valeur(texte: Textes.distance(trajet.bilan.distance), police: .large(.headline), unite: .large(.caption)).foregroundStyle(Color(Palette.texte))
        if seul { Text(Textes.dureeTrajet(trajet.dureeAffichee)).font(.footnote).foregroundStyle(Color(Palette.texteDoux)) } else if trajet.usage == .pro { Text("Pro").font(.caption.weight(.bold)).foregroundStyle(Color(Palette.marque)) }
    }

    var body: some View {
        let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: F.xxs)) : AnyLayout(HStackLayout(spacing: F.s)), serre = taille > .xLarge
        d {
            Vignette(trace: trajet.trace).frame(width: seul ? 45 : F.xl, height: seul ? 45 : F.xl)
            VStack(alignment: .leading, spacing: 2) {
                Text(titre ?? trajet.horaires).font(.body.weight(.semibold)).foregroundStyle(Color(Palette.texte)).lineLimit(2).minimumScaleFactor(0.8)
                if titre != nil { Text(trajet.horaires).lineLimit(2) }
                if !seul {
                    // Ce qui ne tient pas sur une ligne passe dessous, rien n'est coupé.
                    ViewThatFits(in: .horizontal) { HStack(spacing: F.xs) { faits }; VStack(alignment: .leading, spacing: 2) { faits } }
                }
                if serre { HStack(alignment: .firstTextBaseline, spacing: F.s) { mesures } }
            }
            .font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            if !taille.isAccessibilitySize { Spacer(minLength: 0) }
            if !serre { VStack(alignment: .trailing, spacing: F.xxs) { mesures }.layoutPriority(1) }
            if seul, !taille.isAccessibilitySize { Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Color(Palette.texteDoux)).accessibilityHidden(true) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// « C'était la e-208 ? » Posée seulement quand le détecteur hésite.
struct QuestionTrajet: View {
    @Environment(Suivi.self) private var suivi
    let trajet: Trajet
    /// Dans le carnet et sur la page du trajet, le rappeler serait de trop.
    var seule = false

    var body: some View {
        VStack(alignment: .leading, spacing: F.s) {
            if !seule { NavigationLink(value: Destination.trajet(trajet.id)) { LigneTrajet(trajet: trajet) }.buttonStyle(Pression()) }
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
                    TimelineView(.everyMinute) { t in
                        Text(Textes.duree(max(60, trajet.dureeAffichee(a: t.date)))).font(.footnote).foregroundStyle(Color(Palette.texteDoux))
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
        case .aDemander: "Position à autoriser"
        case .refuse: "Position refusée"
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
                if suivi.erreur != nil { Raison(texte: "Trajets non enregistrés : iPhone plein ?", icone: "externaldrive.badge.xmark") }
                if let t = suivi.enCours { CarteEnRoute(trajet: t) }
                if suivi.trajets.isEmpty, suivi.enCours == nil {
                    Vide(icone: "point.topleft.down.to.point.bottomright.curvepath.fill", texte: "Aucun trajet")
                    if !suivi.actif { Button("Activer les trajets") { Task { await suivi.activer() } }.buttonStyle(BoutonPlein()) }
                }
                if !suivi.trajets.isEmpty { TotauxVue(trajets: suivi.trajets) }
            }
            .listRowInsets(EdgeInsets(top: F.xxs, leading: F.s, bottom: F.xs, trailing: F.s))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            ForEach(parMois, id: \.mois) { bloc in
                Section {
                    ForEach(bloc.trajets) { t in
                        NavigationLink(value: Destination.trajet(t.id)) { LigneTrajet(trajet: t) }
                            .accessibilityIdentifier("trajet")
                            .swipeActions { Button("Supprimer", systemImage: "trash", role: .destructive) { withAnimation { suivi.supprimer(t) } } }
                            .listRowSeparator(t.verdict == .aConfirmer ? .hidden : .automatic, edges: .bottom)
                        if t.verdict == .aConfirmer { QuestionTrajet(trajet: t, seule: true).padding(.bottom, F.xs) }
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

/// Les totaux de la période choisie. Toucher une barre montre une autre période.
private struct TotauxVue: View {
    let trajets: [Trajet]
    @State private var pas = Total.Pas.mois
    @State private var choisi: Date?
    @Environment(\.dynamicTypeSize) private var taille

    var body: some View {
        let l = Total.derniers(pas == .semaine ? 8 : pas == .mois ? 12 : 5, pas, trajets)
        let t = l.first { $0.debut == choisi } ?? l.last
        VStack(alignment: .leading, spacing: F.s) {
            if let t {
                let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                d {
                    Valeur(texte: Textes.distance(t.distance), police: .large(.largeTitle), unite: .large(.title3)).contentTransition(.numericText()).foregroundStyle(Color(Palette.texte))
                    if !taille.isAccessibilitySize { Spacer(minLength: F.xs) }
                    Text(nom(t.debut)).font(.footnote.weight(.semibold)).foregroundStyle(Color(Palette.texteDoux)).lineLimit(1).minimumScaleFactor(0.8)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: F.xxs) { puces(t); energie(t) }
                    VStack(alignment: .leading, spacing: F.xxs) { HStack(spacing: F.xxs) { puces(t) }; HStack(spacing: F.xxs) { energie(t) } }
                    VStack(alignment: .leading, spacing: F.xxs) { puces(t); energie(t) }
                }
                barres(l, t)
            }
            Pastilles(titre: "Totaux", choix: [(.semaine, "Semaine"), (.mois, "Mois"), (.annee, "Année")], valeur: $pas)
        }
        .onChange(of: pas) { choisi = nil }
        .sensoryFeedback(.selection, trigger: t?.debut)
        .carte(17)
    }

    @ViewBuilder private func puces(_ t: Total) -> some View {
        Puce(texte: "\(t.nombre)", icone: "car.fill").accessibilityLabel(Textes.compte(t.nombre, "trajet"))
        Puce(texte: Textes.duree(t.duree), icone: "clock.fill")
        if t.distancePro > 0 { Puce(texte: Textes.distance(t.distancePro), icone: "briefcase.fill").accessibilityLabel("Dont \(Textes.distance(t.distancePro)) pro") }
    }

    @ViewBuilder private func energie(_ t: Total) -> some View {
        Puce(texte: t.consommation.map { Textes.consommation($0) + " kWh/100" } ?? "–", icone: "bolt.fill")
        if let p = t.part { Puce(texte: "\(Textes.nombre(p * 100, max: 0)) %", icone: "arrow.down.left").accessibilityLabel("\(Textes.nombre(p * 100, max: 0)) % récupérés") }
    }

    private func barres(_ l: [Total], _ t: Total) -> some View {
        let haut = max(l.map(\.distance).max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: F.xxs) {
            ForEach(l) { x in
                let actif = x.debut == t.debut
                Button { withAnimation(.snappy(duration: 0.3)) { choisi = x.debut } } label: {
                    VStack(spacing: F.xxs) {
                        Spacer(minLength: 0)
                        UnevenRoundedRectangle(topLeadingRadius: F.xxs, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: F.xxs, style: .continuous)
                            .fill(Color(actif ? Palette.marqueVive : Palette.relief)).frame(height: max(3, 72 * x.distance / haut))
                        Text(court(x.debut)).font(.caption2.weight(actif ? .bold : .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                            .foregroundStyle(Color(actif ? Palette.texte : Palette.texteDoux)).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    }
                    .frame(maxWidth: .infinity).frame(height: 97).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(nom(x.debut)).accessibilityValue(Textes.distance(x.distance)).accessibilityAddTraits(actif ? .isSelected : [])
            }
        }
        .animation(.smooth(duration: 0.35), value: pas)
    }

    private func nom(_ d: Date) -> String {
        switch pas {
        case .semaine: "semaine du \(d.formatted(.dateTime.day().month(.abbreviated)))"
        case .mois: d.formatted(.dateTime.month(.wide).year())
        case .annee: d.formatted(.dateTime.year())
        }
    }

    private func court(_ d: Date) -> String {
        switch pas {
        case .semaine: d.formatted(.dateTime.day().month(.defaultDigits))
        case .mois: d.formatted(.dateTime.month(.narrow))
        case .annee: d.formatted(.dateTime.year())
        }
    }
}

// MARK: Réglages

/// Les valeurs de l'activité en direct. Trois au plus : en choisir une quatrième retire la dernière.
private struct ChoixEnDirect: View {
    @Environment(Suivi.self) private var suivi
    @Environment(\.openURL) private var ouvrir

    var body: some View {
        let choix = suivi.reglages.enDirect
        VStack(alignment: .leading, spacing: F.s) {
            if EnDirect.autorisee { Text("Écran verrouillé").font(.large(.headline)).padding(.leading, F.xs) } else {
                Button { if let u = URL(string: UIApplication.openSettingsURLString) { ouvrir(u) } } label: { Ligne("lock.iphone", "Activités refusées", "Autoriser") }.buttonStyle(.plain)
            }
            Grille(colonnes: 5) {
                ForEach(ValeurDirect.allCases, id: \.self) { v in
                    let rang = choix.firstIndex(of: v)
                    Button { withAnimation(.snappy) { suivi.afficher(basculer(v, choix)) } } label: {
                        VStack(spacing: F.xxs) {
                            Image(systemName: v.icone).font(.title3.weight(.semibold)).frame(height: F.l)
                            Text(v.nom).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, F.xs)
                        .foregroundStyle(Color(rang == nil ? Palette.texteDoux : Palette.surMarque))
                        .background(Color(rang == nil ? Palette.relief : Palette.marqueVive), in: .rect(cornerRadius: F.s, style: .continuous))
                    }
                    .buttonStyle(Pression())
                    .accessibilityLabel(v.nom).accessibilityAddTraits(rang == nil ? [] : .isSelected)
                }
            }
        }
        .foregroundStyle(Color(Palette.texte))
        .carte(F.s)
    }

    private func basculer(_ v: ValeurDirect, _ l: [ValeurDirect]) -> [ValeurDirect] {
        if l.contains(v) { return l.count > 1 ? l.filter { $0 != v } : l }
        // Toujours dans le même ordre : la vitesse reste la plus grande.
        return ValeurDirect.allCases.filter { (l.prefix(2) + [v]).contains($0) }
    }
}

struct ReglagesTrajetsVue: View {
    @Environment(Suivi.self) private var suivi
    @Environment(\.openURL) private var ouvrir
    @State private var effacer = false
    @State private var enCours = false
    @State private var lieu: Lieu?
    @State private var nom = ""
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
                if suivi.actif, EnDirect.extensionPresente { ChoixEnDirect() }
                if !suivi.lieux.isEmpty {
                    Bloc {
                        ForEach(suivi.lieux) { l in
                            if l.id != suivi.lieux.first?.id { Trait() }
                            let n = suivi.trajets.count { t in [t.depart, t.arrivee].contains { suivi.lieux.lieu(en: $0)?.id == l.id } }
                            Button { nom = l.nom; lieu = l } label: { Ligne("mappin", l.nom, Textes.compte(n, "trajet")) }.buttonStyle(.plain)
                        }
                    }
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
        .alert("Lieu", isPresented: Binding(get: { lieu != nil }, set: { if !$0 { lieu = nil } }), presenting: lieu) { l in
            TextField(l.nom, text: $nom)
            Button("Enregistrer") { suivi.nommer(l.position, nom.isEmpty ? l.nom : nom) }
            Button("Supprimer", role: .destructive) { suivi.nommer(l.position, "") }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Effacer \(Textes.compte(plusCourte.map(concernes) ?? 0, "trajet")) plus \((plusCourte.map(concernes) ?? 0) > 1 ? "anciens" : "ancien") ?", isPresented: Binding(get: { plusCourte != nil }, set: { if !$0 { plusCourte = nil } }),
                            titleVisibility: .visible, presenting: plusCourte) { c in
            Button("Effacer", role: .destructive) { withAnimation { suivi.garder(c) } }
        }
        .confirmationDialog("Effacer \(Textes.compte(suivi.trajets.count, "trajet")) et \(Textes.compte(suivi.lieux.count, "lieu", "lieux")) ?", isPresented: $effacer, titleVisibility: .visible) {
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
