import SwiftUI
import UIKit
import VoltaCoeur

extension Direct {
    var nom: String {
        switch self {
        case .vitesse: "Vitesse"
        case .puissanceMoteur: "Moteur"
        case .regime: "Régime"
        case .tension: "Tension"
        case .courant: "Courant"
        case .energie: "Énergie"
        case .prise: "Prise"
        case .pressionFrein: "Freins"
        default: code.nom
        }
    }

    var icone: String {
        switch self {
        case .vitesse: "gauge.with.dots.needle.67percent"
        case .puissanceMoteur: "gearshape.2.fill"
        case .couple: "arrow.triangle.2.circlepath"
        case .regime: "speedometer"
        case .tension: "powerplug.fill"
        case .courant: "arrow.left.arrow.right"
        case .charge: "battery.75percent"
        case .energie: "bolt.fill"
        case .tension12V: "minus.plus.batteryblock.fill"
        case .courant12V: "headlight.low.beam.fill"
        case .prise: "ev.plug.ac.type.2"
        case .pressionFrein: "pedal.brake.fill"
        case .acceleration: "chart.line.uptrend.xyaxis"
        default: "thermometer.medium"
        }
    }

    /// L'étendue de la petite jauge. La courbe, elle, s'élargit si la voiture en sort.
    var etendue: ClosedRange<Double> {
        switch self {
        case .vitesse: 0...150
        case .puissanceMoteur: -60...100
        case .couple: -150...260
        case .regime: 0...11_000
        case .tension: 300...450
        case .courant: -200...300
        case .charge: 0...100
        case .energie: 0...48
        case .tension12V: 11...15
        case .courant12V: 0...100
        case .prise: 0...240
        case .pressionFrein: 0...80
        case .acceleration: -8...5
        default: -10...90
        }
    }

    var decimales: Int { [.courant, .energie, .tension12V, .acceleration].contains(self) ? 1 : 0 }
}

/// Ce que la grande courbe peut montrer.
private enum Serie: Hashable {
    case puissance, mesure(Direct)
    /// Cette façon de lire la voiture la donne-t-elle ?
    func donnee(_ m: ModeLecture) -> Bool { if case .mesure(let d) = self { m.donne.contains(d) } else { m.donne.contains(.courant) } }
    var nom: String { if case .mesure(let d) = self { d.nom } else { "Batterie" } }
    var unite: String { if case .mesure(let d) = self { d.code.unite ?? "" } else { "kW" } }
    var icone: String { if case .mesure(let d) = self { d.icone } else { "bolt.car.fill" } }
    var etendue: ClosedRange<Double> { if case .mesure(let d) = self { d.etendue } else { -60...100 } }
    var decimales: Int { if case .mesure(let d) = self { d.decimales } else { 0 } }
    func points(_ t: TableauDeBord) -> [TableauDeBord.Point] { if case .mesure(let d) = self { t.points[d] ?? [] } else { t.puissances } }
    func valeur(_ t: TableauDeBord) -> Double? { if case .mesure(let d) = self { t.lue(d, age: d.fraicheur) } else { t.puissance() } }
    func texte(_ t: TableauDeBord) -> String { valeur(t).map { "\(Textes.nombre($0, min: decimales, max: decimales)) \(unite)" } ?? "–" }
}

/// Le tableau de bord : tout ce que la voiture dit, à l'instant où elle le dit.
struct DirectVue: View {
    @Environment(Liaison.self) private var liaison
    @Environment(Suivi.self) private var suivi
    @Environment(\.dismiss) private var fermer
    @State private var choix = Serie.puissance
    @State private var boitier = false

    /// En roulant, le GPS suffit : rien à relier ni à choisir.
    private var consigne: Bool {
        if liaison.reprend { return true }
        guard let b = liaison.blocage else { return false }
        return ![.aucunBoitier, .modeLecture].contains(b) || suivi.enCours == nil || suivi.attendLeDepart
    }

    private static let mesures: [Direct] = [.puissanceMoteur, .couple, .regime, .pressionFrein, .acceleration, .courant, .tension, .charge, .tension12V, .courant12V]
    private static let tuiles: [Serie] = [.puissance] + mesures.map { .mesure($0) }

    var body: some View {
        NavigationStack {
            // Chaque seconde, même sans rien de nouveau : une valeur trop vieille s'efface.
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let t = liaison.tableau, tuiles = Self.tuiles.filter { $0.donnee(liaison.lecture) }
                let choix = tuiles.contains(choix) || choix == .mesure(.prise) ? choix : .mesure(.couple)
                ScrollView {
                    VStack(spacing: F.s) {
                        if consigne { Consigne { boitier = true } }
                        Compteur(tableau: t, etat: liaison.etat).carte(F.s)
                        if let s = liaison.silence { Raison(texte: s == .voiture ? "Cette voiture ne diffuse rien ici" : "Ce boîtier refuse l’écoute seule", icone: "ear.trianglebadge.exclamationmark") }
                        if liaison.lecture.donne.contains(.accelerateur) { Pedales(accelerateur: t.lue(.accelerateur, age: 5), freine: t.lue(.frein, age: 5).map { $0 > 0 }) }
                        CarteCourbe(choix: choix, tableau: t)
                        Grille {
                            ForEach(tuiles, id: \.self) { q in
                                TuileVive(quoi: q, tableau: t, choisie: q == choix) { self.choix = q }
                            }
                            if let v = t.lue(.prise), v > 50 { TuileVive(quoi: .mesure(.prise), tableau: t, choisie: choix == .mesure(.prise)) { self.choix = .mesure(.prise) } }
                        }
                        if liaison.lecture.donne.contains(.roueAVG) { Chassis(tableau: t) }
                        Temperatures(tableau: t)
                        if liaison.choixLecture != nil || liaison.demo {
                            Pastilles(titre: "Mode de lecture", choix: ModeLecture.allCases.map { (valeur: $0, nom: $0.nom) }, valeur: Binding(get: { liaison.lecture }, set: { liaison.lire($0) }), permis: liaison.permis)
                        }
                    }
                    .foregroundStyle(Color(Palette.texte))
                    .padding(F.s)
                    .animation(.snappy, value: liaison.blocage)
                }
            }
            .ecran("En direct")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { fermer() } }
                if let c = liaison.tableau.consommation() {
                    ToolbarItem(placement: .primaryAction) { Puce(texte: "\(Textes.nombre(c, max: 0)) kWh/100", icone: c < 0 ? "arrow.down.left" : "bolt.fill").accessibilityLabel("\(Textes.nombre(c, max: 0)) kilowattheures pour 100 kilomètres") }
                }
            }
        }
        .onAppear { liaison.directOuvert = true }
        // En attendant le contact, l'iPhone se verrouille comme d'habitude, et le boîtier est rendu.
        .onChange(of: liaison.blocage == .contact, initial: true) { _, attend in UIApplication.shared.isIdleTimerDisabled = !attend }
        .sheet(isPresented: $boitier) { BoitierVue() }
        .onDisappear { liaison.directOuvert = false; UIApplication.shared.isIdleTimerDisabled = false }
    }
}

// MARK: Compteur

/// Des traits en couronne, allumés jusqu'à la valeur.
private struct Graduations: Shape {
    var part: Double
    var nombre = 76
    var animatableData: Double { get { part } set { part = newValue } }

    func path(in r: CGRect) -> Path {
        let (c, rayon) = Arc.centre(r)
        return Path { p in
            for i in 0..<nombre where Double(i) / Double(nombre - 1) <= part + 0.0001 {
                let angle = CGFloat((150 + 240 * Double(i) / Double(nombre - 1)) * Double.pi / 180), long: CGFloat = i % 10 == 0 ? 21 : 13
                p.move(to: CGPoint(x: c.x + cos(angle) * rayon, y: c.y + sin(angle) * rayon))
                p.addLine(to: CGPoint(x: c.x + cos(angle) * (rayon - long), y: c.y + sin(angle) * (rayon - long)))
            }
        }
    }
}

private struct Compteur: View {
    let tableau: TableauDeBord
    let etat: EtatBoitier
    @Environment(\.accessibilityReduceMotion) private var calme
    /// À l'ouverture, les traits s'allument tous puis retombent, comme au démarrage d'une voiture.
    @State private var balayage = 0.0

    private static let haut = 150.0
    /// La puissance va de 60 kW récupérés à 100 kW fournis.
    private static func place(_ kw: Double) -> Double { min(max((kw + 60) / 160, 0), 1) }

    var body: some View {
        let v = tableau.vitesse(), p = tableau.puissance(), rapport = tableau.lue(.rapport, age: 15).flatMap { Rapport(rawValue: Int($0)) }
        ZStack {
            Graduations(part: 1).stroke(Color(Palette.relief), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            Graduations(part: max(balayage, v.map { max(0.001, $0.valeur / Self.haut) } ?? -1))
                .stroke(AngularGradient(colors: [Color(Palette.marqueBasse), Color(Palette.marqueVive), Color(Palette.texte)], center: .init(x: 0.5, y: 0.6), startAngle: .degrees(150), endAngle: .degrees(390)),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .animation(calme ? nil : .smooth(duration: 0.4), value: v?.valeur)
            puissance(p).padding(F.l)
            VStack(spacing: 0) {
                Text(v.map { Textes.nombre($0.valeur, max: 0) } ?? "–").font(.large(76)).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: 190).frame(height: 76)
                HStack(spacing: F.xxs) {
                    if v?.gps == true { Image(systemName: "location.fill").font(.caption) }
                    Text("km/h").font(.large(.subheadline))
                }
                .foregroundStyle(Color(Palette.texteDoux))
                if let p {
                    let rend = p < 0
                    Label { Text("\(Textes.nombre(abs(p), max: 0)) kW").font(.large(.title3)) } icon: { Image(systemName: rend ? "arrow.down.left" : "arrow.up.right").font(.headline.weight(.bold)).contentTransition(.symbolEffect(.replace)) }
                        .foregroundStyle(Color(rend ? Affichage12V.enCharge.encre : Palette.marque)).padding(.top, F.s)
                } else {
                    StatutBoitier().font(.headline).padding(.top, F.s)
                }
            }
            .offset(y: -F.m)
        }
        .frame(height: 300)
        .overlay(alignment: .bottom) {
            VStack(spacing: F.xs) {
                VoitureEnRoute(vitesse: v?.valeur ?? 0, puissance: p, niveau: tableau.lue(.charge), lecture: etat == .lecture).frame(width: 165)
                Selecteur(rapport: rapport, mode: tableau.lue(.mode).flatMap { ModeConduite(rawValue: Int($0)) }, parking: tableau.lue(.freinParking).map { $0 > 0 } ?? false)
            }
        }
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Compteur")
        .accessibilityValue(Self.dire(v?.valeur, p, rapport))
        .accessibilityIdentifier("compteur")
        .onAppear {
            guard !calme else { return }
            withAnimation(.easeOut(duration: 0.6)) { balayage = 1 } completion: { withAnimation(.easeInOut(duration: 0.6)) { balayage = 0 } }
        }
    }

    private static func dire(_ v: Double?, _ p: Double?, _ r: Rapport?) -> String {
        var l: [String] = []
        if let v { l.append("\(Textes.nombre(v, max: 0)) kilomètres-heure") }
        if let p { l.append("\(Textes.nombre(abs(p), max: 0)) kilowatts \(p < 0 ? "récupérés" : "consommés")") }
        if let r { l.append(r.nom) }
        return l.joined(separator: ", ")
    }

    /// Le fond plus clair montre ce que la batterie accepte à cette température : elle récupère moins quand elle est froide ou pleine.
    private func puissance(_ p: Double?) -> some View {
        let zero = Self.place(0), ici = Self.place(p ?? 0)
        let permis = (de: Self.place(tableau.lue(.rechargePermise) ?? -60), a: Self.place(tableau.lue(.puissancePermise) ?? 100))
        return ZStack {
            Arc(a: 1).stroke(Color(Palette.trait), style: StrokeStyle(lineWidth: F.xs, lineCap: .round))
            Arc(de: permis.de, a: permis.a).stroke(Color(Palette.relief), style: StrokeStyle(lineWidth: F.xs, lineCap: .round))
            if p != nil {
                Arc(de: min(zero, ici), a: max(zero, ici)).stroke(Color(ici < zero ? Affichage12V.enCharge.encre : Palette.marqueVive), style: StrokeStyle(lineWidth: F.xs, lineCap: .round))
            }
            Arc(de: zero, a: zero + 0.0001).stroke(Color(Palette.texte), style: StrokeStyle(lineWidth: F.s, lineCap: .butt))
        }
        .animation(calme ? nil : .smooth(duration: 0.5), value: p)
    }
}

/// P R N D, le mode de conduite et le frein de stationnement.
private struct Selecteur: View {
    let rapport: Rapport?
    let mode: ModeConduite?
    let parking: Bool
    @Namespace private var pastille

    var body: some View {
        HStack(spacing: F.s) {
            HStack(spacing: 0) {
                ForEach(Rapport.allCases, id: \.self) { r in
                    Text(r.lettre).font(.large(.subheadline)).frame(width: F.l, height: 30)
                        .foregroundStyle(Color(r == rapport ? Palette.surMarque : Palette.texteDoux))
                        .background { if r == rapport { Capsule().fill(Color(Palette.marqueVive)).matchedGeometryEffect(id: "rapport", in: pastille) } }
                }
            }
            .background(Color(Palette.fond), in: .capsule)
            .animation(.snappy(duration: 0.3), value: rapport)
            if let mode { Puce(texte: mode.nom, icone: mode == .eco ? "leaf.fill" : mode == .sport ? "flag.checkered" : "steeringwheel") }
            if parking { Image(systemName: "parkingsign.brakesignal").font(.headline).foregroundStyle(Color(Affichage12V.urgent.encre)).transition(.scale.combined(with: .opacity)) }
        }
    }
}

/// Dans l'ouverture de la couronne : les roues tournent à la vitesse de la voiture, et l'énergie va vers elles ou en revient.
private struct VoitureEnRoute: View {
    /// En km/h.
    let vitesse: Double
    let puissance: Double?
    let niveau: Double?
    let lecture: Bool
    @Environment(\.accessibilityReduceMotion) private var calme
    @State private var roues = Roues()

    /// Le chemin déjà fait : changer de vitesse ne fait pas sauter les roues.
    private final class Roues {
        var chemin = 0.0, avant: Date?
        func avancer(_ d: Date, _ v: Double) -> Double {
            if let avant { chemin += min(0.1, max(0, d.timeIntervalSince(avant))) * v * 3.4 }
            avant = d
            return chemin
        }
    }

    var body: some View {
        let p = puissance ?? 0
        TimelineView(.animation(minimumInterval: 1 / 30, paused: vitesse < 1 || calme)) { t in
            Voiture(niveau: niveau ?? 0, statut: Color(Affichage12V.enCharge.encre.sombre), allumee: puissance != nil,
                    flux: abs(p) < 2 || vitesse < 1 ? nil : p < 0 ? .depuisRoues : .versRoues, lecture: lecture, avance: roues.avancer(t.date, vitesse), contour: true)
        }
    }
}

// MARK: Pédales

/// Une seule barre : le frein s'allume à gauche, l'accélérateur avance vers la droite.
private struct Pedales: View {
    let accelerateur: Double?
    let freine: Bool?
    @Environment(\.accessibilityReduceMotion) private var calme

    var body: some View {
        let a = min(max((accelerateur ?? 0) / 100, 0), 1)
        HStack(spacing: F.s) {
            Image(systemName: "pedal.brake.fill").foregroundStyle(Color(freine == true ? Affichage12V.urgent.encre : Palette.texteDoux)).symbolEffect(.bounce, value: freine == true)
            GeometryReader { g in
                let tiers = g.size.width / 3 - 2
                HStack(spacing: 4) {
                    Capsule().fill(Color(freine == true ? Affichage12V.urgent.encre : Palette.relief)).frame(width: tiers)
                        .animation(.easeOut(duration: 0.15), value: freine)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(Palette.relief))
                        if a > 0.005 { Capsule().fill(Color(Palette.marqueVive)).frame(width: max(F.s, (g.size.width - tiers - 4) * a)) }
                    }
                    .animation(calme ? nil : .smooth(duration: 0.3), value: a)
                }
            }
            .frame(height: F.s)
            Image(systemName: "pedal.accelerator.fill").foregroundStyle(Color(a > 0.005 ? Palette.marque : Palette.texteDoux))
        }
        .font(.title3)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .carte(F.s, rayon: F.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pédales")
        .accessibilityValue("\(freine.map { $0 ? "Frein appuyé" : "Frein relâché" } ?? "Frein inconnu"), accélérateur \(accelerateur.map { "\(Textes.nombre($0, max: 0)) %" } ?? "inconnu")")
    }
}

// MARK: Courbe

/// La dernière minute, qui défile sans à-coup.
private struct CarteCourbe: View {
    let choix: Serie
    let tableau: TableauDeBord
    @Environment(\.accessibilityReduceMotion) private var calme
    @Environment(\.dynamicTypeSize) private var taille

    var body: some View {
        let points = choix.points(tableau)
        let nom = Label(choix.nom, systemImage: choix.icone).font(.footnote.weight(.semibold)).foregroundStyle(Color(Palette.texteDoux)).lineLimit(1)
        VStack(alignment: .leading, spacing: F.xs) {
            if taille.isAccessibilitySize { nom }
            HStack(alignment: .firstTextBaseline) {
                Valeur(texte: choix.texte(tableau), police: .large(.title), unite: .large(.subheadline))
                Spacer(minLength: F.xs)
                if !taille.isAccessibilitySize { nom }
            }
            TimelineView(.animation(minimumInterval: calme ? 1 : 1 / 30)) { t in
                Canvas { c, taille in dessiner(c, taille, points, t.date) }
            }
            .frame(height: 110)
        }
        .carte(17)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(choix.nom), dernière minute").accessibilityValue(choix.texte(tableau))
        .accessibilityIdentifier("courbeDirect")
    }

    private func dessiner(_ c: GraphicsContext, _ taille: CGSize, _ points: [TableauDeBord.Point], _ maintenant: Date) {
        let v = points.map(\.valeur), e = choix.etendue
        // Une plage serrée autour des valeurs lues, sans jamais grossir un bruit de capteur.
        let (mini, maxi) = (v.min() ?? e.lowerBound, v.max() ?? e.upperBound), large = (e.upperBound - e.lowerBound) * 0.2
        let bas = e.lowerBound == 0 ? 0 : min(mini, (mini + maxi) / 2 - large / 2, e.lowerBound < 0 ? 0 : .infinity)
        let haut = max(maxi, bas + large, (mini + maxi) / 2 + large / 2)
        func y(_ x: Double) -> Double { 4 + (taille.height - 8) * (1 - (x - bas) / (haut - bas)) }
        func x(_ d: Date) -> Double { (taille.width - 6) * (1 - maintenant.timeIntervalSince(d) / TableauDeBord.memoire) }
        if bas <= 0, haut >= 0 {
            c.stroke(Path { $0.move(to: CGPoint(x: 0, y: y(0))); $0.addLine(to: CGPoint(x: taille.width, y: y(0))) }, with: .color(Color(Palette.lisereHaut)), lineWidth: 1)
        }
        guard let premier = points.first, let dernier = points.last, points.count > 1 else { return }
        let ligne = Path { p in
            p.move(to: CGPoint(x: x(premier.date), y: y(premier.valeur)))
            for q in points.dropFirst() { p.addLine(to: CGPoint(x: x(q.date), y: y(q.valeur))) }
        }
        var surface = ligne
        surface.addLine(to: CGPoint(x: x(dernier.date), y: y(max(bas, min(0, haut)))))
        surface.addLine(to: CGPoint(x: x(premier.date), y: y(max(bas, min(0, haut)))))
        surface.closeSubpath()
        c.fill(surface, with: .color(Color(Palette.marqueVive).opacity(0.21)))
        c.stroke(ligne, with: .color(Color(Palette.marque)), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        let bout = CGPoint(x: x(dernier.date), y: y(dernier.valeur))
        c.fill(Path(ellipseIn: CGRect(x: bout.x - 5, y: bout.y - 5, width: 10, height: 10)), with: .color(Color(Palette.texte)))
    }
}

// MARK: Tuiles

/// Une valeur et sa petite jauge. Touchée, elle passe dans la grande courbe.
private struct TuileVive: View {
    let quoi: Serie
    let tableau: TableauDeBord
    let choisie: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var calme

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: F.xs) {
                HStack(spacing: F.xxs) {
                    Image(systemName: quoi.icone).font(.footnote.weight(.semibold)).foregroundStyle(Color(Palette.marque))
                    Text(quoi.nom).font(.footnote.weight(.medium)).foregroundStyle(Color(Palette.texteDoux)).lineLimit(1).minimumScaleFactor(0.7).ligne(.footnote)
                }
                Valeur(texte: quoi.texte(tableau)).foregroundStyle(Color(Palette.texte)).ligne(.large(.title3))
                jauge.frame(height: F.xxs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .carte(F.s, rayon: F.m)
            .overlay { if choisie { RoundedRectangle(cornerRadius: F.m, style: .continuous).strokeBorder(Color(Palette.marqueVive), lineWidth: 2) } }
        }
        .buttonStyle(Pression())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(quoi.nom).accessibilityValue(quoi.texte(tableau))
        .accessibilityAddTraits(choisie ? [.isButton, .isSelected] : .isButton)
    }

    private var jauge: some View {
        let e = quoi.etendue, v = quoi.valeur(tableau)
        func place(_ x: Double) -> Double { min(max((x - e.lowerBound) / (e.upperBound - e.lowerBound), 0), 1) }
        let zero = e.lowerBound < 0 ? place(0) : 0, ici = v.map(place) ?? zero
        return GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(Palette.relief))
                if v != nil {
                    Capsule().fill(Color(ici < zero ? Affichage12V.enCharge.encre : Palette.marqueVive))
                        .frame(width: max(F.xxs, abs(ici - zero) * g.size.width)).offset(x: min(ici, zero) * (g.size.width - F.xxs))
                }
            }
            .animation(calme ? nil : .smooth(duration: 0.4), value: ici)
        }
    }
}

// MARK: Châssis

/// La voiture vue de dessus : chaque roue et sa vitesse, la force qui pousse les passagers, et la pression des freins.
private struct Chassis: View {
    let tableau: TableauDeBord
    @Environment(\.accessibilityReduceMotion) private var calme
    private static let roues: [[Direct]] = [[.roueAVG, .roueAVD], [.roueARG, .roueARD]]
    /// Le bord de la cible vaut 0,6 g.
    private static let bord = 0.6

    var body: some View {
        let freins = tableau.lue(.pressionFrein, age: 15), force = self.force
        VStack(spacing: F.s) {
            HStack(spacing: F.s) {
                cote(0)
                cible(force).frame(width: 110, height: 144)
                cote(1)
            }
            HStack(spacing: F.s) {
                Image(systemName: "pedal.brake.fill").foregroundStyle(Color((freins ?? 0) > 1 ? Affichage12V.urgent.encre : Palette.texteDoux))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(Palette.relief))
                        if let freins, freins > 0.5 { Capsule().fill(Color(Affichage12V.urgent.encre)).frame(width: max(F.s, g.size.width * min(1, freins / 80))) }
                    }
                }
                .frame(height: F.s)
                Text(freins.map { "\(Textes.nombre(max(0, $0), max: 0)) bar" } ?? "–").font(.large(.subheadline)).monospacedDigit().frame(minWidth: 55, alignment: .trailing)
            }
            .animation(calme ? nil : .smooth(duration: 0.25), value: freins)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .carte(17)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Roues et freins")
        .accessibilityValue(dire(freins, force))
        .accessibilityIdentifier("chassis")
    }

    /// En g : vers la gauche, vers l'avant.
    private var force: (x: Double, y: Double)? {
        guard let a = tableau.lue(.acceleration, age: 15) else { return nil }
        return ((tableau.lue(.lateral, age: 15) ?? 0) / 9.81, a / 9.81)
    }

    private func cote(_ k: Int) -> some View {
        VStack(spacing: F.l) {
            ForEach(0..<2, id: \.self) { l in
                let v = tableau.lue(Self.roues[l][k], age: 15)
                VStack(spacing: 0) {
                    Text(v.map { Textes.nombre($0, min: 1, max: 1) } ?? "–").font(.large(.title3)).monospacedDigit().contentTransition(.numericText())
                    Text("km/h").font(.caption).foregroundStyle(Color(Palette.texteDoux))
                }
                .animation(calme ? nil : .snappy(duration: 0.25), value: v)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func cible(_ f: (x: Double, y: Double)?) -> some View {
        GeometryReader { g in
            let l = g.size.width, h = g.size.height, r = l * 0.3
            ZStack {
                RoundedRectangle(cornerRadius: F.l, style: .continuous).fill(Color(Palette.relief)).frame(width: l * 0.72)
                ForEach(0..<4, id: \.self) { i in
                    Capsule().fill(Color(Palette.texteDoux)).frame(width: F.s, height: F.l)
                        .position(x: i % 2 == 0 ? l * 0.11 : l * 0.89, y: i < 2 ? h * 0.22 : h * 0.78)
                }
                ForEach([1, 0.5], id: \.self) { k in Circle().stroke(Color(Palette.lisereHaut), lineWidth: 1).frame(width: 2 * r * k, height: 2 * r * k) }
                if let f {
                    // Les passagers partent à l'opposé : en avant au freinage, à droite dans un virage à gauche.
                    let n = max(1, (f.x * f.x + f.y * f.y).squareRoot() / Self.bord)
                    Circle().fill(Color(Palette.marqueVive)).frame(width: F.s, height: F.s)
                        .offset(x: f.x / Self.bord / n * r, y: f.y / Self.bord / n * r)
                        .animation(calme ? nil : .spring(duration: 0.35, bounce: 0.2), value: f.x + 10 * f.y)
                }
            }
            .frame(width: l, height: h)
        }
    }

    private func dire(_ freins: Double?, _ f: (x: Double, y: Double)?) -> String {
        var l = zip(Self.roues.joined(), ["avant gauche", "avant droite", "arrière gauche", "arrière droite"]).compactMap { d, n in tableau.lue(d, age: 15).map { "\(n) \(Textes.nombre($0, max: 0)) kilomètres-heure" } }
        if let freins { l.append("freins \(Textes.nombre(max(0, freins), max: 0)) bars") }
        if let f { l.append("\(f.y < 0 ? "ralentit" : "accélère") de \(Textes.nombre(abs(f.y), min: 1, max: 1)) g") }
        return l.isEmpty ? "–" : l.joined(separator: ", ")
    }
}

// MARK: Températures

/// Toutes sur la même échelle, de la plus froide à la plus chaude.
private struct Temperatures: View {
    let tableau: TableauDeBord
    private static let lignes: [Direct] = [.exterieur, .moteur, .stator, .rotor, .onduleur, .eauMoteur, .eauTraction, .eauChauffage, .convertisseur, .batterie12V]
    private static let noms: [Direct: String] = [.exterieur: "Extérieur", .moteur: "Moteur", .stator: "Stator", .rotor: "Rotor", .onduleur: "Onduleur", .eauMoteur: "Eau, moteur", .eauTraction: "Eau, traction", .eauChauffage: "Eau, chauffage", .convertisseur: "Convertisseur", .batterie12V: "Batterie 12 V"]

    var body: some View {
        VStack(spacing: F.s) {
            if let b = tableau.lue(.batterie) { ligne("Batterie", b, tableau.lue(.batterieMin) ?? b, tableau.lue(.batterieMax) ?? b) }
            ForEach(Self.lignes, id: \.self) { d in
                if let v = tableau.lue(d) { ligne(Self.noms[d] ?? d.nom, v, v, v) }
            }
        }
        .frame(maxWidth: .infinity)
        .overlay { if tableau.lue(.batterie) == nil { Label("–", systemImage: "thermometer.medium").foregroundStyle(Color(Palette.texteDoux)) } }
        .frame(minHeight: F.l)
        .carte(17)
    }

    private func ligne(_ nom: String, _ v: Double, _ mini: Double, _ maxi: Double) -> some View {
        func place(_ x: Double) -> Double { min(max((x + 10) / 100, 0), 1) }
        let couleur = Color(v < 5 ? Affichage12V.enCharge.encre : v > 75 ? Affichage12V.urgent.encre : Palette.marqueVive)
        return HStack(spacing: F.s) {
            Text(nom).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: 123, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(Palette.relief)).frame(height: F.xxs)
                    Capsule().fill(couleur).frame(width: max(F.s, (place(maxi) - place(mini)) * g.size.width + F.xs), height: F.s).offset(x: place(mini) * (g.size.width - F.s))
                }
                .frame(maxHeight: .infinity)
                .animation(.smooth, value: v)
            }
            Valeur(texte: "\(Textes.nombre(v, max: 0)) °C", police: .large(.subheadline), unite: .large(.caption)).frame(width: F.xl, alignment: .trailing)
        }
        .frame(minHeight: F.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Température, \(nom)").accessibilityValue("\(Textes.nombre(v, max: 0)) °C")
    }
}
