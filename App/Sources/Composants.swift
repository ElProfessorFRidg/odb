import SwiftUI
import VoltaCoeur

// MARK: Navigation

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

/// Un travail en cours : une barre qui se remplit, ou un trait qui va et vient quand sa durée ne se devine pas.
struct Avancee: View {
    let part: Double?
    @Environment(\.accessibilityReduceMotion) private var calme
    @State private var loin = false

    var body: some View {
        GeometryReader { g in
            let l = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color(Palette.relief))
                if let part {
                    Capsule().fill(Color(Palette.marqueVive)).frame(width: max(F.xs, l * part)).animation(.smooth(duration: 0.35), value: part).transition(.opacity)
                } else {
                    Capsule().fill(Color(Palette.marqueVive)).frame(width: l * 0.3).offset(x: calme ? l * 0.35 : loin ? l * 0.7 : 0).transition(.opacity)
                        .onAppear { if !calme { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { loin = true } } }
                }
            }
        }
        .frame(height: F.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Avancement")
        .accessibilityValue(part.map { "\(Int($0 * 100)) %" } ?? "En cours")
    }
}

/// Bouton rond de l'en-tête. Pendant un travail, son anneau tourne, puis se remplit dès que l'avancement est connu.
struct BoutonRond: View {
    let icone: String
    let nom: String
    var plein = false
    var occupe = false
    var progression: Double?
    let action: () -> Void

    var body: some View {
        let repos = plein && !occupe
        Button(action: action) {
            Image(systemName: icone)
                .font(.title3.weight(.bold))
                .symbolEffect(.pulse, isActive: occupe)
                .foregroundStyle(Color(repos ? Palette.surMarque : plein ? Palette.marque : Palette.texte))
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(width: F.xl, height: F.xl)
                .background { if plein { Circle().fill(Color(Palette.marqueVive)).scaleEffect(repos ? 1 : 0.01).opacity(repos ? 1 : 0) } }
                .overlay {
                    if occupe {
                        Circle().inset(by: 3.5).stroke(Color(Palette.relief), lineWidth: F.xxs)
                        if let progression { Anneau(part: max(0.03, progression)).animation(.smooth(duration: 0.4), value: progression).transition(.opacity) } else { Tour().transition(.opacity) }
                    }
                }
                .contentShape(.circle)
                .animation(.snappy, value: repos)
        }
        .buttonStyle(Pression())
        .accessibilityLabel(nom)
        .accessibilityValue(occupe ? progression.map { "\(Int($0 * 100)) %" } ?? "En cours" : "")
    }

    private struct Anneau: View {
        let part: Double
        var body: some View {
            Circle().inset(by: 3.5).trim(from: 0, to: part).stroke(Color(Palette.marqueVive), style: StrokeStyle(lineWidth: F.xxs, lineCap: .round)).rotationEffect(.degrees(-90))
        }
    }

    private struct Tour: View {
        @Environment(\.accessibilityReduceMotion) private var calme
        @State private var tourne = false
        var body: some View {
            Anneau(part: 0.25).rotationEffect(.degrees(tourne ? 360 : 0))
                .onAppear { if !calme { withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { tourne = true } } }
        }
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

/// Le dernier changement se reprend pendant 13 secondes, sur tous les onglets.
struct Annulation: View {
    @Environment(Magasin.self) private var magasin
    @Environment(Suivi.self) private var suivi

    var body: some View {
        if let r = suivi.reprise {
            barre(r.texte, r.id, suivi.annuler, suivi.oublierReprise)
        } else if let m = magasin.supprimee {
            barre("Mesure supprimée", m.id, magasin.annulerSuppression, magasin.oublierSuppression)
        }
    }

    private func barre(_ texte: String, _ id: UUID, _ annuler: @escaping () -> Void, _ oublier: @escaping () -> Void) -> some View {
        HStack {
            Text(texte).foregroundStyle(Color(Palette.texte))
            Spacer()
            Button("Annuler") { withAnimation(.snappy) { annuler() } }.fontWeight(.bold).frame(minHeight: F.xl)
        }
        .padding(.horizontal, F.m)
        .background { Capsule().fill(Color(Palette.relief)).overlay { Capsule().strokeBorder(Color(Palette.lisere)) } }
        .padding(.horizontal, F.s)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: id) {
            try? await Task.sleep(for: .seconds(13))
            if !Task.isCancelled { withAnimation(.snappy) { oublier() } }
        }
    }
}

/// Choix en pastilles. Le fond orange glisse vers l'option active.
struct Pastilles<T: Hashable>: View {
    let titre: String
    let choix: [(valeur: T, nom: String)]
    @Binding var valeur: T
    var permis: (T) -> Bool = { _ in true }
    @Environment(\.dynamicTypeSize) private var taille
    @Namespace private var pastille

    var body: some View {
        Group {
            if taille.isAccessibilitySize {
                ScrollView(.horizontal, showsIndicators: false) { rangee(large: false) }
            } else { rangee(large: true) }
        }
        .padding(.horizontal, F.xxs)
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
                        // Toute la hauteur de la barre se touche.
                        .padding(.vertical, F.xxs)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(!permis(c.valeur))
                .accessibilityLabel(c.nom == "Temp." ? "Température" : c.nom)
                .accessibilityAddTraits(actif ? .isSelected : [])
            }
        }
    }
}

// MARK: Valeurs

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
        .font(.footnote.weight(.semibold).monospacedDigit())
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

/// Petite carte : une icône ou un dessin, un nombre, un nom.
struct Tuile<Dessin: View>: View {
    let nom: String
    let valeur: String
    /// Seulement quand la valeur est plus vieille que le reste de l'écran.
    var age: String?
    @ViewBuilder let dessin: Dessin

    var body: some View {
        VStack(alignment: .leading, spacing: F.xs) {
            HStack(spacing: F.xxs) {
                dessin.frame(height: F.l)
                if let age {
                    Spacer(minLength: 0)
                    Text(age).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Color(Palette.texteDoux)).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                Valeur(texte: valeur).foregroundStyle(Color(Palette.texte)).ligne(.large(.title3))
                Text(nom).font(.footnote.weight(.medium)).foregroundStyle(Color(Palette.texteDoux)).lineLimit(1).minimumScaleFactor(0.7).ligne(.footnote)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .carte(F.s, rayon: F.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nom)
        .accessibilityValue(age.map { "\(valeur), \($0.hasPrefix("à") ? "" : "il y a ")\($0)" } ?? valeur)
    }
}

extension Tuile where Dessin == IconeTuile {
    init(_ g: Grandeur, _ valeur: String?, age: String? = nil) { self.init(nom: g == .tension12VVoiture ? "12 V" : Textes.nom(g), valeur: valeur ?? "–", age: age) { IconeTuile(nom: g.icone) } }
    init(nom: String, valeur: String, icone: String, age: String? = nil) { self.init(nom: nom, valeur: valeur, age: age) { IconeTuile(nom: icone) } }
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
    /// Un menu ou une date passe aussi sous le nom quand le texte est très agrandi.
    var dessous = false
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
                    if dessous { fin }
                }
                Spacer(minLength: F.xs)
            } else {
                Text(nom).fontWeight(.medium).layoutPriority(1)
                Spacer(minLength: F.xs)
                if !valeur.isEmpty { Text(valeur).monospacedDigit().foregroundStyle(Color(Palette.texteDoux)) }
            }
            if !dessous || !taille.isAccessibilitySize { fin }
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
        let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        d {
            HStack(spacing: 0) {
                Pictogramme(nom: icone, couleur: couleur).padding(.trailing, F.xs)
                Text(nom).fontWeight(.medium)
                Spacer(minLength: F.xxs)
                Valeur(texte: valeur, police: .large(.callout), unite: .large(.caption2)).contentTransition(.numericText()).layoutPriority(1)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(minHeight: F.xl)
            HStack(spacing: 0) { bouton("minus", -1); bouton("plus", 1) }.padding(.trailing, -F.xxs)
        }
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
                .padding(F.xxs)
                .contentShape(.rect)
        }
        .buttonStyle(Pression())
    }
}
