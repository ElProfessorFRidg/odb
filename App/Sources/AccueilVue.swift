import SwiftUI
import VoltaCoeur

struct AccueilVue: View {
    @Environment(Appli.self) private var appli
    @Environment(Magasin.self) private var magasin
    @Environment(Liaison.self) private var liaison
    @Environment(Suivi.self) private var suivi
    @State private var saisie = false
    @State private var boitiers = false
    @State private var direct = false
    /// Vrai dès que l'écran s'affiche : la voiture arrive, les cartes montent. Une seule fois par lancement.
    @State private var arrivee = false

    var body: some View {
        VStack(spacing: 0) {
            entete
            ScrollView {
                VStack(spacing: F.s) {
                    if let e = magasin.erreurBase { ErreurBaseVue(detail: e) }
                    Consigne(boitiers: $boitiers)
                    if suivi.bloque { AccesPosition() }
                    if let t = suivi.enCours { CarteEnRoute(trajet: t).transition(.scale(scale: 0.9).combined(with: .opacity)) }
                    if let t = aConfirmer { QuestionTrajet(trajet: t).carte(F.s).transition(.scale(scale: 0.9).combined(with: .opacity)) }
                    if let m = magasin.aConfirmer { ConfirmationRepos(mesure: m).transition(.scale(scale: 0.9).combined(with: .opacity)) }
                    Carte12V(serree: bande, arrivee: arrivee)
                    CartePack(direct: $direct, arrivee: arrivee).arrivee(1, arrivee)
                    TuilesPack().arrivee(2, arrivee)
                    if suivi.enCours == nil, aConfirmer == nil, let t = suivi.trajets.first {
                        NavigationLink(value: Destination.trajet(t.id)) { LigneTrajet(trajet: t, seul: true).carte(F.s, rayon: F.m) }.buttonStyle(Pression())
                            .arrivee(3, arrivee).transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if let a = magasin.alertes.first {
                        NavigationLink(value: Destination.alertes) { LigneAlerte(alerte: a, courte: true).carte(F.s, rayon: F.m) }.buttonStyle(Pression())
                            .arrivee(3, arrivee).transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, F.s)
                .padding(.top, F.xxs)
                .animation(.snappy, value: liaison.etat)
                .animation(.snappy, value: magasin.alertes.first?.id)
                .animation(.snappy, value: suivi.enCours?.id)
            }
            .racine("Accueil")
        }
        .background(Color(Palette.fond))
        .onAppear { arrivee = true }
        .sensoryFeedback(trigger: liaison.etat) { avant, apres in
            switch apres {
            case .connecte: avant == .lecture ? .success : nil
            case .endormi, .voitureMuette: .warning
            default: nil
            }
        }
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

    private var aConfirmer: Trajet? { suivi.enCours == nil ? suivi.trajets.first.flatMap { $0.verdict == .aConfirmer ? $0 : nil } : nil }

    /// Une consigne ou une question resserre la carte de la voiture : tout reste visible sans défiler.
    private var bande: Bool { magasin.aConfirmer != nil || suivi.enCours != nil || aConfirmer != nil || suivi.bloque || [.endormi, .voitureMuette, .bluetoothCoupe, .autorisationRefusee, .aucun].contains(liaison.etat) }

    private var entete: some View {
        Entete(titre: "e-208") {
            HStack(spacing: F.xxs) {
                Image(systemName: appli.demo ? "play.circle" : liaison.etat.icone).symbolEffect(.variableColor.iterative, isActive: liaison.occupe)
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(Color(appli.demo || liaison.etat != .connecte ? Palette.texteDoux : Affichage12V.bonne.encre))
                Text(appli.demo ? "Démo" : liaison.etat.texte).foregroundStyle(Color(Palette.texteDoux)).contentTransition(.opacity)
            }
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .accessibilityElement(children: .combine)
        } boutons: {
            if liaison.nom != nil || suivi.enCours != nil { BoutonRond(icone: "gauge.with.needle.fill", nom: "En direct") { direct = true } }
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
        case .aucun: Button { boitiers = true } label: { Label("Connecter mon boîtier", systemImage: "powerplug.fill") }.buttonStyle(BoutonPlein())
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
            Image(systemName: icone).foregroundStyle(Color(Palette.marque)).symbolEffect(.pulse)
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

/// La voiture sur sa carte orange : la tension de la 12 V en très grand, et ses 30 derniers jours en paysage.
private struct Carte12V: View {
    /// Sans paysage ni ciel au-dessus du toit, quand une consigne prend de la place.
    let serree: Bool
    let arrivee: Bool
    @Environment(Magasin.self) private var magasin
    @Environment(Liaison.self) private var liaison
    @Environment(\.dynamicTypeSize) private var taille
    @Environment(\.accessibilityReduceMotion) private var calme

    private var affichage: Affichage12V { Affichage12V(magasin.bilan) }
    private var mesure: Mesure? { magasin.bilan.enCharge ? magasin.bilan.derniere : magasin.bilan.derniereAuRepos ?? magasin.bilan.derniere }
    private var ancienne: Bool { mesure.map { Date().timeIntervalSince($0.date) > magasin.seuils.donneesAnciennes } ?? false }
    /// Assez loin pour partir hors de la carte.
    private var recul: CGFloat { arrivee || calme ? 0 : 420 }

    var body: some View {
        NavigationLink(value: Destination.detail12V) {
            VStack(alignment: .leading, spacing: 0) {
                let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: F.xxs)) : AnyLayout(HStackLayout(alignment: .top, spacing: F.xs))
                d {
                    Valeur(texte: mesure.map { "\(Textes.nombre($0.valeur, min: 1, max: 2)) V" } ?? "–", police: .large(63), unite: .large(F.m + F.xxs), douce: Color(Palette.surMarque))
                        .contentTransition(.numericText())
                        .frame(height: 63)
                    if !taille.isAccessibilitySize { Spacer(minLength: 0) }
                    etat.layoutPriority(1)
                }
                ViewThatFits(in: .horizontal) { HStack(spacing: F.xxs) { puces }; VStack(alignment: .leading, spacing: F.xxs) { puces } }
                    .padding(.top, F.xs)
                Voiture(niveau: arrivee ? magasin.derniere(.charge)?.valeur : 0, statut: Color(affichage.encre.sombre),
                        allumee: liaison.voitureAllumee || liaison.etat == .lecture, flux: affichage == .enCharge ? .vers12V : nil, lecture: liaison.etat == .lecture,
                        avance: -recul, appel: arrivee && [.faible, .urgent].contains(affichage) ? 1 : 0)
                    .offset(x: -recul)
                    .animation(calme ? nil : .timingCurve(0.16, 1, 0.3, 1, duration: 1.3), value: arrivee)
                    .padding(.top, serree ? F.xs : F.l)
            }
            .foregroundStyle(Color(Palette.surMarque))
            .padding(.horizontal, 17).padding(.top, F.s).padding(.bottom, F.xs)
            .background { paysage }
            .background(LinearGradient(colors: [Color(Palette.marqueHaute), Color(Palette.marqueBasse)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(.rect(cornerRadius: F.l, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: F.l, style: .continuous).strokeBorder(.white.opacity(0.21)) }
            .contentShape(.rect(cornerRadius: F.l))
            .animation(.smooth(duration: 0.4), value: affichage)
        }
        .buttonStyle(Pression())
        .depart(.detail12V)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(vocal)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("carte12V")
    }

    private var etat: some View {
        Label { Text(affichage.mot) } icon: { Image(systemName: affichage.icone).contentTransition(.symbolEffect(.replace)) }
            .font(.headline.weight(.bold)).lineLimit(1)
            .foregroundStyle(Color(affichage.encre.sombre))
            .padding(.horizontal, 15).frame(minHeight: 42)
            .background(Color(Palette.surMarque), in: .capsule)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    @ViewBuilder private var puces: some View {
        let fond = Color(Palette.surMarque).opacity(0.12), encre = Color(Palette.surMarque)
        if let m = mesure {
            Puce(texte: Textes.age(m.date).replacingOccurrences(of: "il y a ", with: ""), icone: "clock",
                 encre: ancienne ? Color(Affichage12V.surveiller.encre.sombre) : encre, fond: ancienne ? encre : fond)
        }
        if let m = magasin.bilan.derniereAuRepos, !magasin.bilan.enCharge {
            Puce(texte: "≈ \(Textes.nombre(Batterie12V.chargeEstimee(m.valeur), max: 0)) %", encre: encre, fond: fond)
        }
        if case .mesuree(let v) = magasin.bilan.tendance {
            let baisse = v <= -0.05, hausse = v >= 0.05
            Puce(texte: baisse || hausse ? Textes.nombre(v, min: 1, max: 2) + " V" : "stable",
                 icone: baisse ? "arrow.down.right" : hausse ? "arrow.up.right" : "arrow.right", encre: encre, fond: fond)
        }
    }

    @ViewBuilder private var paysage: some View {
        let jours = magasin.regles.parJour(magasin.auRepos.filter { $0.date > Date().addingTimeInterval(-30 * 86400) })
        if !serree, jours.count > 1 { Paysage(points: jours, couleur: Color(affichage.encre.sombre), visible: arrivee) }
    }

    private var vocal: String {
        guard let m = mesure else { return "Batterie 12 volts, aucune mesure" }
        return "Batterie 12 volts, \(affichage.mot.lowercased()), \(Textes.nombre(m.valeur, max: 2)) volts, mesurée \(Textes.age(m.date, long: true)). \(Textes.tendance(magasin.bilan.tendance))"
    }
}

/// Les 30 derniers jours de la 12 V, en relief derrière la voiture. Sans axes : la forme suffit ici.
private struct Paysage: View {
    let points: [(jour: Date, tension: Double)]
    let couleur: Color
    let visible: Bool
    @Environment(\.accessibilityReduceMotion) private var calme

    var body: some View {
        GeometryReader { g in
            // Entre le bas des étiquettes et le capot, de 12,75 V à 11,9 V.
            let debut = Date().addingTimeInterval(-30 * 86400)
            let haut = g.size.height - 158, creux = CGFloat(68), large = g.size.width - F.l
            let segments = Courbe.segments(points.map { (date: $0.jour, valeur: $0.tension) }, trou: 2 * 86400).map { s in
                s.indices.map { i in
                    // Le boîtier arrondit au dixième : la moyenne de cinq jours évite les marches. Le dernier point reste exact.
                    let voisins = i == s.count - 1 ? s[i...i] : s[max(0, i - 2)...min(s.count - 1, i + 2)]
                    let v = voisins.map(\.valeur).reduce(0, +) / Double(voisins.count)
                    return CGPoint(x: max(0, s[i].date.timeIntervalSince(debut) / (30 * 86400)) * large, y: haut + creux * min(max((12.75 - v) / 0.85, 0), 1))
                }
            }
            Crete(segments: segments, sol: true).fill(Color(0xC24A00).opacity(0.34)).opacity(visible ? 1 : 0)
                .animation(calme ? nil : .easeOut(duration: 0.8).delay(0.5), value: visible)
            Crete(segments: segments).trim(from: 0, to: visible ? 1 : 0)
                .stroke(Color(Palette.surMarque), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .animation(calme ? nil : .easeInOut(duration: 1.1).delay(0.2), value: visible)
            if let p = segments.last?.last {
                Circle().fill(couleur).padding(3).background(Color(Palette.surMarque), in: .circle).frame(width: 14, height: 14)
                    .scaleEffect(visible ? 1 : 0.01).position(p)
                    .animation(calme ? nil : .spring(duration: 0.4, bounce: 0.4).delay(1.2), value: visible)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Une ligne souple qui passe par chaque point, coupée là où il manque des jours. Avec `sol`, une seule surface jusqu'en bas.
private struct Crete: Shape {
    let segments: [[CGPoint]]
    var sol = false

    func path(in r: CGRect) -> Path {
        func suivre(_ s: [CGPoint], _ p: inout Path) {
            // Catmull-Rom : en chaque point, la pente vise ses deux voisins.
            for i in s.indices.dropLast() {
                let (a, d, f, b) = (s[max(0, i - 1)], s[i], s[i + 1], s[min(s.count - 1, i + 2)])
                p.addCurve(to: f, control1: CGPoint(x: d.x + (f.x - a.x) / 6, y: d.y + (f.y - a.y) / 6),
                           control2: CGPoint(x: f.x - (b.x - d.x) / 6, y: f.y - (b.y - d.y) / 6))
            }
        }
        return Path { p in
            guard sol else {
                for s in segments where !s.isEmpty { p.move(to: s[0]); suivre(s, &p) }
                return
            }
            let tous = segments.flatMap { $0 }
            guard let a = tous.first, let b = tous.last else { return }
            p.move(to: CGPoint(x: 0, y: r.maxY))
            p.addLine(to: CGPoint(x: 0, y: a.y))
            p.addLine(to: a)
            suivre(tous, &p)
            p.addLine(to: CGPoint(x: r.maxX, y: b.y))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.closeSubpath()
        }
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
            Text("Éteinte depuis 2 h ?").font(.headline.weight(.bold)).foregroundStyle(Color(Palette.texte))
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
    @Environment(Magasin.self) private var magasin
    @Environment(Liaison.self) private var liaison
    @Environment(\.dynamicTypeSize) private var taille
    @Environment(\.accessibilityReduceMotion) private var calme
    @Binding var direct: Bool
    let arrivee: Bool

    var body: some View {
        let c = magasin.derniere(.charge), niveau = arrivee ? c?.valeur ?? 0 : 0
        VStack(spacing: F.s) {
            NavigationLink(value: Destination.detailPack) {
                VStack(spacing: F.s) {
                    let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: F.xxs))
                    d {
                        Valeur(texte: c.map { Textes.nombre($0.valeur, max: 0) + " %" } ?? "–", police: .large(42), unite: .large(F.m)).contentTransition(.numericText())
                            .frame(height: 42)
                        if !taille.isAccessibilitySize { Spacer(minLength: 0) }
                        // L'âge de la 12 V est déjà au-dessus : celui-ci n'apparaît que s'il en diffère.
                        if let c, let v = magasin.bilan.derniereAuRepos ?? magasin.bilan.derniere, abs(c.date.timeIntervalSince(v.date)) > 3600 {
                            Puce(texte: Textes.age(c.date).replacingOccurrences(of: "il y a ", with: ""), icone: "clock", encre: Color(Palette.texteDoux))
                        }
                        if let e = magasin.derniere(.energie) { Puce(texte: Textes.valeur(e.valeur, .energie), icone: "bolt.fill") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Cellules(niveau: niveau).modifier(Balayage(actif: liaison.etat == .lecture)).frame(height: 45)
                        .animation(calme ? nil : .smooth(duration: 0.9).delay(0.35), value: arrivee)
                        .animation(.smooth(duration: 0.6), value: c?.valeur)
                }
                .foregroundStyle(Color(Palette.texte))
                .contentShape(.rect)
            }
            .buttonStyle(Pression())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(c.map { "Grosse batterie, charge \(Textes.nombre($0.valeur, max: 0)) %, \(Textes.age($0.date, long: true))" } ?? "Grosse batterie, aucune mesure")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("cartePack")
            if liaison.voitureAllumee {
                Button { direct = true } label: { Label("En direct", systemImage: "waveform.path.ecg") }.buttonStyle(BoutonPlein())
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .carte(17)
        .depart(.detailPack)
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
            .contentTransition(.numericText())
        }
        .buttonStyle(Pression())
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
                Vide(icone: "bell", texte: "Aucune alerte").padding(F.s)
            } else {
                LazyVStack(spacing: F.xs) { ForEach(magasin.alertes) { LigneAlerte(alerte: $0).carte(F.s, rayon: F.m) } }.padding(F.s)
            }
        }
        .ecran("Alertes")
    }
}
