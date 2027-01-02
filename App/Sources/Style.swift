import SwiftUI
import UIKit
import VoltaCoeur

/// Espacements, rayons et tailles de blocs : la suite de Fibonacci.
enum F {
    static let xxs: CGFloat = 5
    static let xs: CGFloat = 8
    static let s: CGFloat = 13
    static let m: CGFloat = 21
    static let l: CGFloat = 34
    static let xl: CGFloat = 55
    static let xxl: CGFloat = 89
    static let graphe: CGFloat = 233
}

extension Color {
    init(_ t: Teinte) {
        self.init(uiColor: UIColor { c in
            let h = c.userInterfaceStyle == .dark ? t.sombre : t.clair
            return UIColor(red: CGFloat(h >> 16 & 0xFF) / 255, green: CGFloat(h >> 8 & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: 1)
        })
    }

    /// Une couleur qui ne dépend pas du thème.
    init(_ h: UInt32) { self.init(red: Double(h >> 16 & 0xFF) / 255, green: Double(h >> 8 & 0xFF) / 255, blue: Double(h & 0xFF) / 255) }
}

extension Font {
    /// Titres et nombres : larges et très gras, à chiffres de largeur fixe.
    static func large(_ s: Font.TextStyle) -> Font { .system(s, weight: .heavy).width(.expanded).monospacedDigit() }
    static func large(_ taille: CGFloat) -> Font { .system(size: taille, weight: .heavy).width(.expanded).monospacedDigit() }
}

extension Affichage12V {
    var icone: String {
        switch self {
        case .bonne: "checkmark.circle.fill"
        case .surveiller: "eye.fill"
        case .faible: "exclamationmark.triangle.fill"
        case .urgent: "exclamationmark.octagon.fill"
        case .inconnu: "questionmark.circle.fill"
        case .enCharge: "bolt.fill"
        }
    }
}

extension Alerte {
    var affichage: Affichage12V {
        switch type {
        case .urgent: .urgent
        case .faible: .faible
        case .surveiller, .chargeBasse: .surveiller
        case .aucuneMesure: .inconnu
        }
    }
}

extension Grandeur {
    var icone: String {
        switch self {
        case .tension12V, .tension12VVoiture: "minus.plus.batteryblock.fill"
        case .charge: "battery.75percent"
        case .sante: "heart.fill"
        case .energie: "bolt.fill"
        case .tensionPack: "powerplug.fill"
        case .courantPack: "arrow.left.arrow.right"
        case .temperature: "thermometer.medium"
        case .celluleMin, .celluleMax: "square.grid.3x3.fill"
        case .kilometrage: "road.lanes"
        case .temperatureExterieure: "cloud.sun.fill"
        case .cableBranche: "ev.plug.ac.type.2"
        }
    }
}

// MARK: Surfaces et boutons

extension View {
    /// Fond de carte : un dégradé très léger et un fin contour.
    func surface(_ forme: some InsettableShape) -> some View {
        background {
            forme.fill(LinearGradient(colors: [Color(Palette.surfaceHaute), Color(Palette.surface)], startPoint: .top, endPoint: .bottom))
                .overlay { forme.strokeBorder(Color(Palette.lisere)) }
        }
    }

    func carte(_ marge: CGFloat = F.m, rayon: CGFloat = F.l) -> some View {
        padding(marge).surface(RoundedRectangle(cornerRadius: rayon, style: .continuous)).contentShape(.rect(cornerRadius: rayon, style: .continuous))
    }

    func ecran(_ titre: String) -> some View {
        background(Color(Palette.fond)).navigationTitle(titre).navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(Palette.fond), for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(titre).font(.large(.headline)).foregroundStyle(Color(Palette.texte)).lineLimit(1).minimumScaleFactor(0.6)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityAddTraits(.isHeader)
                }
            }
    }

    /// Les formulaires natifs, aux couleurs de l'app.
    func formulaire(_ titre: String) -> some View { scrollContentBackground(.hidden).ecran(titre) }

    /// Une page d'onglet : son en-tête reste en haut, et le contenu s'arrête au-dessus de la barre flottante.
    func racine(_ titre: String) -> some View {
        contentMargins(.bottom, BarreOnglets.place, for: .scrollContent)
            .ignoresSafeArea(.container, edges: .bottom)
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(Palette.fond))
            .toolbar(.hidden, for: .navigationBar)
            .navigationTitle(titre)
    }

    /// Arrivée au lancement : les cartes montent l'une après l'autre.
    func arrivee(_ i: Int, _ visible: Bool) -> some View { modifier(Arrivee(rang: i, visible: visible)) }

    /// À partir d'iOS 18, la page s'ouvre depuis la carte touchée.
    @ViewBuilder func depart(_ d: Destination) -> some View {
        if #available(iOS 18, *) { modifier(Depart(destination: d)) } else { self }
    }
}

private struct Arrivee: ViewModifier {
    let rang: Int
    let visible: Bool
    @Environment(\.accessibilityReduceMotion) private var calme
    func body(content: Content) -> some View {
        content.opacity(visible ? 1 : 0).offset(y: visible || calme ? 0 : F.l)
            .animation(calme ? nil : .smooth(duration: 0.5).delay(Double(rang) * 0.07), value: visible)
    }
}

extension EnvironmentValues {
    /// Relie chaque carte à la page qu'elle ouvre.
    @Entry var espace: Namespace.ID?
}

@available(iOS 18, *)
private struct Depart: ViewModifier {
    let destination: Destination
    @Environment(\.espace) private var espace
    func body(content: Content) -> some View {
        if let espace { content.matchedTransitionSource(id: destination, in: espace) { $0.clipShape(RoundedRectangle(cornerRadius: F.l)) } } else { content }
    }
}

/// Une carte s'enfonce un peu sous le doigt.
struct Pression: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.97 : 1).animation(.snappy(duration: 0.2), value: c.isPressed)
    }
}

struct BoutonPlein: ButtonStyle {
    /// Juste la place du mot, pour tenir à côté d'un texte.
    var court = false
    @Environment(\.isEnabled) private var actif
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.body.weight(.bold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, court ? 17 : F.m)
            .frame(maxWidth: court ? nil : .infinity, minHeight: F.xl)
            .foregroundStyle(Color(actif ? Palette.surMarque : Palette.texteDoux))
            .background(Color(actif ? Palette.marqueVive : Palette.relief), in: .capsule)
            .scaleEffect(c.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.2), value: c.isPressed)
            .animation(.smooth(duration: 0.25), value: actif)
    }
}

struct BoutonDoux: ButtonStyle {
    var court = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.body.weight(.bold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, court ? 17 : F.m)
            .frame(maxWidth: court ? nil : .infinity, minHeight: F.xl)
            .foregroundStyle(Color(Palette.texte))
            .background { Capsule().fill(Color(Palette.relief)).overlay { Capsule().strokeBorder(Color(Palette.lisere)) } }
            .scaleEffect(c.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.2), value: c.isPressed)
    }
}

/// Titre d'une page d'onglet, et ses boutons réunis dans une capsule.
struct Entete<Sous: View, Boutons: View>: View {
    let titre: String
    @ViewBuilder let sous: Sous
    @ViewBuilder let boutons: Boutons

    var body: some View {
        HStack(spacing: F.xs) {
            VStack(alignment: .leading, spacing: 0) {
                Text(titre).font(.system(.largeTitle, weight: .black).width(.expanded)).foregroundStyle(Color(Palette.texte))
                    .lineLimit(1).minimumScaleFactor(0.5).accessibilityAddTraits(.isHeader)
                sous
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            Spacer(minLength: 0)
            if Boutons.self != EmptyView.self { HStack(spacing: 0) { boutons }.surface(Capsule()) }
        }
        .frame(minHeight: F.xl)
        .padding(.leading, F.m).padding(.trailing, F.s).padding(.vertical, F.xxs)
    }
}

extension Entete where Sous == EmptyView {
    init(_ titre: String, @ViewBuilder boutons: () -> Boutons) { self.init(titre: titre, sous: {}, boutons: boutons) }
}

/// Bouton rond de l'en-tête, avec un anneau de progression pendant une lecture.
struct BoutonRond: View {
    let icone: String
    let nom: String
    var plein = false
    var progression: Double?
    let action: () -> Void

    var body: some View {
        let repos = plein && progression == nil
        Button(action: action) {
            Image(systemName: icone)
                .font(.title3.weight(.bold))
                .symbolEffect(.pulse, isActive: progression != nil)
                .foregroundStyle(Color(repos ? Palette.surMarque : plein ? Palette.marque : Palette.texte))
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(width: F.xl, height: F.xl)
                .background { if plein { Circle().fill(Color(Palette.marqueVive)).scaleEffect(repos ? 1 : 0.01).opacity(repos ? 1 : 0) } }
                .overlay {
                    if let progression {
                        Circle().inset(by: 3.5).stroke(Color(Palette.relief), lineWidth: F.xxs)
                        Circle().inset(by: 3.5).trim(from: 0, to: max(0.03, progression))
                            .stroke(Color(Palette.marqueVive), style: StrokeStyle(lineWidth: F.xxs, lineCap: .round)).rotationEffect(.degrees(-90))
                            .animation(.smooth(duration: 0.4), value: progression)
                    }
                }
                .contentShape(.circle)
                .animation(.snappy, value: repos)
        }
        .buttonStyle(Pression())
        .accessibilityLabel(nom)
        .accessibilityValue(progression.map { "\(Int($0 * 100)) %" } ?? "")
    }
}

/// Barre flottante des trois onglets. La pastille glisse vers l'onglet choisi.
struct BarreOnglets: View {
    /// Hauteur à laisser libre sous le contenu, depuis le bas de l'écran.
    static let place: CGFloat = 97
    static let onglets = [("Accueil", "car.fill"), ("Historique", "chart.xyaxis.line"), ("Réglages", "gearshape.fill")]
    @Binding var onglet: Int
    @State private var touches = [0, 0, 0]
    @Namespace private var pastille

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(Self.onglets.enumerated()), id: \.offset) { i, o in
                Button {
                    touches[i] += 1
                    onglet = i
                } label: {
                    Image(systemName: o.1)
                        .font(.system(size: F.m, weight: .semibold))
                        .symbolEffect(.bounce, value: touches[i])
                        .foregroundStyle(Color(i == onglet ? Palette.marque : Palette.texte))
                        .frame(width: F.xxl, height: F.xl)
                        .background { if i == onglet { Capsule().fill(Color(Palette.fond)).matchedGeometryEffect(id: "pastille", in: pastille) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(o.0)
                .accessibilityAddTraits(i == onglet ? .isSelected : [])
                .accessibilityShowsLargeContentViewer { Label(o.0, systemImage: o.1) }
            }
        }
        .padding(F.xxs)
        .surface(Capsule())
        .background { Capsule().fill(Color(Palette.surface)).shadow(color: .black.opacity(0.21), radius: F.s, y: F.xxs) }
        .animation(.snappy(duration: 0.3), value: onglet)
        .sensoryFeedback(.selection, trigger: onglet)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }
}

/// Choix en pastilles. Le fond orange glisse vers l'option active.
struct Pastilles<T: Hashable>: View {
    let titre: String
    let choix: [(valeur: T, nom: String)]
    @Binding var valeur: T
    @Environment(\.dynamicTypeSize) private var taille
    @Namespace private var pastille

    var body: some View {
        Group {
            if taille.isAccessibilitySize {
                ScrollView(.horizontal, showsIndicators: false) { rangee(large: false) }
            } else { rangee(large: true) }
        }
        .padding(F.xxs)
        .surface(Capsule())
        .clipShape(.capsule)
        .sensoryFeedback(.selection, trigger: valeur)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(titre)
    }

    private func rangee(large: Bool) -> some View {
        HStack(spacing: F.xxs) {
            ForEach(choix, id: \.valeur) { c in
                let actif = c.valeur == valeur
                Button { withAnimation(.snappy(duration: 0.3)) { valeur = c.valeur } } label: {
                    Text(c.nom)
                        .font(.subheadline.weight(actif ? .bold : .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, large ? F.xxs : F.s)
                        .frame(maxWidth: large ? .infinity : nil, minHeight: 45)
                        .foregroundStyle(Color(actif ? Palette.surMarque : Palette.texteDoux))
                        .background { if actif { Capsule().fill(Color(Palette.marqueVive)).matchedGeometryEffect(id: "pastille", in: pastille) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(c.nom == "Temp." ? "Température" : c.nom)
                .accessibilityAddTraits(actif ? .isSelected : [])
            }
        }
    }
}

// MARK: Valeurs

/// Un nombre large et gras, suivi de son unité plus petite.
struct Valeur: View {
    let texte: String
    var police = Font.large(.title3)
    var unite = Font.large(.footnote)
    var douce = Color(Palette.texteDoux)

    var body: some View {
        let (n, u) = Self.couper(texte)
        Text("\(Text(n).font(police))\(Text(u.isEmpty ? "" : "\u{00A0}" + u).font(unite).foregroundStyle(douce))")
            .lineLimit(1).minimumScaleFactor(0.55)
    }

    /// « 93,1 % » donne « 93,1 » et « % ». « À surveiller » reste entier.
    static func couper(_ t: String) -> (String, String) {
        guard let i = t.lastIndex(where: { $0 == " " || $0 == "\u{00A0}" }), t[..<i].contains(where: \.isNumber), !t[i...].contains(where: \.isNumber) else { return (t, "") }
        return (String(t[..<i]), String(t[t.index(after: i)...]))
    }
}

/// Petite étiquette à chasse fixe.
struct Puce: View {
    let texte: String
    var icone: String?
    var encre = Color(Palette.texte)
    var fond = Color(Palette.relief)

    var body: some View {
        HStack(spacing: F.xxs) {
            if let icone { Image(systemName: icone).imageScale(.small) }
            Text(texte)
        }
        .font(.system(.footnote, design: .monospaced, weight: .semibold))
        .lineLimit(1)
        .foregroundStyle(encre)
        .padding(.horizontal, 11).frame(minHeight: 29)
        .background(fond, in: .capsule)
    }
}

/// Rien à montrer : un cadre en pointillés, une icône, un mot.
struct Vide: View {
    let icone: String
    let texte: String
    var hauteur = F.graphe

    var body: some View {
        VStack(spacing: F.s) {
            Image(systemName: icone).font(.system(size: 42, weight: .bold)).foregroundStyle(Color(Palette.marque)).accessibilityHidden(true)
            Text(texte).font(.large(.title3)).foregroundStyle(Color(Palette.texte)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: hauteur)
        .padding(F.s)
        .overlay {
            RoundedRectangle(cornerRadius: F.l, style: .continuous).inset(by: 1)
                .stroke(Color(Palette.texteDoux).opacity(0.55), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [F.xs, F.xs]))
        }
    }
}

// MARK: Graphiques

/// Les zones de la 12 V à plat, avec un curseur là où tombe la tension.
struct BarreZones: View {
    let zones: [(de: Double, a: Double, couleur: Color)]
    let position: Double?

    var body: some View {
        GeometryReader { g in
            ForEach(Array(zones.enumerated()), id: \.offset) { _, z in
                Capsule().fill(z.couleur).frame(width: max(0, (z.a - z.de) * g.size.width - 3), height: F.xs).offset(x: z.de * g.size.width, y: F.xxs)
            }
            if let position {
                Capsule().fill(Color(Palette.texte)).overlay { Capsule().strokeBorder(Color(Palette.surface), lineWidth: 2) }
                    .frame(width: 11, height: 18).offset(x: position * (g.size.width - 11))
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(height: 18)
        .animation(.snappy, value: position)
        .accessibilityHidden(true)
    }
}

/// Arc de 240 degrés, ouvert en bas. `de` et `a` vont de 0 à 1.
struct Arc: Shape {
    var de = 0.0
    var a: Double
    var animatableData: AnimatablePair<Double, Double> {
        get { .init(de, a) }
        set { (de, a) = (newValue.first, newValue.second) }
    }

    static func centre(_ r: CGRect) -> (CGPoint, CGFloat) {
        let rayon = min(r.width / 2, r.height / 1.5)
        return (CGPoint(x: r.midX, y: r.minY + rayon), rayon)
    }

    func path(in r: CGRect) -> Path {
        let (c, rayon) = Self.centre(r)
        return Path { $0.addArc(center: c, radius: rayon, startAngle: .degrees(150 + 240 * de), endAngle: .degrees(150 + 240 * a), clockwise: false) }
    }
}

/// Jauge en arc avec zones colorées et curseur.
struct JaugeArc: View {
    /// Position de la valeur, de 0 à 1. `nil` : jauge vide.
    let position: Double?
    var depart = 0.0
    let couleur: Color
    var zones: [(de: Double, a: Double, couleur: Color)] = []
    var epaisseur: CGFloat = F.m
    @Environment(\.accessibilityReduceMotion) private var calme
    @State private var visible = 0.0

    var body: some View {
        let p = min(max(visible, 0), 1)
        ZStack {
            ForEach(Array(zones.enumerated()), id: \.offset) { _, z in
                Arc(de: z.de + 0.006, a: max(z.de + 0.006, z.a - 0.006)).stroke(z.couleur, style: StrokeStyle(lineWidth: F.xxs))
            }
            Group {
                Arc(a: 1).stroke(Color(Palette.relief), style: StrokeStyle(lineWidth: epaisseur, lineCap: .round))
                if position != nil {
                    Arc(de: min(depart, p), a: max(depart, p)).stroke(couleur, style: StrokeStyle(lineWidth: epaisseur, lineCap: .round))
                    Arc(de: p, a: p + 0.0001).stroke(Color(Palette.texte), style: StrokeStyle(lineWidth: epaisseur * 0.5, lineCap: .round))
                }
            }
            .padding(zones.isEmpty ? 0 : epaisseur * 0.5 + F.s)
        }
        .padding((zones.isEmpty ? epaisseur : F.xxs) / 2)
        .onAppear { visible = calme ? position ?? 0 : depart; animer() }
        .onChange(of: position) { animer() }
        .accessibilityHidden(true)
    }

    private func animer() { withAnimation(calme ? nil : .smooth(duration: 0.6)) { visible = position ?? 0 } }
}

/// Anneau fermé pour un pourcentage.
struct Anneau<Centre: View>: View {
    let part: Double
    var couleur = Color(Palette.marque)
    var epaisseur: CGFloat = F.xs
    @ViewBuilder let centre: Centre
    @Environment(\.accessibilityReduceMotion) private var calme
    @State private var visible = 0.0

    private func remplir(attente: Double) {
        withAnimation(calme ? nil : .smooth(duration: 0.8).delay(attente)) { visible = min(max(part, 0), 1) }
    }

    var body: some View {
        ZStack {
            Circle().stroke(Color(Palette.relief), lineWidth: epaisseur)
            Circle().trim(from: 0, to: visible).stroke(couleur, style: StrokeStyle(lineWidth: epaisseur, lineCap: .round)).rotationEffect(.degrees(-90))
            centre
        }
        .padding(epaisseur / 2)
        .onAppear { remplir(attente: 0.2) }
        .onChange(of: part) { remplir(attente: 0) }
    }
}

/// Petite carte : une icône ou un dessin, un nombre, un nom.
struct Tuile<Dessin: View>: View {
    let nom: String
    let valeur: String
    @ViewBuilder let dessin: Dessin

    var body: some View {
        VStack(alignment: .leading, spacing: F.xs) {
            dessin.frame(height: F.l)
            VStack(alignment: .leading, spacing: 0) {
                Valeur(texte: valeur).foregroundStyle(Color(Palette.texte))
                Text(nom).font(.footnote.weight(.medium)).foregroundStyle(Color(Palette.texteDoux)).lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .carte(F.s, rayon: F.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nom)
        .accessibilityValue(valeur)
    }
}

extension Tuile where Dessin == IconeTuile {
    init(_ g: Grandeur, _ valeur: String?) { self.init(nom: g == .tension12VVoiture ? "12 V" : Textes.nom(g), valeur: valeur ?? "–") { IconeTuile(nom: g.icone) } }
    init(nom: String, valeur: String, icone: String) { self.init(nom: nom, valeur: valeur) { IconeTuile(nom: icone) } }
}

struct IconeTuile: View {
    let nom: String
    var body: some View {
        Image(systemName: nom).font(.title3.weight(.semibold)).foregroundStyle(Color(Palette.marque)).frame(height: F.l).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Grille de tuiles : trois par ligne, deux puis une quand le texte grandit.
struct Grille<Contenu: View>: View {
    var colonnes = 3
    @ViewBuilder let contenu: Contenu
    @Environment(\.dynamicTypeSize) private var taille
    var body: some View {
        let n = taille.isAccessibilitySize ? 1 : taille > .xLarge ? min(2, colonnes) : colonnes
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: F.s), count: n), spacing: F.s) { contenu }
    }
}

// MARK: Réglages

/// Carte qui regroupe des lignes, séparées par un trait.
struct Bloc<Contenu: View>: View {
    @ViewBuilder let contenu: Contenu
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { contenu }
            .foregroundStyle(Color(Palette.texte))
            .padding(.horizontal, F.m).padding(.vertical, F.xxs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(RoundedRectangle(cornerRadius: F.l, style: .continuous))
    }
}

struct Trait: View {
    var body: some View { Rectangle().fill(Color(Palette.trait)).frame(height: 1).accessibilityHidden(true) }
}

/// Icône, nom, puis valeur ou réglage à droite.
struct Ligne<Fin: View>: View {
    let icone: String
    let nom: String
    var couleur = Palette.marque
    var valeur = ""
    @ViewBuilder let fin: Fin
    @Environment(\.dynamicTypeSize) private var taille

    var body: some View {
        HStack(spacing: F.s) {
            Pictogramme(nom: icone, couleur: couleur)
            // Texte très agrandi : la valeur passe sous le nom.
            if taille.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 0) {
                    Text(nom).fontWeight(.medium)
                    if !valeur.isEmpty { Text(valeur).foregroundStyle(Color(Palette.texteDoux)) }
                }
                Spacer(minLength: F.xs)
            } else {
                Text(nom).fontWeight(.medium)
                Spacer(minLength: F.xs)
                Text(valeur).monospacedDigit().foregroundStyle(Color(Palette.texteDoux))
            }
            fin
        }
        .frame(minHeight: F.xl)
        .contentShape(.rect)
    }
}

extension Ligne where Fin == Chevron {
    init(_ icone: String, _ nom: String, _ valeur: String = "") { self.init(icone: icone, nom: nom, valeur: valeur) { Chevron() } }
}

/// L'icône d'une ligne, dans un petit carré arrondi.
struct Pictogramme: View {
    let nom: String
    var couleur = Palette.marque
    var body: some View {
        Image(systemName: nom).font(.subheadline.weight(.semibold)).foregroundStyle(Color(couleur))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: F.l, height: F.l)
            .background(Color(Palette.relief), in: .rect(cornerRadius: 11, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Color(Palette.texteDoux)).accessibilityHidden(true)
    }
}

/// Une valeur avec deux boutons ronds, moins et plus.
struct Reglage: View {
    let icone: String
    let nom: String
    let valeur: String
    var couleur = Palette.marque
    let changer: (Double) -> Void
    @Environment(\.dynamicTypeSize) private var taille

    var body: some View {
        let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: F.xs))
        d {
            HStack(spacing: F.xs) {
                Pictogramme(nom: icone, couleur: couleur)
                Text(nom).fontWeight(.medium)
                Spacer(minLength: F.xxs)
                Text(valeur).font(.large(.callout)).contentTransition(.numericText())
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(minHeight: F.xl)
            HStack(spacing: F.xxs) { bouton("minus", -1); bouton("plus", 1) }
        }
        .padding(.vertical, F.xxs)
        .sensoryFeedback(.selection, trigger: valeur)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nom)
        .accessibilityValue(valeur)
        .accessibilityAdjustableAction { changer($0 == .increment ? 1 : -1) }
    }

    private func bouton(_ i: String, _ sens: Double) -> some View {
        Button { withAnimation(.snappy) { changer(sens) } } label: {
            Image(systemName: i).font(.body.weight(.bold)).foregroundStyle(Color(Palette.texte))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 45, height: 45)
                .background { Circle().fill(Color(Palette.relief)).overlay { Circle().strokeBorder(Color(Palette.lisere)) } }
        }
        .buttonStyle(Pression())
    }
}
