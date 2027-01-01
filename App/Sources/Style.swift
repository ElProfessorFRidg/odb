import SwiftUI
import UIKit
import VoltaCoeur

/// Espacements, rayons et tailles de blocs : la suite de Fibonacci, rien d'autre.
enum F {
    static let xxs: CGFloat = 5
    static let xs: CGFloat = 8
    static let s: CGFloat = 13
    static let m: CGFloat = 21
    static let l: CGFloat = 34
    static let xl: CGFloat = 55
    static let xxl: CGFloat = 89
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

/// Grand chiffre, large comme sur un tableau de bord. L'unité reste plus petite, sur la même ligne.
struct GrandChiffre: View {
    let valeur: String
    let unite: String
    @ScaledMetric(relativeTo: .largeTitle) private var echelle: CGFloat = 1
    var taille: CGFloat = F.xxl

    var body: some View {
        let t = min(taille * echelle, taille * 1.4)
        HStack(alignment: .firstTextBaseline, spacing: F.xs) {
            Text(valeur)
                .font(.system(size: t, weight: .semibold).width(.expanded).monospacedDigit())
                .contentTransition(.numericText())
            Text(unite).font(.system(size: t * 0.382, weight: .medium))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.4)
    }
}

struct BoutonPrincipal: ButtonStyle {
    @Environment(\.isEnabled) private var actif
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, F.m)
            .frame(maxWidth: .infinity, minHeight: F.xl)
            .foregroundStyle(Color(actif ? Palette.surMarque : Palette.texteDoux))
            .background(Color(actif ? Palette.marque : Palette.trait), in: .rect(cornerRadius: F.m))
            .opacity(c.isPressed ? 0.8 : 1)
    }
}

struct BoutonSecondaire: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, F.m)
            .frame(maxWidth: .infinity, minHeight: F.xl)
            .foregroundStyle(Color(Palette.marque))
            .background(RoundedRectangle(cornerRadius: F.m).strokeBorder(Color(Palette.marque), lineWidth: 2))
            .contentShape(.rect)
            .opacity(c.isPressed ? 0.6 : 1)
    }
}

/// Une batterie dessinée comme celle de l'icône, remplie au niveau de charge.
struct JaugeBatterie: View {
    let niveau: Double
    var hauteur: CGFloat = F.l

    var body: some View {
        HStack(spacing: 3) {
            GeometryReader { g in
                let interieur = g.size.width - 2 * F.xs
                RoundedRectangle(cornerRadius: F.s).strokeBorder(Color(Palette.marque), lineWidth: 3)
                RoundedRectangle(cornerRadius: F.xxs)
                    .fill(Color(Palette.marque))
                    .frame(width: max(F.xs, interieur * min(max(niveau, 0), 100) / 100), height: g.size.height - 2 * F.xs)
                    .offset(x: F.xs, y: F.xs)
            }
            Capsule().fill(Color(Palette.marque)).frame(width: F.xxs, height: hauteur * 0.382)
        }
        .frame(height: hauteur)
        .accessibilityHidden(true)
    }
}

/// Une ligne « nom, valeur » qui passe sur deux lignes quand le texte est très grand.
struct LigneValeur: View {
    let nom: String
    var detail: String?
    let valeur: String
    @Environment(\.dynamicTypeSize) private var taille

    var body: some View {
        let d = taille.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: F.xxs)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        d {
            VStack(alignment: .leading, spacing: 2) {
                Text(nom).foregroundStyle(Color(Palette.texte))
                if let detail { Text(detail).font(.footnote).foregroundStyle(Color(Palette.texteDoux)) }
            }
            if !taille.isAccessibilitySize { Spacer(minLength: F.s) }
            Text(valeur).fontWeight(.semibold).monospacedDigit().foregroundStyle(Color(Palette.texte))
        }
        .frame(maxWidth: .infinity, minHeight: F.xl, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct Separateur: View {
    var body: some View { Rectangle().fill(Color(Palette.trait)).frame(height: 1).accessibilityHidden(true) }
}

/// Des lignes séparées par des filets, sur une surface commune.
struct Groupe<Contenu: View>: View {
    var titre: String?
    @ViewBuilder let contenu: Contenu
    var body: some View {
        VStack(alignment: .leading, spacing: F.xs) {
            if let titre { Text(titre).font(.headline).foregroundStyle(Color(Palette.texte)).accessibilityAddTraits(.isHeader) }
            VStack(alignment: .leading, spacing: 0) { contenu }
                .padding(.horizontal, F.m)
                .padding(.vertical, F.xs)
                .background(Color(Palette.surface), in: .rect(cornerRadius: F.m))
        }
    }
}
