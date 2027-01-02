import SwiftUI
import VoltaCoeur

extension ReleveComplet.Moment {
    var icone: String {
        switch self {
        case .contact: "key.fill"
        case .prete: "power"
        case .frein: "pedal.brake.fill"
        case .marcheArriere: "r.square.fill"
        case .feux: "headlight.low.beam.fill"
        case .chauffage: "heater.vertical.fill"
        case .clim: "snowflake"
        case .degivrage: "windshield.front.and.heat.waves"
        case .enCharge: "ev.charger.fill"
        case .garee: "parkingsign"
        }
    }
}

/// Copie brute de tout ce que la voiture sait dire, à des moments choisis, pour comparer et exporter.
struct RelevesVue: View {
    @Environment(Liaison.self) private var liaison
    @State private var fichier: Fichier?
    @State private var erreur = false
    @State private var effacer = false

    var body: some View {
        let pris = Set(liaison.releves.map(\.moment))
        ScrollView {
            VStack(spacing: F.s) {
                // La vitesse s'efface seule quelques secondes après l'arrêt : à vérifier sans attendre autre chose.
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let non = liaison.copie == nil ? liaison.empechement() : nil
                    VStack(spacing: F.s) {
                        if let non { Raison(non) } else if let e = liaison.echec { Raison(e) }
                        Grille {
                            ForEach(ReleveComplet.Moment.allCases, id: \.self) { m in bouton(m, fait: pris.contains(m)) }
                        }
                        .disabled(liaison.copie != nil || non != nil)
                        .opacity(non == nil ? 1 : 0.55)
                    }
                    .animation(.snappy, value: non)
                    .animation(.snappy, value: liaison.echec)
                }
                if !liaison.releves.isEmpty {
                    Bloc {
                        ForEach(Array(liaison.releves.enumerated()), id: \.element.id) { i, f in
                            if i > 0 { Trait() }
                            NavigationLink { ComparaisonVue(fiche: f) } label: {
                                Ligne(icone: f.moment.icone, nom: f.moment.nom, valeur: f.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())) { Chevron() }
                            }
                            .contextMenu { Button("Supprimer", systemImage: "trash", role: .destructive) { withAnimation(.snappy) { liaison.supprimerReleve(f.id) } } }
                        }
                    }
                    Button("Tout effacer", role: .destructive) { effacer = true }.font(.body.weight(.semibold)).foregroundStyle(Color(Affichage12V.urgent.encre)).frame(minHeight: F.xl)
                }
            }
            .padding(F.s)
        }
        .ecran("Relevé complet")
        .toolbar { Button("Exporter", systemImage: "square.and.arrow.up") { exporter() }.disabled(liaison.releves.isEmpty) }
        .sensoryFeedback(.success, trigger: liaison.releves.count)
        .confirmationDialog("Effacer les relevés complets ?", isPresented: $effacer, titleVisibility: .visible) {
            Button("Tout effacer", role: .destructive) { withAnimation(.snappy) { for f in liaison.releves { liaison.supprimerReleve(f.id) } } }
        }
        .fileExporter(isPresented: Binding(get: { fichier != nil }, set: { if !$0 { fichier = nil } }), document: fichier, contentType: .json,
                      defaultFilename: "Volta relevés \(Date().formatted(.iso8601.year().month().day()))") { if case .failure = $0 { erreur = true } }
        .alert("Fichier non enregistré.", isPresented: $erreur) { Button("OK") {} }
    }

    private func exporter() {
        if let d = liaison.exporterReleves() { fichier = Fichier(data: d, type: .json) } else { erreur = true }
    }

    private func bouton(_ m: ReleveComplet.Moment, fait: Bool) -> some View {
        let encours = liaison.copie?.moment == m, part = liaison.copie?.part ?? 0
        return Button { liaison.copier(m) } label: {
            VStack(spacing: F.xs) {
                Image(systemName: m.icone).font(.title2.weight(.semibold)).symbolEffect(.pulse, isActive: encours)
                    .foregroundStyle(Color(Palette.marque)).frame(minHeight: F.l)
                if encours {
                    Text("\(Int(part * 100))\u{00A0}%").font(.large(.footnote)).foregroundStyle(Color(Palette.texte)).contentTransition(.numericText()).animation(.snappy, value: part)
                } else {
                    Text(m.nom).font(.footnote.weight(.semibold)).foregroundStyle(Color(Palette.texte)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, minHeight: F.xxl)
            .carte(F.xs, rayon: F.m)
            .overlay(alignment: .topTrailing) {
                if fait, !encours { Image(systemName: "checkmark.circle.fill").font(.footnote).foregroundStyle(Color(Affichage12V.bonne.encre)).padding(F.xs).transition(.scale.combined(with: .opacity)) }
            }
            .overlay {
                if encours {
                    Tour(part: max(0.03, part)).stroke(Color(Palette.marqueVive), style: StrokeStyle(lineWidth: 3, lineCap: .round)).animation(.linear(duration: 0.3), value: part)
                }
            }
        }
        .buttonStyle(Pression())
        .opacity(liaison.copie == nil || encours ? 1 : 0.55)
        .accessibilityLabel("Relever, \(m.nom)")
        .accessibilityValue(encours ? "\(Int(part * 100)) %" : fait ? "Déjà fait" : "")
        .accessibilityIdentifier("moment \(m.rawValue)")
    }
}

/// Le tour d'une case, dans le sens d'une montre, depuis le milieu du haut.
private struct Tour: Shape {
    var part: Double
    var animatableData: Double { get { part } set { part = newValue } }

    func path(in r: CGRect) -> Path {
        let c = r.insetBy(dx: 1.5, dy: 1.5), haut = CGPoint(x: c.midX, y: c.minY)
        let coins = [CGPoint(x: c.maxX, y: c.minY), CGPoint(x: c.maxX, y: c.maxY), CGPoint(x: c.minX, y: c.maxY), CGPoint(x: c.minX, y: c.minY)]
        return Path { p in
            p.move(to: haut)
            for (i, coin) in coins.enumerated() { p.addArc(tangent1End: coin, tangent2End: i < 3 ? coins[i + 1] : haut, radius: F.m - 1.5) }
            p.addLine(to: haut)
        }
        .trimmedPath(from: 0, to: part)
    }
}

/// Ce qui a changé entre deux moments.
private struct ComparaisonVue: View {
    @Environment(Liaison.self) private var liaison
    let fiche: ReleveComplet.Fiche
    @State private var reference: UUID?
    @State private var changements: [Changement] = []
    @State private var valeurs: [(Code, String)] = []
    @State private var cherche = ""

    var body: some View {
        let autres = liaison.releves.filter { $0.id != fiche.id }
        ScrollView {
            LazyVStack(spacing: F.s) {
                if !autres.isEmpty {
                    Menu {
                        Picker("Comparer", selection: $reference) {
                            ForEach(autres) { f in Text("\(f.moment.nom), \(f.date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))").tag(Optional(f.id)) }
                            Text("Toutes les valeurs").tag(UUID?.none)
                        }
                    } label: {
                        let r = autres.first { $0.id == reference }
                        HStack(spacing: F.xs) {
                            Image(systemName: r?.moment.icone ?? "list.bullet").foregroundStyle(Color(Palette.marque))
                            Text(r?.moment.nom ?? "Toutes les valeurs").fontWeight(.semibold)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.bold)).foregroundStyle(Color(Palette.texteDoux))
                        }
                        .foregroundStyle(Color(Palette.texte)).frame(minHeight: F.l).carte(F.s, rayon: F.m)
                    }
                }
                if reference == nil { ForEach(valeurs.filter { garde($0.0) }, id: \.0.id) { c, v in ligne(c, Text(v)) } }
                else if changements.isEmpty { Vide(icone: "equal.circle.fill", texte: "Rien n’a changé") }
                else {
                    ForEach(changements.filter { garde($0.code) }) { c in
                        let t = c.textes
                        ligne(c.code, Text("\(Text(t.avant).foregroundStyle(Color(Palette.texteDoux)))  →  \(t.apres)")).accessibilityValue("\(t.avant), puis \(t.apres)")
                    }
                }
            }
            .padding(F.s)
        }
        .searchable(text: $cherche, prompt: "Chercher")
        .ecran(fiche.moment.nom)
        .onAppear { if reference == nil, valeurs.isEmpty { reference = (autres.first { $0.moment == .prete } ?? autres.first)?.id } }
        .task(id: reference) {
            guard let r = liaison.releve(fiche.id) else { return }
            valeurs = r.lectures.compactMap { l in
                guard let c = l.code else { return nil }
                return (c, l.octets.map(c.texte) ?? "–")
            }
            changements = reference.flatMap(liaison.releve).map(r.changements) ?? []
        }
    }

    private func garde(_ c: Code) -> Bool { cherche.isEmpty || c.nom.localizedStandardContains(cherche) || c.identifiant.localizedStandardContains(cherche) }

    private func ligne(_ c: Code, _ valeur: Text) -> some View {
        VStack(alignment: .leading, spacing: F.xxs) {
            HStack(alignment: .firstTextBaseline) {
                Text(c.nom).font(.subheadline.weight(.medium)).foregroundStyle(Color(Palette.texte))
                Spacer(minLength: F.xs)
                Text(c.identifiant).font(.caption.monospaced()).foregroundStyle(Color(Palette.texteDoux))
            }
            valeur.font(.large(.headline)).foregroundStyle(Color(Palette.texte)).lineLimit(2).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .carte(F.s, rayon: F.m)
        .accessibilityElement(children: .combine)
    }
}
