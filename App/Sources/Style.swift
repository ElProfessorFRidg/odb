import SwiftUI
import UIKit
import VoltaCoeur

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
    /// Fond de carte : uni, sinon l'audit de contraste d'Apple confond le dégradé et le texte. Le contour, plus clair en haut, donne le relief.
    func surface(_ forme: some InsettableShape) -> some View {
        background {
            forme.fill(Color(Palette.surface))
                .overlay { forme.strokeBorder(LinearGradient(colors: [Color(Palette.lisereHaut), Color(Palette.lisere)], startPoint: .top, endPoint: .bottom)) }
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
