import SwiftUI
import VoltaCoeur

extension EtatBoitier {
    var texte: String {
        switch self {
        case .aucun: "Aucun boîtier"
        case .recherche: "Recherche"
        case .connexion: "Connexion"
        case .connecte: "Connecté"
        case .attente: "En veille"
        case .lecture: "Lecture"
        case .horsDePortee: "Hors de portée"
        case .endormi: "Ne répond pas"
        case .bluetoothCoupe: "Bluetooth coupé"
        case .autorisationRefusee: "Bluetooth refusé"
        case .voitureMuette: "Voiture endormie"
        }
    }

    var icone: String {
        switch self {
        case .connecte: "checkmark.circle.fill"
        case .attente: "pause.circle.fill"
        case .recherche, .connexion: "dot.radiowaves.left.and.right"
        case .lecture: "waveform"
        case .aucun: "circle.dashed"
        case .horsDePortee: "location.slash.fill"
        case .endormi: "exclamationmark.circle.fill"
        case .bluetoothCoupe, .autorisationRefusee: "antenna.radiowaves.left.and.right.slash"
        case .voitureMuette: "moon.zzz.fill"
        }
    }

    var encre: Teinte {
        switch self {
        case .connecte: Affichage12V.bonne.encre
        case .recherche, .connexion, .lecture: Palette.marque
        case .aucun, .attente, .horsDePortee: Palette.texteDoux
        case .endormi, .voitureMuette, .bluetoothCoupe, .autorisationRefusee: Affichage12V.surveiller.encre
        }
    }
}

extension Liaison.Blocage {
    /// Le geste à faire, en quelques mots.
    var texte: String {
        switch self {
        case .aucunBoitier: "Connecter mon boîtier"
        case .modeLecture: "Comment lire la voiture ?"
        case .contact, .voitureEndormie: "Mets le contact"
        case .boitierMuet: "Rebranche le boîtier"
        case .horsDePortee: "Approche-toi, ou rebranche le boîtier"
        case .bluetoothCoupe: "Active le Bluetooth"
        case .bluetoothRefuse: "Bluetooth refusé"
        }
    }

    var icone: String {
        switch self {
        case .aucunBoitier, .boitierMuet: "powerplug.fill"
        case .modeLecture: "ear.fill"
        case .contact, .voitureEndormie: "key.fill"
        case .horsDePortee: "location.fill"
        case .bluetoothCoupe: "antenna.radiowaves.left.and.right.slash"
        case .bluetoothRefuse: "lock.fill"
        }
    }

    /// Un nouvel essai peut suffire. Ailleurs, l'app s'en aperçoit toute seule.
    var seReessaie: Bool { [.boitierMuet, .voitureEndormie, .horsDePortee].contains(self) }
}

extension ModeLecture {
    var icone: String {
        switch self {
        case .ecoute: "ear.fill"
        case .traction: "bolt.car.fill"
        case .freins: "exclamationmark.brakesignal"
        }
    }

    var apport: String {
        switch self {
        case .ecoute: "N’envoie rien à la voiture"
        case .traction: "Batterie, moteur et chargeur"
        case .freins: "Les mêmes, plus les roues et les freins"
        }
    }
}

/// Ce qui bloque, et le seul geste qui débloque. La même consigne sur tous les écrans, rien quand tout va bien.
struct Consigne: View {
    @Environment(Liaison.self) private var liaison
    @Environment(Suivi.self) private var suivi
    @Environment(\.openURL) private var ouvrir
    /// Ouvre la page du boîtier.
    var boitier: () -> Void = {}

    var body: some View {
        if liaison.reprend { reprise.transition(.opacity) } else if let b = liaison.blocage, !attendra(b) { geste(b).transition(.opacity) }
    }

    /// En roulant, le GPS suffit : rien à relier ni à choisir.
    private func attendra(_ b: Liaison.Blocage) -> Bool { [.aucunBoitier, .modeLecture].contains(b) && suivi.enCours != nil && !suivi.attendLeDepart }

    /// Un nouvel essai garde la même place, et montre où il en est.
    private var reprise: some View {
        VStack(alignment: .leading, spacing: F.s) {
            StatutBoitier().font(.body.weight(.semibold))
            Avancee(part: liaison.part)
        }
        .padding(.horizontal, F.xxs)
        .frame(maxWidth: .infinity, minHeight: F.xl, alignment: .leading)
        .carte(F.s, rayon: F.l)
    }

    @ViewBuilder private func geste(_ b: Liaison.Blocage) -> some View {
        switch b {
        case .aucunBoitier: Button(action: boitier) { Label(b.texte, systemImage: b.icone) }.buttonStyle(BoutonPlein())
        case .modeLecture: bande(b, "Choisir", boitier)
        case .bluetoothRefuse: bande(b, "Autoriser") { if let u = URL(string: UIApplication.openSettingsURLString) { ouvrir(u) } }
        default: bande(b, b.seReessaie ? "Réessayer" : nil, liaison.relever)
        }
    }

    private func bande(_ b: Liaison.Blocage, _ bouton: String?, _ action: @escaping () -> Void) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: F.xs) {
                consigne(b)
                Spacer(minLength: 0)
                if let bouton { Button(bouton, action: action).buttonStyle(BoutonPlein(court: true)) }
            }
            VStack(alignment: .leading, spacing: F.s) { consigne(b); if let bouton { Button(bouton, action: action).buttonStyle(BoutonPlein()) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .carte(F.s, rayon: F.l)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("consigne")
    }

    private func consigne(_ b: Liaison.Blocage) -> some View {
        Label { Text(b.texte).font(.body.weight(.semibold)).foregroundStyle(Color(Palette.texte)) } icon: {
            Image(systemName: b.icone).foregroundStyle(Color(Palette.marque)).symbolEffect(.pulse)
        }
        .padding(.leading, F.xxs).frame(minHeight: F.xl)
    }
}

/// Une phrase courte à la place d'un bouton qui ne peut pas servir.
struct Raison: View {
    let texte: String
    let icone: String
    var body: some View {
        Label(texte, systemImage: icone).font(.callout.weight(.semibold)).foregroundStyle(Color(Palette.texte)).frame(maxWidth: .infinity, alignment: .leading).carte(17)
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
    }
}

extension Raison {
    init(_ e: Liaison.Empechement) {
        switch e {
        case .aucunBoitier: self.init(texte: "Aucun boîtier relié", icone: "powerplug.fill")
        case .modeLecture: self.init(texte: "Choisis d’abord comment lire la voiture", icone: "ear.fill")
        case .ecouteSeule: self.init(texte: "Impossible en écoute seule", icone: "ear.fill")
        case .mouvement: self.init(texte: "À l’arrêt seulement", icone: "parkingsign")
        }
    }

    init(_ e: Liaison.Echec) {
        switch e {
        case .horsDePortee: self.init(texte: "Boîtier hors de portée", icone: "location.slash.fill")
        case .boitierMuet: self.init(texte: "Le boîtier ne répond pas", icone: "powerplug.fill")
        case .voitureMuette: self.init(texte: "La voiture ne répond pas", icone: "moon.zzz.fill")
        case .perdu: self.init(texte: "Boîtier perdu en route", icone: "antenna.radiowaves.left.and.right.slash")
        case .mouvement: self.init(texte: "Arrêté : la voiture roule", icone: "parkingsign")
        }
    }
}

/// L'état du boîtier : la même icône, le même mot et la même couleur sur tous les écrans.
struct StatutBoitier: View {
    @Environment(Liaison.self) private var liaison

    var body: some View {
        let s = liaison.statut
        HStack(spacing: F.xxs) {
            Image(systemName: s.icone).symbolEffect(.variableColor.iterative, isActive: liaison.occupe)
                .contentTransition(.symbolEffect(.replace)).foregroundStyle(Color(s.couleur))
            Text(s.texte).foregroundStyle(Color(Palette.texteDoux)).contentTransition(.opacity)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(s.texte)
        .accessibilityIdentifier("statut")
    }
}

/// Le boîtier : où en est le lien, et de quoi en changer. L'ouvrir ne relance rien.
struct BoitierVue: View {
    @Environment(Liaison.self) private var liaison
    @Environment(Magasin.self) private var magasin
    @Environment(\.dismiss) private var fermer
    @Environment(\.openURL) private var ouvrir
    /// La recherche d'un autre boîtier, à la demande.
    @State private var changer = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: F.s) {
                    if let nom = liaison.nom, !changer { relie(nom).transition(.opacity) } else {
                        // Premier boîtier : il reste à choisir comment lire la voiture.
                        Recherche { if choisirMode { changer = false } else { fermer() } }.transition(.opacity)
                    }
                }
                .foregroundStyle(Color(Palette.texte))
                .padding(F.s)
            }
            .ecran("Boîtier")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { fermer() } } }
        }
    }

    private var choisirMode: Bool { liaison.choixLecture == nil && !liaison.demo }

    @ViewBuilder private func relie(_ nom: String) -> some View {
        VStack(spacing: F.m) {
            Lien(statut: liaison.statut, occupe: liaison.occupe, relie: liaison.etat == .connecte)
            VStack(spacing: F.xxs) {
                Text(nom).font(.large(.title2)).multilineTextAlignment(.center)
                StatutBoitier().font(.headline)
                if let b = liaison.blocage, b != .modeLecture, !liaison.occupe { Text(b.texte).font(.callout.weight(.medium)).multilineTextAlignment(.center).transition(.opacity) }
            }
            if !choisirMode { action }
        }
        .frame(maxWidth: .infinity)
        .carte(F.m)
        if choisirMode { ChoixLecture(fini: { fermer() }).transition(.opacity) }
        // Une saisie à la main ou un fichier importé n'est pas un relevé.
        if let m = magasin.mesures.last(where: { [.vgate, .wican, .demo].contains($0.source) }) {
            Bloc {
                Ligne(icone: "clock.fill", nom: "Dernier relevé", valeur: Textes.age(m.date)) { EmptyView() }
            }
        }
        if !liaison.demo {
            Bloc {
                Button { withAnimation(.snappy) { changer = true } } label: { Ligne("arrow.left.arrow.right", "Changer de boîtier") }
                Trait()
                Button { withAnimation(.snappy) { liaison.oublier() } } label: { Ligne(icone: "xmark.circle.fill", nom: "Oublier ce boîtier", couleur: Affichage12V.urgent.encre) { EmptyView() } }
            }
        }
    }

    /// La place ne bouge pas : le bouton devient une barre, puis revient.
    private var action: some View {
        ZStack {
            if liaison.occupe {
                Avancee(part: liaison.part).transition(.opacity)
            } else if liaison.etat == .autorisationRefusee {
                Button("Autoriser") { if let u = URL(string: UIApplication.openSettingsURLString) { ouvrir(u) } }.buttonStyle(BoutonPlein())
            } else if liaison.etat != .bluetoothCoupe {
                Button(liaison.blocage?.seReessaie == true || liaison.etat == .horsDePortee ? "Réessayer" : "Faire un relevé", action: liaison.relever).buttonStyle(BoutonPlein()).transition(.opacity)
            }
        }
        .frame(minHeight: F.xl)
    }
}

/// La voiture et l'iPhone, reliés par un trait : des points y circulent pendant l'échange, il devient plein une fois connecté.
private struct Lien: View {
    let statut: Liaison.Statut
    let occupe, relie: Bool

    var body: some View {
        HStack(spacing: F.s) {
            bulle(Palette.marqueVive) { Voiture(niveau: 0, statut: Color(0x8A6A50)).frame(width: 63) }
            ZStack {
                if occupe { Points(couleur: Color(statut.couleur)) } else {
                    Horizontale().stroke(Color(relie ? statut.couleur : Palette.lisereHaut), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: relie ? [] : [0.1, 11]))
                }
                Image(systemName: statut.icone).font(.title3.weight(.bold)).foregroundStyle(Color(statut.couleur)).contentTransition(.symbolEffect(.replace))
                    .frame(width: F.l + F.xs, height: F.l + F.xs).background(Color(Palette.surface), in: .circle)
            }
            .frame(height: F.l)
            bulle(Palette.relief) { Image(systemName: "iphone").font(.system(size: F.l, weight: .semibold)).foregroundStyle(Color(Palette.texte)) }
        }
        .accessibilityHidden(true)
    }

    private func bulle(_ fond: Teinte, @ViewBuilder _ contenu: () -> some View) -> some View {
        Circle().fill(Color(fond)).frame(width: F.xxl, height: F.xxl).overlay { contenu() }
    }

    /// Les données vont de la voiture vers l'iPhone.
    private struct Points: View {
        let couleur: Color
        @Environment(\.accessibilityReduceMotion) private var calme
        @State private var phase: CGFloat = 0
        var body: some View {
            Horizontale().stroke(couleur, style: StrokeStyle(lineWidth: F.xxs, lineCap: .round, dash: [0.1, 13], dashPhase: phase))
                .onAppear { if !calme { withAnimation(.linear(duration: 0.5).repeatForever(autoreverses: false)) { phase = -13.1 } } }
        }
    }

    private struct Horizontale: Shape {
        func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: r.minX, y: r.midY)); $0.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

/// Comment lire la voiture. Rien ne lui est demandé avant ce choix.
private struct ChoixLecture: View {
    let fini: () -> Void
    @Environment(Liaison.self) private var liaison

    var body: some View {
        VStack(alignment: .leading, spacing: F.s) {
            VStack(alignment: .leading, spacing: F.xxs) {
                Text("Comment lire la voiture ?").font(.large(.title3)).accessibilityAddTraits(.isHeader)
                Text("Premier essai garée. L’interroger peut allumer des voyants sur certaines e-208 récentes, surtout l’ABS. Au premier, retire le boîtier.")
                    .font(.footnote).foregroundStyle(Color(Palette.texteDoux)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, F.xs).padding(.top, F.xs)
            ForEach(ModeLecture.allCases, id: \.self) { m in
                Button {
                    liaison.lire(m)
                    liaison.relever()
                    fini()
                } label: {
                    HStack(spacing: F.s) {
                        Pictogramme(nom: m.icone)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.nom).font(.large(.headline)).foregroundStyle(Color(Palette.texte))
                            Text(m.apport).font(.footnote).foregroundStyle(Color(Palette.texteDoux)).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                        Chevron()
                    }
                    .frame(minHeight: F.l)
                    .carte(F.s, rayon: F.m)
                }
                .buttonStyle(Pression())
                .disabled(!liaison.permis(m))
                .opacity(liaison.permis(m) ? 1 : 0.4)
                .accessibilityIdentifier("mode \(m.rawValue)")
            }
        }
    }
}

/// Recherche et choix du boîtier, une seule fois.
private struct Recherche: View {
    let choisi: () -> Void
    @Environment(Liaison.self) private var liaison

    /// Sans radio, chercher ne mène à rien : la consigne remplace les ondes.
    private var radio: Bool { ![.bluetoothCoupe, .autorisationRefusee].contains(liaison.etat) }

    var body: some View {
        VStack(spacing: F.m) {
            Radar(actif: radio && (liaison.enRecherche || !liaison.trouves.isEmpty)).frame(height: F.graphe)
            if !radio { Consigne() } else if liaison.trouves.isEmpty {
                if liaison.enRecherche {
                    Text("Approche-toi de la voiture").foregroundStyle(Color(Palette.texteDoux))
                } else {
                    Text("Aucun boîtier trouvé. Débranche-le, rebranche-le, puis réessaie.").multilineTextAlignment(.center)
                    Button("Réessayer", action: liaison.chercher).buttonStyle(BoutonPlein())
                }
            }
            ForEach(liaison.trouves) { b in
                Button {
                    liaison.choisir(b)
                    choisi()
                } label: {
                    HStack {
                        Pictogramme(nom: "powerplug.fill")
                        Text(b.nom).font(.large(.headline)).foregroundStyle(Color(Palette.texte))
                        Spacer()
                        Image(systemName: "cellularbars", variableValue: Double(min(max(b.signal + 100, 10), 60)) / 60).foregroundStyle(Color(Palette.texte))
                    }
                    .frame(minHeight: F.l)
                    .carte(F.s, rayon: F.m)
                }
                .buttonStyle(Pression())
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.top, F.xs)
        .sensoryFeedback(.success, trigger: liaison.trouves.count) { $1 > $0 }
        .onAppear { liaison.chercher() }
        .onDisappear { liaison.arreterRecherche() }
    }
}

/// Des ondes partent de la voiture tant que la recherche dure.
private struct Radar: View {
    let actif: Bool
    @Environment(\.accessibilityReduceMotion) private var calme

    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                Circle().stroke(Color(Palette.lisere), lineWidth: 2).frame(width: F.xxl + CGFloat(i) * 72)
            }
            if actif, !calme { ForEach(0..<3) { Onde(attente: Double($0) * 0.8) } }
            Circle().fill(Color(Palette.marqueVive)).frame(width: F.xxl)
            Voiture(niveau: 0, statut: Color(0x8A6A50)).frame(width: 63)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private struct Onde: View {
        let attente: Double
        @State private var loin = false
        var body: some View {
            Circle().stroke(Color(Palette.marque), lineWidth: 3).frame(width: F.xxl).scaleEffect(loin ? 2.6 : 1).opacity(loin ? 0 : 0.9)
                .onAppear { withAnimation(.easeOut(duration: 2.4).repeatForever(autoreverses: false).delay(attente)) { loin = true } }
        }
    }
}
