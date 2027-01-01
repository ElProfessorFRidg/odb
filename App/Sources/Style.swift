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
    func carte(_ marge: CGFloat = F.m, rayon: CGFloat = F.l) -> some View {
        padding(marge).background(Color(Palette.surface), in: .rect(cornerRadius: rayon, style: .continuous))
    }

    func ecran(_ titre: String) -> some View {
        background(Color(Palette.fond)).navigationTitle(titre).navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color(Palette.fond), for: .navigationBar)
    }

    /// Les formulaires natifs, aux couleurs de l'app.
    func formulaire(_ titre: String) -> some View { scrollContentBackground(.hidden).ecran(titre) }
}

struct BoutonPlein: ButtonStyle {
    /// Juste la place du mot, pour tenir à côté d'un texte.
    var court = false
    @Environment(\.isEnabled) private var actif
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, court ? 17 : F.m)
            .frame(maxWidth: court ? nil : .infinity, minHeight: F.xl)
            .foregroundStyle(Color(actif ? Palette.surMarque : Palette.texteDoux))
            .background(Color(actif ? Palette.marqueVive : Palette.relief), in: .capsule)
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: c.isPressed)
    }
}

struct BoutonDoux: ButtonStyle {
    var court = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, court ? 17 : F.m)
            .frame(maxWidth: court ? nil : .infinity, minHeight: F.xl)
            .foregroundStyle(Color(Palette.texte))
            .background(Color(Palette.relief), in: .capsule)
            .scaleEffect(c.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.2), value: c.isPressed)
    }
}

/// Bouton rond de l'en-tête, avec un anneau de progression pendant une lecture.
struct BoutonRond: View {
    let icone: String
    let nom: String
    var plein = false
    var progression: Double?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icone)
                .font(.title3.weight(.bold))
                .foregroundStyle(Color(plein && progression == nil ? Palette.surMarque : plein ? Palette.marque : Palette.texte))
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(width: F.xl, height: F.xl)
                .background(Color(plein && progression == nil ? Palette.marqueVive : Palette.surface), in: .circle)
                .overlay {
                    if let progression {
                        Circle().inset(by: 2).trim(from: 0, to: max(0.03, progression))
                            .stroke(Color(Palette.marque), style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90))
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(nom)
        .accessibilityValue(progression.map { "\(Int($0 * 100)) %" } ?? "")
    }
}

/// Choix en pastilles, orange pour l'option active.
struct Pastilles<T: Hashable>: View {
    let titre: String
    let choix: [(valeur: T, nom: String)]
    @Binding var valeur: T
    @Environment(\.dynamicTypeSize) private var taille

    var body: some View {
        Group {
            if taille.isAccessibilitySize {
                ScrollView(.horizontal, showsIndicators: false) { rangee(large: false) }
            } else { rangee(large: true) }
        }
        .padding(F.xxs)
        .background(Color(Palette.surface), in: .capsule)
        .clipShape(.capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(titre)
    }

    private func rangee(large: Bool) -> some View {
        HStack(spacing: F.xxs) {
            ForEach(choix, id: \.valeur) { c in
                let actif = c.valeur == valeur
                Button { withAnimation(.snappy) { valeur = c.valeur } } label: {
                    Text(c.nom)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, large ? F.xxs : F.s)
                        .frame(maxWidth: large ? .infinity : nil, minHeight: 45)
                        .foregroundStyle(Color(actif ? Palette.surMarque : Palette.texteDoux))
                        .background { if actif { Capsule().fill(Color(Palette.marqueVive)) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(c.nom == "Temp." ? "Température" : c.nom)
                .accessibilityAddTraits(actif ? .isSelected : [])
            }
        }
    }
}

// MARK: Graphiques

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

    var body: some View {
        ZStack {
            Circle().stroke(Color(Palette.relief), lineWidth: epaisseur)
            Circle().trim(from: 0, to: min(max(part, 0), 1)).stroke(couleur, style: StrokeStyle(lineWidth: epaisseur, lineCap: .round)).rotationEffect(.degrees(-90))
            centre
        }
        .padding(epaisseur / 2)
    }
}

/// La grosse batterie, en dix cellules qui se remplissent.
struct Cellules: View {
    let niveau: Double
    var body: some View {
        HStack(spacing: F.xxs) {
            HStack(spacing: F.xxs) {
                ForEach(0..<10, id: \.self) { i in
                    let part = min(max(niveau / 10 - Double(i), 0), 1)
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: F.xs, style: .continuous).fill(Color(Palette.relief))
                            .overlay(alignment: .bottom) { Rectangle().fill(Color(Palette.marqueVive)).frame(height: g.size.height * part) }
                            .clipShape(.rect(cornerRadius: F.xs, style: .continuous))
                    }
                }
            }
            Capsule().fill(Color(niveau >= 100 ? Palette.marqueVive : Palette.relief)).frame(width: F.xxs, height: F.m)
        }
        .frame(height: 45)
        .accessibilityHidden(true)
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
                Text(valeur).font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(Color(Palette.texte)).contentTransition(.numericText())
                Text(nom).font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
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
        Image(systemName: nom).font(.title3).foregroundStyle(Color(Palette.marque)).frame(height: F.l).dynamicTypeSize(...DynamicTypeSize.accessibility1)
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
            .background(Color(Palette.surface), in: .rect(cornerRadius: F.l, style: .continuous))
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
            Image(systemName: icone).foregroundStyle(Color(couleur)).frame(minWidth: F.m).accessibilityHidden(true)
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
                Image(systemName: icone).foregroundStyle(Color(couleur)).frame(minWidth: F.m + F.xxs)
                Text(nom).fontWeight(.medium)
                Spacer(minLength: F.xxs)
                Text(valeur).fontWeight(.bold).monospacedDigit().contentTransition(.numericText())
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(minHeight: F.xl)
            HStack(spacing: F.xxs) { bouton("minus", -1); bouton("plus", 1) }
        }
        .padding(.vertical, F.xxs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nom)
        .accessibilityValue(valeur)
        .accessibilityAdjustableAction { changer($0 == .increment ? 1 : -1) }
    }

    private func bouton(_ i: String, _ sens: Double) -> some View {
        Button { withAnimation(.snappy) { changer(sens) } } label: {
            Image(systemName: i).font(.body.weight(.bold)).foregroundStyle(Color(Palette.texte))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: 45, height: 45).background(Color(Palette.relief), in: .circle)
        }
        .buttonStyle(.plain)
    }
}
