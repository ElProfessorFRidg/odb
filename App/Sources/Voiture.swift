import SwiftUI
import VoltaCoeur

/// Une compacte vue de profil, en transparence : la grosse batterie dans le plancher, la 12 V sous le capot.
/// Dessin original. Une unité vaut un centimètre, l'avant est à droite.
struct Voiture: View {
    /// Charge de la grosse batterie, de 0 à 100. `nil` : inconnue, cellules éteintes.
    let niveau: Double?
    /// Couleur du statut de la 12 V.
    let statut: Color
    /// Contact mis : les feux s'allument.
    var allumee = false
    var flux: Flux?
    var lecture = false
    /// Distance parcourue en points : les roues tournent juste ce qu'il faut.
    var avance: CGFloat = 0
    /// En route, seules les jantes se redessinent à chaque image.
    var marche: Marche?
    /// Change pour attirer l'œil sur la 12 V.
    var appel = 0
    /// Sur un fond sombre, un trait détache la silhouette.
    var contour = false

    /// D'où vient l'énergie, et où elle va. Le moteur entraîne les roues avant.
    enum Flux { case vers12V, versRoues, depuisRoues }

    /// Le chemin déjà fait : changer de vitesse ne fait pas sauter les roues.
    final class Marche {
        /// En km/h.
        var vitesse = 0.0
        var calme = false
        private var chemin = 0.0, avant: Date?
        var arretee: Bool { vitesse < 1 || calme }
        func avancer(_ d: Date) -> Double {
            if let avant { chemin += min(0.1, max(0, d.timeIntervalSince(avant))) * vitesse * 3.4 }
            avant = d
            return chemin
        }
    }

    static let largeur: CGFloat = 406, hauteur: CGFloat = 144

    var body: some View {
        GeometryReader { g in
            let k = g.size.width / Self.largeur
            ZStack(alignment: .topLeading) {
                Ellipse().fill(.black.opacity(0.28)).frame(width: 380 * k, height: 7 * k).offset(x: 13 * k, y: 137 * k)
                Trace.caisse.fill(LinearGradient(colors: [Color(0x2C180B), Color(0x150A04)], startPoint: .top, endPoint: .center))
                if contour { Trace.caisse.stroke(Color(Palette.marqueVive), style: StrokeStyle(lineWidth: 2.6 * k, lineJoin: .round)) }
                ForEach(0..<3) { Trace.vitres[$0].fill(Color(0x4B2B15)) }
                Trace.portes.stroke(Color(0x3E2312), lineWidth: 1.3 * k)
                Trace.poignees.stroke(Color(0x5A3519), style: StrokeStyle(lineWidth: 3 * k, lineCap: .round))
                Trace.retro.fill(Color(0x2C180B))
                Cellules(niveau: niveau ?? 0, espace: 3 * k, rayon: 3.6 * k, vide: Color(0x43260F), plein: Color(Palette.marqueHaute))
                    .modifier(Balayage(actif: lecture))
                    .frame(width: 161 * k, height: 19 * k).offset(x: 113 * k, y: 97 * k)
                batterie12V(k).offset(x: 322 * k, y: 56 * k)
                roue(k).offset(x: 36 * k, y: 78 * k)
                roue(k).offset(x: 290 * k, y: 78 * k)
                if let flux { Courant(flux: flux, k: k).id(flux) }
                Group {
                    Trace.phare.fill(Color(allumee ? 0xFFF3E0 : 0x8A6A50))
                    Trace.griffe.stroke(Color(allumee ? 0xFFF3E0 : 0x8A6A50), style: StrokeStyle(lineWidth: 3 * k, lineCap: .round))
                    Trace.feu.fill(Color(allumee ? 0xFF3B2A : 0x8E2A1C))
                }
                .animation(.easeOut(duration: 0.3), value: allumee)
            }
        }
        .aspectRatio(Self.largeur / Self.hauteur, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func batterie12V(_ k: CGFloat) -> some View {
        ZStack(alignment: .top) {
            HStack(spacing: 7 * k) { ForEach(0..<2) { _ in RoundedRectangle(cornerRadius: 1.3 * k).frame(width: 5 * k, height: 6 * k) } }
            RoundedRectangle(cornerRadius: 3.4 * k).frame(width: 25 * k, height: 17 * k).padding(.top, 3.5 * k)
        }
        .foregroundStyle(statut)
        .overlay(alignment: .topLeading) { Trace.bornes.stroke(Color(0x1B0E05), style: StrokeStyle(lineWidth: 1.7 * k, lineCap: .round)).frame(width: Self.largeur * k) }
        .phaseAnimator([false, true, false, true, false], trigger: appel) { $0.scaleEffect($1 ? 1.45 : 1, anchor: .bottom) } animation: { _ in .easeInOut(duration: 0.28) }
    }

    private func roue(_ k: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color(0x0D0603))
            if contour { Circle().strokeBorder(Color(0x7A4A26), lineWidth: 2 * k) }
            Circle().fill(Color(0x2A170B)).padding(9.5 * k)
            if let marche {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: marche.arretee)) { t in jante(k, marche.avancer(t.date)) }
            } else { jante(k, avance) }
        }
        .frame(width: 65 * k, height: 65 * k)
    }

    private func jante(_ k: CGFloat, _ chemin: CGFloat) -> some View {
        Jante().stroke(Color(0xC98A5A), style: StrokeStyle(lineWidth: 2.4 * k, lineCap: .round)).padding(10 * k).rotationEffect(.radians(Double(chemin / (32.5 * k))))
    }
}

/// Dix cellules côte à côte, qui se remplissent l'une après l'autre.
struct Cellules: View {
    let niveau: Double
    var espace = F.xxs
    var rayon = F.xs
    var vide = Color(Palette.relief)
    var plein = Color(Palette.marqueVive)

    var body: some View {
        Cases(espace: espace, rayon: rayon).fill(vide)
            .overlay { Niveau(niveau: niveau, espace: espace).fill(plein).mask { Cases(espace: espace, rayon: rayon) } }
            .accessibilityHidden(true)
    }

    private struct Cases: Shape {
        let espace: CGFloat, rayon: CGFloat
        func path(in r: CGRect) -> Path {
            let l = (r.width - 9 * espace) / 10
            return Path { p in
                for i in 0..<10 { p.addRoundedRect(in: CGRect(x: r.minX + CGFloat(i) * (l + espace), y: r.minY, width: l, height: r.height), cornerSize: CGSize(width: rayon, height: rayon), style: .continuous) }
            }
        }
    }

    private struct Niveau: Shape {
        var niveau: Double
        let espace: CGFloat
        var animatableData: Double { get { niveau } set { niveau = newValue } }
        func path(in r: CGRect) -> Path {
            let l = (r.width - 9 * espace) / 10
            return Path { p in
                for i in 0..<10 {
                    let h = r.height * min(max(niveau / 10 - Double(i), 0), 1)
                    if h > 0 { p.addRect(CGRect(x: r.minX + CGFloat(i) * (l + espace), y: r.maxY - h, width: l, height: h)) }
                }
            }
        }
    }
}

/// Une bande claire qui passe et repasse pendant une lecture.
struct Balayage: ViewModifier {
    let actif: Bool
    @Environment(\.accessibilityReduceMotion) private var calme

    func body(content: Content) -> some View {
        content.overlay { if actif, !calme { Bande().mask { content }.transition(.opacity) } }
    }

    private struct Bande: View {
        @State private var fin = false
        var body: some View {
            GeometryReader { g in
                LinearGradient(colors: [Color(0xFFE0C2).opacity(0), Color(0xFFE0C2).opacity(0.8), Color(0xFFE0C2).opacity(0)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: g.size.width * 0.34).offset(x: g.size.width * (fin ? 1 : -0.34))
            }
            .onAppear { withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { fin = true } }
        }
    }
}

/// Des traits qui avancent dans le sens de l'énergie.
private struct Courant: View {
    let flux: Voiture.Flux
    let k: CGFloat
    @Environment(\.accessibilityReduceMotion) private var calme
    @State private var avance = false
    var body: some View {
        let couleur = switch flux {
        case .vers12V: Color(Affichage12V.enCharge.encre.sombre)
        case .versRoues: Color(Palette.marqueHaute)
        case .depuisRoues: Color(Affichage12V.bonne.encre.sombre)
        }
        let sens: CGFloat = flux == .depuisRoues ? 1 : -1, large: CGFloat = flux == .vers12V ? 3 : 5
        (flux == .vers12V ? Trace.cable : Trace.arbre)
            .stroke(couleur, style: StrokeStyle(lineWidth: large * k, lineCap: .round, dash: [5 * k, 9 * k], dashPhase: avance ? sens * 14 * k : 0))
            .onAppear { if !calme { withAnimation(.linear(duration: 0.5).repeatForever(autoreverses: false)) { avance = true } } }
    }
}

private struct Jante: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), R = r.width / 2
        func point(_ rayon: CGFloat, _ a: Double) -> CGPoint { CGPoint(x: c.x + rayon * cos(a), y: c.y + rayon * sin(a)) }
        return Path { p in
            p.addEllipse(in: r)
            p.addEllipse(in: r.insetBy(dx: R * 0.86, dy: R * 0.86))
            for i in 0..<5 {
                let a = Double(i) * .pi * 0.4 - .pi / 2
                for e in [-0.17, 0.17] { p.move(to: point(R * 0.2, a)); p.addLine(to: point(R * 0.94, a + e)) }
            }
        }
    }
}

/// Un tracé SVG réduit à M, L, C et Z, mis à l'échelle de la largeur.
private struct Trace: Shape {
    let chemin: Path

    init(_ d: String) {
        var p = Path(), n: [CGFloat] = [], commande = "M"
        for mot in d.split(separator: " ") {
            guard let v = Double(mot) else {
                commande = String(mot)
                if commande == "Z" { p.closeSubpath() }
                continue
            }
            n.append(v)
            guard n.count == (commande == "C" ? 6 : 2) else { continue }
            let fin = CGPoint(x: n[n.count - 2], y: n[n.count - 1])
            switch commande {
            case "M": p.move(to: fin)
            case "L": p.addLine(to: fin)
            default: p.addCurve(to: fin, control1: CGPoint(x: n[0], y: n[1]), control2: CGPoint(x: n[2], y: n[3]))
            }
            n = []
        }
        chemin = p
    }

    func path(in r: CGRect) -> Path {
        let k = r.width / Voiture.largeur
        return chemin.applying(CGAffineTransform(scaleX: k, y: k))
    }

    static let caisse = Trace("M 12 118 C 6 114 3 106 2 97 C 1 88 3 80 6 73 C 7 68 8 63 10 58 C 14 45 20 32 27 20 L 20 18 C 18 17 18 14 20 13 C 34 7 66 3 102 1 C 120 0 138 0 154 0 C 184 1 208 6 226 15 C 246 25 266 37 283 47 C 314 48 346 52 370 59 C 386 64 396 71 399 80 C 401 87 401 94 402 101 C 402 109 400 116 396 120 C 393 124 389 126 384 126 L 361.5 126 C 361.5 104.5 344 87 322.5 87 C 301 87 283.5 104.5 283.5 126 L 107.5 126 C 107.5 104.5 90 87 68.5 87 C 47 87 29.5 104.5 29.5 126 L 24 126 C 19 126 15 121 12 118 Z")
    static let vitres = [
        Trace("M 160 10 C 184 11 204 15 219 22 C 234 30 248 38 261 46 L 232 49 L 162 51 C 159 51 158 50 158 47 L 158 12 C 158 11 159 10 160 10 Z"),
        Trace("M 146 10 C 116 10 88 12 68 15 C 64 16 62 18 60 21 L 50 43 C 48 48 50 52 55 52 L 146 51 C 149 51 150 50 150 47 L 150 13 C 150 11 149 10 146 10 Z"),
        Trace("M 52 18 C 47 19 44 21 42 25 C 37 33 33 41 30 48 C 29 51 30 53 33 53 L 39 52 C 41 52 42 51 43 49 L 55 22 C 56 19 55 18 52 18 Z"),
    ]
    static let portes = Trace("M 154 51 L 154 118 M 240 50 C 246 62 250 76 250 90 C 250 102 256 112 262 118 L 110 118 M 60 53 C 62 62 70 70 84 76 C 98 82 108 94 111 110")
    static let poignees = Trace("M 126 64 L 142 64 M 204 64 L 220 64")
    static let retro = Trace("M 236 43 C 240 38 250 38 253 42 C 255 45 253 49 249 49 L 240 49 C 236 49 234 46 236 43 Z")
    static let phare = Trace("M 354 64 C 368 65 381 69 391 76 L 374 76 C 366 75 358 71 354 64 Z")
    static let griffe = Trace("M 391.5 81 L 394 103")
    static let feu = Trace("M 7 70 L 30 67 L 30 74 L 6 77 Z")
    static let bornes = Trace("M 5 12 L 9 12 M 16 12 L 20 12 M 18 10 L 18 14")
    static let arbre = Trace("M 281 106 C 292 106 300 110 322 110")
    static let cable = Trace("M 268 94 C 276 76 284 68 320 68")
}
