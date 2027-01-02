import Charts
import MapKit
import SwiftUI
import VoltaCoeur

// MARK: Carte

/// Le tracé, coloré selon la vitesse. Aucun point n'est relié par-dessus un passage sans GPS.
struct CarteTrajet: View {
    let points: [PointGPS]
    var freinages: [Freinage] = []
    var choisi: PointGPS?
    var libre = false
    @State private var troncons: [Troncon] = []

    private var region: MKCoordinateRegion {
        let la = points.map(\.position.latitude), lo = points.map(\.position.longitude)
        guard let s = la.min(), let n = la.max(), let o = lo.min(), let e = lo.max() else { return MKCoordinateRegion() }
        // Plus de place en bas : le mot « Plans » y est écrit.
        let bas = (n - s) * 0.08
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: (s + n) / 2 - bas, longitude: (o + e) / 2),
                                  span: MKCoordinateSpan(latitudeDelta: max((n - s) * 1.34 + 2 * bas, 0.004), longitudeDelta: max((e - o) * 1.34, 0.004)))
    }

    var body: some View {
        Map(initialPosition: .region(region), interactionModes: libre ? [.pan, .zoom] : []) {
            // Un liseré sombre détache la ligne des routes de la carte.
            ForEach(Array(troncons.enumerated()), id: \.offset) { _, t in
                MapPolyline(coordinates: t.positions.map(\.coordonnees)).stroke(Color(Palette.fond), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
            }
            ForEach(Array(troncons.enumerated()), id: \.offset) { _, t in
                MapPolyline(coordinates: t.positions.map(\.coordonnees)).stroke(Color(t.allure.encre), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            ForEach(freinages) { f in
                Annotation("Freinage fort", coordinate: f.position.coordonnees) { MarqueFreinage(taille: 21) }.annotationTitles(.hidden)
            }
            if let a = points.first { bout(a, "Départ", "circle.circle.fill") }
            if let b = points.last { bout(b, "Arrivée", "flag.checkered.circle.fill") }
            if let c = choisi {
                Annotation("", coordinate: c.position.coordonnees) {
                    Circle().fill(Color(Palette.texte)).frame(width: F.m, height: F.m).overlay { Circle().strokeBorder(Color(Palette.fond), lineWidth: 4) }
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .task(id: points.count) { troncons = Trace.troncons(points) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Carte du trajet")
        .accessibilityIdentifier("carte")
    }

    private func bout(_ p: PointGPS, _ nom: String, _ icone: String) -> some MapContent {
        Annotation(nom, coordinate: p.position.coordonnees) {
            Image(systemName: icone).font(.title2).symbolRenderingMode(.palette).foregroundStyle(Color(Palette.surMarque), Color(Palette.marqueVive))
        }
        .annotationTitles(.hidden)
    }
}

/// Le même repère sur la carte et sur la courbe.
struct MarqueFreinage: View {
    var taille: CGFloat = 17
    var body: some View {
        Image(systemName: "exclamationmark").font(.system(size: taille * 0.6, weight: .black)).foregroundStyle(Color(Palette.fond))
            .frame(width: taille, height: taille).background(Color(Affichage12V.surveiller.encre), in: .circle)
            .overlay { Circle().strokeBorder(Color(Palette.fond), lineWidth: 2) }
    }
}

/// Les cinq allures, et les vitesses qui les séparent.
private struct Legende: View {
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Allure.allCases, id: \.self) { a in
                VStack(spacing: 3) {
                    Capsule().fill(Color(a.encre)).frame(height: F.xxs)
                    Text(a == .autoroute ? "km/h" : a.limite.formatted(.number.precision(.fractionLength(0)))).font(.caption2.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(Color(Palette.texteDoux)).frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityHidden(true)
    }
}

// MARK: Courbe

/// La vitesse au fil du trajet. Le doigt la parcourt, et le point suit sur la carte.
struct CourbeVitesse: View {
    let complet: TrajetComplet
    var freinages: [Freinage] = []
    @Binding var choix: Date?
    var hauteur: CGFloat = 144
    @State private var segments: [[PointGPS]] = []

    private var haut: Double { max(60, (complet.points.compactMap(\.vitesse).max() ?? 0) * 3.6 * 1.06) }
    private var bornes: ClosedRange<Date> { (complet.points.first?.date ?? .now)...(complet.points.last?.date ?? .now) }
    private var trous: [(de: Date, a: Date)] {
        zip(complet.points, complet.points.dropFirst()).filter(\.1.coupure).map { (de: $0.0.date, a: $0.1.date) }
    }

    /// Les mêmes couleurs que sur la carte, à la même vitesse.
    private var couleurs: LinearGradient {
        var arrets: [Gradient.Stop] = []
        var bas = 0.0
        for a in Allure.allCases where bas < haut {
            arrets += [.init(color: Color(a.encre), location: bas / haut), .init(color: Color(a.encre), location: min(a.limite, haut) / haut)]
            bas = a.limite
        }
        return LinearGradient(stops: arrets, startPoint: .bottom, endPoint: .top)
    }

    var body: some View {
        Chart {
            ForEach(Array(trous.enumerated()), id: \.offset) { _, t in
                RectangleMark(xStart: .value("De", t.de), xEnd: .value("À", t.a)).foregroundStyle(Color(Palette.relief))
                    .annotation(position: .overlay) { Image(systemName: "location.slash.fill").font(.caption).foregroundStyle(Color(Palette.texteDoux)) }
            }
            ForEach(Array(segments.enumerated()), id: \.offset) { i, s in
                ForEach(s, id: \.date) { p in
                    AreaMark(x: .value("Heure", p.date), y: .value("Vitesse", (p.vitesse ?? 0) * 3.6), series: .value("Partie", i))
                        .foregroundStyle(Color(Palette.marqueVive).opacity(0.13))
                    LineMark(x: .value("Heure", p.date), y: .value("Vitesse", (p.vitesse ?? 0) * 3.6), series: .value("Partie", i))
                        .foregroundStyle(couleurs).alignsMarkStylesWithPlotArea()
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }
            ForEach(freinages) { f in
                PointMark(x: .value("Heure", f.date), y: .value("Vitesse", f.avant * 3.6)).symbol { MarqueFreinage() }
            }
            if let p = complet.point(a: choix) {
                RuleMark(x: .value("Heure", p.date)).foregroundStyle(Color(Palette.texteDoux)).lineStyle(StrokeStyle(lineWidth: 1))
                PointMark(x: .value("Heure", p.date), y: .value("Vitesse", (p.vitesse ?? 0) * 3.6)).foregroundStyle(Color(Palette.surface)).symbolSize(233)
                PointMark(x: .value("Heure", p.date), y: .value("Vitesse", (p.vitesse ?? 0) * 3.6)).foregroundStyle(Color(Palette.texte)).symbolSize(89)
            }
        }
        .chartYScale(domain: 0...haut)
        .chartXScale(domain: bornes)
        .chartXSelection(value: $choix)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                // Trop près du bord, l'heure serait coupée.
                if let d = v.as(Date.self), d < bornes.upperBound.addingTimeInterval(-bornes.upperBound.timeIntervalSince(bornes.lowerBound) * 0.11) {
                    AxisValueLabel(format: .dateTime.hour().minute()).foregroundStyle(Color(Palette.texteDoux))
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine().foregroundStyle(Color(Palette.trait))
                AxisValueLabel { if let x = v.as(Double.self) { Text(Textes.nombre(x, max: 0)).monospacedDigit().foregroundStyle(Color(Palette.texteDoux)) } }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: hauteur)
        .task(id: complet.points.count) { segments = Trace.courbe(complet.points) }
        .accessibilityLabel("Vitesse, jusqu’à \(Textes.vitesse(complet.trajet.bilan.vitesseMax))")
        .accessibilityIdentifier("courbeVitesse")
    }
}

extension TrajetComplet {
    /// Le vrai point enregistré le plus proche de cette heure.
    func point(a date: Date?) -> PointGPS? {
        guard let date, !points.isEmpty else { return nil }
        var (a, b) = (0, points.count - 1)
        while b - a > 1 {
            let m = (a + b) / 2
            if points[m].date <= date { a = m } else { b = m }
        }
        return abs(points[a].date.timeIntervalSince(date)) <= abs(points[b].date.timeIntervalSince(date)) ? points[a] : points[b]
    }

    /// La puissance lue à ce moment-là, à quelques secondes près. Jamais une moyenne.
    func puissance(a date: Date) -> Double? {
        energies.filter { $0.puissance != nil }.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
            .flatMap { abs($0.date.timeIntervalSince(date)) <= 8 ? $0.puissance : nil }
    }
}

/// La vitesse sous le doigt, sinon la moyenne du trajet.
private struct VitesseVue: View {
    let complet: TrajetComplet
    let freinages: [Freinage]
    @Binding var choix: Date?

    var body: some View {
        let p = complet.point(a: choix)
        let v: Double? = p == nil ? complet.trajet.vitesseMoyenne : p?.vitesse
        VStack(alignment: .leading, spacing: F.s) {
            HStack(alignment: .firstTextBaseline, spacing: F.xs) {
                Valeur(texte: v.map(Textes.vitesse) ?? "– km/h", police: .large(.largeTitle), unite: .large(.subheadline))
                Spacer(minLength: 0)
                if let p {
                    if let k = complet.puissance(a: p.date) { Puce(texte: "\(Textes.nombre(k, max: 0)) kW", icone: k < 0 ? "arrow.down.left" : "bolt.fill") }
                    Text(p.date.formatted(.dateTime.hour().minute().second())).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(Color(Palette.texteDoux))
                } else { Text("en moyenne").font(.footnote.weight(.medium)).foregroundStyle(Color(Palette.texteDoux)) }
            }
            .foregroundStyle(Color(Palette.texte))
            CourbeVitesse(complet: complet, freinages: freinages, choix: $choix)
        }
        .sensoryFeedback(.selection, trigger: p.map { Allure($0.vitesse ?? 0) })
        .carte(17)
    }
}

// MARK: Énergie

private struct EnergieVue: View {
    let bilan: BilanTrajet

    var body: some View {
        let e = bilan.energie.flatMap { $0.complete ? $0 : nil }
        VStack(alignment: .leading, spacing: F.s) {
            HStack(spacing: F.xs) {
                Valeur(texte: bilan.consommation.map { "\(Textes.consommation($0)) kWh/100" } ?? "–", police: .large(.largeTitle), unite: .large(.subheadline))
                Spacer(minLength: 0)
                Puce(texte: "\(charge(bilan.energie?.chargeDepart)) → \(charge(bilan.energie?.chargeArrivee)) %", icone: "battery.75percent")
                    .accessibilityLabel("Charge de \(charge(bilan.energie?.chargeDepart)) à \(charge(bilan.energie?.chargeArrivee)) %")
            }
            let haut = max(e?.utilisee ?? 0, e?.recuperee ?? 0, 0.001)
            barre("Utilisés", e?.utilisee, haut, Palette.marqueVive)
            barre("Récupérés", e?.recuperee, haut, Affichage12V.enCharge.encre, part: e?.part)
            if e == nil, let c = bilan.energie?.couverture, c > 0 {
                Text("Boîtier lu sur \(Textes.nombre(c * 100, max: 0)) % du trajet").font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
        }
        .foregroundStyle(Color(Palette.texte))
        .carte(17)
    }

    private func charge(_ v: Double?) -> String { v.map { Textes.nombre($0, max: 0) } ?? "–" }

    private func barre(_ nom: String, _ v: Double?, _ haut: Double, _ couleur: Teinte, part: Double? = nil) -> some View {
        VStack(spacing: F.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: F.xs) {
                Text(nom).font(.footnote.weight(.medium)).foregroundStyle(Color(Palette.texteDoux))
                Spacer(minLength: 0)
                if let part { Text("\(Textes.nombre(part * 100, max: 0)) %").font(.large(.title3)).monospacedDigit().foregroundStyle(Color(couleur)) }
                Valeur(texte: v.map { "\(Textes.nombre($0, min: 1, max: $0 < 1 ? 2 : 1)) kWh" } ?? "–", police: .large(.subheadline), unite: .large(.caption))
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(Palette.relief))
                    if let v, v > 0 { Capsule().fill(Color(couleur)).frame(width: max(F.xs, g.size.width * v / haut)) }
                }
            }
            .frame(height: F.xs)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Page

struct DetailTrajetVue: View {
    enum Bout: String, Identifiable { case depart, arrivee; var id: String { rawValue } }
    @Environment(Appli.self) private var appli
    @Environment(Suivi.self) private var suivi
    @Environment(\.dismiss) private var fermer
    let id: UUID
    @State private var complet: TrajetComplet?
    @State private var freinages: [Freinage] = []
    /// Le bouton d'agrandissement se met là où le tracé ne passe pas.
    @State private var coin = Alignment.topTrailing
    @State private var choix: Date?
    @State private var grande = false
    @State private var couper = false
    @State private var exporter = false
    @State private var nommer: Bout?
    @State private var nom = ""

    private var trajet: Trajet? { suivi.trajets.first { $0.id == id } }

    var body: some View {
        ScrollView {
            if let t = trajet {
                VStack(spacing: F.s) {
                    carte
                    if t.verdict == .aConfirmer { QuestionTrajet(trajet: t, seule: true).carte(F.s) }
                    if let complet { VitesseVue(complet: complet, freinages: freinages, choix: $choix) }
                    chiffres(t)
                    EnergieVue(bilan: t.bilan)
                    bouts(t)
                    Pastilles(titre: "Usage", choix: [(.perso, "Perso"), (.pro, "Pro")], valeur: Binding(get: { t.usage }, set: { var n = t; n.usage = $0; suivi.modifier(n) }))
                }
                .padding(F.s)
            }
        }
        .ecran(trajet.map { Textes.phrase($0.debut.formatted(.dateTime.weekday(.wide).day().month(.wide))) } ?? "Trajet")
        .toolbar { if let t = trajet { menu(t) } }
        .task(id: id) {
            if let t = trajet, let c = await suivi.complet(t) {
                freinages = Freinage.reperer(c.points)
                coin = switch Trace.coinLibre(c.points.map(\.position)) {
                case .hautDroite: .topTrailing
                case .hautGauche: .topLeading
                case .basDroite: .bottomTrailing
                }
                complet = c
            }
            if appli.options.ecran == .couper { couper = true }
        }
        .fullScreenCover(isPresented: $grande) { if let complet { GrandeCarte(complet: complet, freinages: freinages) } }
        .sheet(isPresented: $couper) { if let complet { CouperVue(complet: complet) { fermer() } } }
        .sheet(isPresented: $exporter) { ExportTrajetsVue(seul: trajet) }
        .alert("Nommer ce lieu", isPresented: Binding(get: { nommer != nil }, set: { if !$0 { nommer = nil } }), presenting: nommer) { b in
            TextField(suivi.nom(position(b)) ?? "Maison", text: $nom)
            Button("Enregistrer") { if let p = position(b) { suivi.nommer(p, nom) } }
            Button("Annuler", role: .cancel) {}
        }
        // « Non » ou une suppression ferme la page.
        .onChange(of: trajet == nil) { _, parti in if parti { fermer() } }
    }

    private func position(_ b: Bout) -> Position? { b == .depart ? trajet?.depart : trajet?.arrivee }

    private var carte: some View {
        VStack(spacing: F.xs) {
            ZStack(alignment: coin) {
                if let complet { CarteTrajet(points: complet.points, freinages: freinages, choisi: complet.point(a: choix)) } else { Color(Palette.relief) }
                BoutonRond(icone: "arrow.up.left.and.arrow.down.right", nom: "Agrandir la carte") { grande = true }
                    .background(Color(Palette.surface), in: .circle).padding(F.xs)
            }
            .frame(height: F.graphe + F.l)
            .clipShape(.rect(cornerRadius: F.l, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: F.l, style: .continuous).strokeBorder(Color(Palette.lisere)) }
            Legende().padding(.horizontal, F.s)
        }
    }

    private func chiffres(_ t: Trajet) -> some View {
        Grille {
            Tuile(nom: "Distance", valeur: Textes.distance(t.bilan.distance), icone: "road.lanes")
            Tuile(nom: "Durée", valeur: Textes.dureeTrajet(t.dureeAffichee), icone: "clock.fill")
            Tuile(nom: "Maximum", valeur: Textes.vitesse(t.bilan.vitesseMax), icone: "gauge.with.dots.needle.67percent")
            Tuile(nom: "À l’arrêt", valeur: Textes.duree(t.bilan.tempsArret), icone: "pause.circle.fill")
            Tuile(nom: "Freinages forts", valeur: t.bilan.freinages.map { "\($0)" } ?? "–", icone: "exclamationmark.brakesignal")
            Tuile(nom: "Dénivelé", valeur: "+\(Textes.nombre(t.bilan.montee, max: 0)) −\(Textes.nombre(t.bilan.descente, max: 0)) m", icone: "mountain.2.fill")
        }
    }

    private func bouts(_ t: Trajet) -> some View {
        Bloc {
            bout(.depart, t.depart, "circle.circle.fill", t.debutManque ? "début manqué" : t.debut.formatted(.dateTime.hour().minute()))
            Trait()
            bout(.arrivee, t.arrivee, "flag.checkered", t.finManquee ? "fin manquée" : (t.fin ?? t.debut).formatted(.dateTime.hour().minute()))
            if t.bilan.distanceSansGPS > 0 {
                Trait()
                Ligne(icone: "location.slash.fill", nom: "Sans GPS", valeur: "au moins \(Textes.distance(t.bilan.distanceSansGPS)), non comptés") { EmptyView() }
            }
        }
        .buttonStyle(.plain)
    }

    private func bout(_ b: Bout, _ p: Position?, _ icone: String, _ valeur: String) -> some View {
        Button { nom = suivi.lieux.lieu(en: p)?.nom ?? ""; nommer = b } label: { Ligne(icone, suivi.nom(p) ?? (b == .depart ? "Nommer le départ" : "Nommer l’arrivée"), valeur) }
            .accessibilityIdentifier(b.rawValue)
    }

    private func menu(_ t: Trajet) -> some View {
        Menu {
            let (avant, apres) = suivi.voisins(t)
            if let a = avant { Button("Fusionner avec \(a.debut.formatted(date: .omitted, time: .shortened))", systemImage: "arrow.triangle.merge") { suivi.fusionner(a, t); fermer() } }
            if let a = apres { Button("Fusionner avec \(a.debut.formatted(date: .omitted, time: .shortened))", systemImage: "arrow.triangle.merge") { suivi.fusionner(t, a); fermer() } }
            Button("Couper", systemImage: "scissors") { couper = true }.disabled((complet?.points.count ?? 0) < 4)
            Button("Exporter", systemImage: "square.and.arrow.up") { exporter = true }
            Divider()
            Button("Supprimer", systemImage: "trash", role: .destructive) { withAnimation { suivi.supprimer(t) } }
        } label: { Image(systemName: "ellipsis.circle.fill").font(.title3).symbolRenderingMode(.hierarchical).frame(width: F.xl, height: F.xl).contentShape(.rect) }
            .accessibilityLabel("Actions")
    }
}

/// La carte en grand, à déplacer et à zoomer.
private struct GrandeCarte: View {
    @Environment(\.dismiss) private var fermer
    let complet: TrajetComplet
    let freinages: [Freinage]
    @State private var choix: Date?

    var body: some View {
        CarteTrajet(points: complet.points, freinages: freinages, choisi: complet.point(a: choix), libre: true).ignoresSafeArea()
            .overlay(alignment: .topTrailing) { BoutonRond(icone: "xmark", nom: "Fermer") { fermer() }.background(Color(Palette.surface), in: .circle).padding(F.s) }
            .overlay(alignment: .bottom) { VitesseVue(complet: complet, freinages: freinages, choix: $choix).padding(F.s) }
    }
}

// MARK: Couper

private struct CouperVue: View {
    @Environment(Suivi.self) private var suivi
    @Environment(\.dismiss) private var fermer
    let complet: TrajetComplet
    let fini: () -> Void
    @State private var place = 0.5

    private var date: Date {
        let (a, b) = (complet.trajet.debut, complet.trajet.fin ?? complet.trajet.debut)
        return a.addingTimeInterval(b.timeIntervalSince(a) * place)
    }

    var body: some View {
        let parts = complet.couper(a: date)
        VStack(spacing: F.m) {
            CourbeVitesse(complet: complet, choix: .constant(date), hauteur: 110).allowsHitTesting(false)
            Slider(value: $place).accessibilityLabel("Où couper").accessibilityValue(date.formatted(date: .omitted, time: .shortened))
            HStack(spacing: F.s) { moitie(parts?.0.trajet); Image(systemName: "scissors").font(.title3.weight(.bold)).foregroundStyle(Color(Palette.marque)); moitie(parts?.1.trajet) }
            Button("Couper") {
                suivi.couper(complet, a: date)
                fermer()
                fini()
            }
            .buttonStyle(BoutonPlein()).disabled(parts == nil).accessibilityIdentifier("couperIci")
        }
        .padding(F.m)
        .frame(maxHeight: .infinity)
        .background(Color(Palette.fond))
        .presentationDetents([.height(377), .large])
        .presentationDragIndicator(.visible)
        .onAppear {
            guard let d = complet.coupeProbable, let f = complet.trajet.fin, f > complet.trajet.debut else { return }
            place = d.timeIntervalSince(complet.trajet.debut) / f.timeIntervalSince(complet.trajet.debut)
        }
    }

    private func moitie(_ t: Trajet?) -> some View {
        VStack(spacing: 2) {
            Valeur(texte: t.map { Textes.distance($0.bilan.distance) } ?? "–").foregroundStyle(Color(Palette.texte))
            Text(t.map { "\($0.debut.formatted(date: .omitted, time: .shortened)) – \($0.fin!.formatted(date: .omitted, time: .shortened))" } ?? " ").font(.footnote).monospacedDigit().foregroundStyle(Color(Palette.texteDoux))
        }
        .frame(maxWidth: .infinity)
    }
}
