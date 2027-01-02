import SwiftUI
import VoltaCoeur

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
        .onAppear { visible = calme ? position ?? depart : depart; animer() }
        .onChange(of: position) { animer() }
        .accessibilityHidden(true)
    }

    private func animer() { withAnimation(calme ? nil : .smooth(duration: 0.6)) { visible = position ?? depart } }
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
