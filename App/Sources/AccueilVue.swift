import Charts
import SwiftUI
import VoltaCoeur

struct AccueilVue: View {
    @Environment(Appli.self) private var appli
    @Environment(Magasin.self) private var magasin
    @Environment(Liaison.self) private var liaison
    @State private var saisie = false
    @State private var boitiers = false
    @State private var direct = false

    var body: some View {
        ScrollView {
            VStack(spacing: F.s) {
                entete
                if let e = magasin.erreurBase { ErreurBaseVue(detail: e) }
                Consigne(boitiers: $boitiers)
                if let m = magasin.aConfirmer { ConfirmationRepos(mesure: m) }
                Carte12V(courbe: !bande)
                CartePack(direct: $direct)
                TuilesPack()
                if let a = magasin.alertes.first {
                    NavigationLink(value: Destination.alertes) { LigneAlerte(alerte: a, courte: true).carte(F.s, rayon: F.m) }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, F.s)
            .padding(.bottom, F.s)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(Palette.fond))
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle("Accueil")
        .sheet(isPresented: $saisie) { SaisieVue() }
        .sheet(isPresented: $boitiers) { ChoixBoitierVue() }
        .fullScreenCover(isPresented: $direct) { DirectVue() }
        .task {
            switch appli.options.ecran {
            case .saisie: saisie = true
            case .direct: direct = true
            case .boitiers: boitiers = true
            default: break
            }
        }
    }

    /// Une consigne ou une question prend la place de la petite courbe : tout reste visible sans défiler.
    private var bande: Bool { magasin.aConfirmer != nil || [.endormi, .voitureMuette, .bluetoothCoupe, .autorisationRefusee].contains(liaison.etat) }

    private var entete: some View {
        HStack(spacing: F.xs) {
            Label(appli.demo ? "Démo" : liaison.etat.texte, systemImage: appli.demo ? "play.circle" : liaison.etat.icone)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Color(liaison.etat == .connecte && !appli.demo ? Palette.texte : Palette.texteDoux))
                .padding(.horizontal, F.s)
                .frame(minHeight: F.l)
                .background(Color(Palette.surface), in: .capsule)
            Spacer(minLength: 0)
            BoutonRond(icone: "plus", nom: "Saisir une tension") { saisie = true }
            if liaison.nom != nil {
                BoutonRond(icone: "arrow.clockwise", nom: "Faire un relevé", plein: true, progression: liaison.occupe ? liaison.progression : nil, action: liaison.relever)
            }
        }
    }
}

/// Ce qui bloque, et le seul geste qui débloque. Rien quand tout va bien.
private struct Consigne: View {
    @Environment(Liaison.self) private var liaison
    @Environment(\.openURL) private var ouvrir
    @Binding var boitiers: Bool

    var body: some View {
        switch liaison.etat {
        case .aucun: Button("Connecter mon boîtier") { boitiers = true }.buttonStyle(BoutonPlein())
        case .endormi: bande("powerplug.fill", "Rebranche le boîtier", "Réessayer", liaison.relever)
        case .voitureMuette: bande("key.fill", "Mets le contact", "Réessayer", liaison.relever)
        case .bluetoothCoupe: bande("antenna.radiowaves.left.and.right.slash", "Active le Bluetooth", nil, {})
        case .autorisationRefusee:
            bande("lock.fill", "Bluetooth refusé", "Autoriser") { if let u = URL(string: UIApplication.openSettingsURLString) { ouvrir(u) } }
        case .recherche, .connecte, .attente, .lecture, .horsDePortee: EmptyView()
        }
    }

    private func bande(_ icone: String, _ texte: String, _ bouton: String?, _ action: @escaping () -> Void) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: F.xs) {
                consigne(icone, texte)
                Spacer(minLength: 0)
                if let bouton { Button(bouton, action: action).buttonStyle(BoutonPlein(court: true)) }
            }
            VStack(alignment: .leading, spacing: F.s) { consigne(icone, texte); if let bouton { Button(bouton, action: action).buttonStyle(BoutonPlein()) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .carte(F.s, rayon: F.l)
    }

    private func consigne(_ icone: String, _ texte: String) -> some View {
        Label { Text(texte).font(.body.weight(.semibold)).foregroundStyle(Color(Palette.texte)) } icon: {
            Image(systemName: icone).foregroundStyle(Color(Palette.marque))
        }
        .padding(.leading, F.xxs).frame(minHeight: F.xl)
    }
}

private struct ErreurBaseVue: View {
    let detail: String
    var body: some View {
        Label("Historique illisible, rien ne sera gardé", systemImage: "externaldrive.badge.xmark")
            .foregroundStyle(Color(Affichage12V.urgent.encre)).frame(maxWidth: .infinity, alignment: .leading).carte(F.s, rayon: F.m)
            .accessibilityHint(detail)
    }
}

// MARK: 12 V

extension Magasin {
    /// Là où tombe une tension sur la jauge, de 11,6 à 13 V.
    static func position(_ v: Double) -> Double { min(max((v - 11.6) / 1.4, 0), 1) }

    var zones12V: [(de: Double, a: Double, couleur: Color)] {
        let p = [11.6, seuils.urgent, seuils.faible, seuils.bonne, 13].map(Self.position)
        return zip(zip(p, p.dropFirst()), [Affichage12V.urgent, .faible, .surveiller, .bonne]).map { (de: $0.0, a: $0.1, couleur: Color($1.encre)) }
    }
}

private struct Carte12V: View {
    let courbe: Bool
    @Environment(Magasin.self) private var magasin
    @Environment(\.dynamicTypeSize) private var taille

    private var affichage: Affichage12V { Affichage12V(magasin.bilan) }
    private var mesure: Mesure? { magasin.bilan.enCharge ? magasin.bilan.derniere : magasin.bilan.derniereAuRepos ?? magasin.bilan.derniere }
    private var ancienne: Bool { mesure.map { Date().timeIntervalSince($0.date) > magasin.seuils.donneesAnciennes } ?? false }

    var body: some View {
        NavigationLink(value: Destination.detail12V) {
            VStack(spacing: F.xs) {
                if taille.isAccessibilitySize {
                    Text("Batterie 12 V").font(.headline)
                    jauge
                    age
                    charge
                } else {
                    ZStack(alignment: .top) {
                        jauge
                        VStack {
                            HStack(alignment: .top) { Text("12 V").font(.headline); Spacer(); tendance }
                            Spacer()
                            // Dans l'ouverture de l'arc.
                            HStack(spacing: F.s) { age; charge }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: 165)
                        }
                    }
                    .frame(height: taille > .xLarge ? 215 : 199)
                }
                let jours = magasin.regles.parJour(magasin.auRepos.filter { $0.date > Date().addingTimeInterval(-30 * 86400) })
                if courbe, jours.count > 1 { MiniCourbe(points: jours).frame(height: F.l) }
            }
            .foregroundStyle(Color(Palette.texte))
            .carte()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(vocal)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("carte12V")
    }

    private var jauge: some View {
        ZStack {
            JaugeArc(position: mesure.map { Magasin.position($0.valeur) }, couleur: Color(affichage.encre), zones: magasin.zones12V)
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(mesure.map { Textes.nombre($0.valeur, min: 1, max: 2) } ?? "–")
                        .font(.system(size: F.xl, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    if mesure != nil { Text("V").font(.title3.weight(.semibold)).foregroundStyle(Color(Palette.texteDoux)).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: 153)
                Label(affichage.mot, systemImage: affichage.icone)
                    .font(.headline).foregroundStyle(Color(affichage.encre)).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .padding(.top, 45)
        }
        .frame(height: 199)
    }

    @ViewBuilder private var tendance: some View {
        if case .mesuree(let v) = magasin.bilan.tendance {
            let baisse = v <= -0.05, hausse = v >= 0.05
            Label(baisse || hausse ? Textes.nombre(v, min: 1, max: 2) + " V" : "Stable",
                  systemImage: baisse ? "arrow.down.right" : hausse ? "arrow.up.right" : "arrow.right")
                .foregroundStyle(Color(v <= -magasin.seuils.baisseMensuelle ? Affichage12V.surveiller.encre : Palette.texteDoux))
                .font(.subheadline.weight(.semibold))
        }
    }

    @ViewBuilder private var age: some View {
        if let m = mesure {
            Label(Textes.age(m.date).replacingOccurrences(of: "il y a ", with: ""), systemImage: "clock")
                .font(.subheadline.weight(ancienne ? .bold : .medium))
                .foregroundStyle(Color(ancienne ? Affichage12V.surveiller.encre : Palette.texteDoux))
        }
    }

    @ViewBuilder private var charge: some View {
        if let m = magasin.bilan.derniereAuRepos, !magasin.bilan.enCharge {
            Text("≈ \(Textes.nombre(Batterie12V.chargeEstimee(m.valeur), max: 0)) %").font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(Color(Palette.texteDoux))
        }
    }

    private var vocal: String {
        guard let m = mesure else { return "Batterie 12 volts, aucune mesure" }
        return "Batterie 12 volts, \(affichage.mot.lowercased()), \(Textes.nombre(m.valeur, max: 2)) volts, mesurée \(Textes.age(m.date, long: true)). \(Textes.tendance(magasin.bilan.tendance))"
    }
}

/// Les 30 derniers jours, sans axes : la forme suffit ici.
private struct MiniCourbe: View {
    let points: [(jour: Date, tension: Double)]

    var body: some View {
        let s = Courbe.segments(points.map { (date: $0.jour, valeur: $0.tension) }, trou: 2 * 86400)
        let v = points.map(\.tension)
        let bas = min(v.min() ?? 12, 12.3) - 0.08, haut = max(v.max() ?? 12.7, 12.7) + 0.05
        Chart {
            ForEach(Array(s.enumerated()), id: \.offset) { i, segment in
                ForEach(segment, id: \.date) { p in
                    AreaMark(x: .value("Jour", p.date), yStart: .value("Bas", bas), yEnd: .value("Tension", p.valeur), series: .value("Partie", i))
                        .foregroundStyle(LinearGradient(colors: [Color(Palette.marqueVive).opacity(0.34), Color(Palette.marqueVive).opacity(0)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Jour", p.date), y: .value("Tension", p.valeur), series: .value("Partie", i))
                        .foregroundStyle(Color(Palette.marque))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
                .interpolationMethod(.monotone)
            }
            if let d = s.last?.last { PointMark(x: .value("Jour", d.date), y: .value("Tension", d.valeur)).symbolSize(89).foregroundStyle(Color(Palette.texte)) }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: Date().addingTimeInterval(-30 * 86400)...Date().addingTimeInterval(43200))
        .chartYScale(domain: bas...haut)
        .accessibilityHidden(true)
    }
}

private struct ConfirmationRepos: View {
    @Environment(Magasin.self) private var magasin
    let mesure: Mesure

    var body: some View {
        let probable = magasin.arretProbable(a: mesure.date, sauf: mesure)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: F.xs) { question; Spacer(minLength: 0); reponses(probable, court: true) }
            VStack(alignment: .leading, spacing: F.s) { question; reponses(probable, court: false) }
        }
        .padding(.leading, F.xs)
        .carte(F.s)
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Éteinte depuis 2 h ?").font(.headline).foregroundStyle(Color(Palette.texte))
            Text("\(Textes.volts(mesure.valeur)), \(mesure.date.formatted(date: .omitted, time: .shortened))")
                .font(.subheadline).monospacedDigit().foregroundStyle(Color(Palette.texteDoux))
        }
    }

    private func reponses(_ probable: Bool, court: Bool) -> some View {
        HStack(spacing: F.xs) {
            bouton("Oui", .arretConfirme, plein: probable, court: court)
            bouton("Non", .arretRecent, plein: !probable, court: court)
        }
    }

    @ViewBuilder private func bouton(_ t: String, _ c: Contexte, plein: Bool, court: Bool) -> some View {
        let b = Button(t) { withAnimation(.snappy) { magasin.confirmer(mesure, c) } }
        if plein { b.buttonStyle(BoutonPlein(court: court)) } else { b.buttonStyle(BoutonDoux(court: court)) }
    }
}

// MARK: Grosse batterie

private struct CartePack: View {
    @Environment(Appli.self) private var appli
    @Environment(Magasin.self) private var magasin
    @Environment(Liaison.self) private var liaison
    @Environment(\.dynamicTypeSize) private var taille
    @Binding var direct: Bool

    var body: some View {
        let c = magasin.derniere(.charge)
        VStack(spacing: F.s) {
            NavigationLink(value: Destination.detailPack) {
                VStack(spacing: F.s) {
                    let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: F.xs))
                    d {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(c.map { Textes.nombre($0.valeur, max: 0) } ?? "–").font(.system(size: 42, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                            Text("%").font(.title3.weight(.semibold)).foregroundStyle(Color(Palette.texteDoux))
                        }
                        if let c {
                            Label(Textes.age(c.date).replacingOccurrences(of: "il y a ", with: ""), systemImage: "clock")
                                .font(.subheadline.weight(.medium)).foregroundStyle(Color(Palette.texteDoux)).padding(.leading, F.xxs)
                        }
                        if !taille.isAccessibilitySize { Spacer() }
                        if let e = magasin.derniere(.energie) {
                            Label(Textes.valeur(e.valeur, .energie), systemImage: "bolt.fill").font(.headline).monospacedDigit().foregroundStyle(Color(Palette.texte))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Cellules(niveau: c?.valeur ?? 0)
                }
                .foregroundStyle(Color(Palette.texte))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(c.map { "Grosse batterie, charge \(Textes.nombre($0.valeur, max: 0)) %, \(Textes.age($0.date, long: true))" } ?? "Grosse batterie, aucune mesure")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("cartePack")
            if liaison.voitureAllumee {
                Button { direct = true } label: { Label("En direct", systemImage: "waveform.path.ecg") }.buttonStyle(BoutonPlein())
            }
        }
        .carte()
    }
}

private struct TuilesPack: View {
    @Environment(Magasin.self) private var magasin
    @Environment(Liaison.self) private var liaison

    private func lue(_ g: Grandeur) -> Double? { liaison.manquantes.contains(g) ? nil : magasin.derniere(g)?.valeur }

    var body: some View {
        NavigationLink(value: Destination.detailPack) {
            Grille {
                let sante = liaison.manquantes.contains(.sante) ? nil : magasin.sante
                Tuile(nom: "Santé", valeur: sante.map { Textes.valeur($0, .sante) } ?? "–") {
                    Anneau(part: (sante ?? 0) / 100, epaisseur: F.xxs) { Image(systemName: "heart.fill").font(.caption).foregroundStyle(Color(Palette.marque)) }.frame(width: F.l)
                }
                Tuile(.temperature, lue(.temperature).map { Textes.valeur($0, .temperature) })
                let e = GrosseBatterie(seuils: magasin.seuils).ecartCellules(magasin.mesures)?.ecart
                Tuile(nom: "Écart cellules", valeur: e.map { "\(Textes.nombre($0, max: 0)) mV" } ?? "–", icone: Grandeur.celluleMin.icone)
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: Alertes

struct LigneAlerte: View {
    let alerte: Alerte
    /// Une seule ligne, pour l'accueil.
    var courte = false

    var body: some View {
        HStack(spacing: F.s) {
            Image(systemName: alerte.affichage.icone).font(courte ? .body : .title3).foregroundStyle(Color(alerte.affichage.encre)).frame(minWidth: F.m)
            let d = courte ? AnyLayout(HStackLayout(alignment: .firstTextBaseline)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            d {
                Text(courte ? Textes.alerte(alerte).titre : Textes.alerte(alerte).corps).font(.subheadline.weight(.semibold)).foregroundStyle(Color(Palette.texte))
                if courte { Spacer(minLength: F.xs) }
                Text(Textes.age(alerte.date)).font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            if courte { Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Color(Palette.texteDoux)) } else { Spacer(minLength: 0) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("alerte")
    }
}

struct AlertesVue: View {
    @Environment(Magasin.self) private var magasin
    var body: some View {
        ScrollView {
            if magasin.alertes.isEmpty {
                ContentUnavailableView("Aucune alerte", systemImage: "bell")
            } else {
                LazyVStack(spacing: F.xs) { ForEach(magasin.alertes) { LigneAlerte(alerte: $0).carte(F.s, rayon: F.m) } }.padding(F.s)
            }
        }
        .ecran("Alertes")
    }
}
