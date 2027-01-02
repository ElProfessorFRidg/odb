import SwiftUI
import UniformTypeIdentifiers
import VoltaCoeur

struct ReglagesVue: View {
    @Environment(Appli.self) private var appli
    @Environment(Magasin.self) private var magasin
    @Environment(Liaison.self) private var liaison
    @Environment(Suivi.self) private var suivi
    @Environment(Labo.self) private var labo
    @Environment(\.openURL) private var ouvrir
    @Environment(\.dynamicTypeSize) private var taille
    @AppStorage("theme") private var theme = Theme.sombre
    @State private var boitiers = false
    @State private var fichier: Fichier?
    @State private var choixFichier = false
    @State private var apercu: ApercuImport?
    @State private var rapport: RapportPDF?
    @State private var message: String?
    @State private var refusees = false
    @State private var avecTrajets = false

    var body: some View {
        @Bindable var magasin = magasin
        VStack(spacing: 0) {
            Entete("Réglages") { EmptyView() }
            ScrollView {
                VStack(spacing: F.s) {
                    Bloc {
                        Button { boitiers = true } label: {
                            // Texte très agrandi : l'état passe sous le nom.
                            let sous = taille.isAccessibilitySize && liaison.nom != nil
                            Ligne(icone: "powerplug.fill", nom: liaison.nom ?? "Choisir un boîtier", valeur: sous ? liaison.statut.texte : "") {
                                if liaison.nom != nil, !sous { StatutBoitier() }
                                Chevron()
                            }
                        }
                        Trait()
                        NavigationLink(value: Destination.etalonnage) {
                            Ligne("plusminus", "Étalonnage", magasin.etalonnage.map { ($0.decalage > 0 ? "+" : "") + Textes.volts($0.decalage) } ?? "")
                        }
                        if liaison.nom != nil {
                            Trait()
                            // Le premier choix se fait sur la page du boîtier, là où ses conséquences sont dites.
                            if liaison.choixLecture == nil, !liaison.demo {
                                Button { boitiers = true } label: { Ligne("ear.fill", "Mode de lecture", "À choisir") }
                            } else {
                                Ligne(icone: "ear.fill", nom: "Mode de lecture", dessous: true) {
                                    Picker("Mode de lecture", selection: Binding(get: { liaison.lecture }, set: { liaison.lire($0) })) { ForEach(ModeLecture.allCases.filter { liaison.permis($0) || $0 == liaison.lecture }, id: \.self) { Text($0.nom).tag($0) } }.labelsHidden()
                                        .fixedSize(horizontal: !taille.isAccessibilitySize, vertical: false)
                                        .padding(.horizontal, -F.s)
                                }
                            }
                            Trait()
                            NavigationLink(value: Destination.releves) { Ligne("square.stack.3d.up.fill", "Relevé complet", liaison.releves.isEmpty ? "" : "\(liaison.releves.count)") }
                            Trait()
                            NavigationLink(value: Destination.labo) { Ligne("flask.fill", "Labo", labo.acces == nil ? "" : "Relié") }
                        }
                    }
                    Bloc {
                        NavigationLink(value: Destination.trajets) { Ligne("location.fill", "Trajets", suivi.bloque ? "À autoriser" : suivi.actif ? "Activés" : "") }
                    }
                    Grille(colonnes: 4) {
                        action("doc.richtext.fill", "Rapport", "Rapport PDF") { rapport = RapportPDF(magasin) }
                        action("tablecells.fill", "CSV", "Exporter en CSV") { exporter(csv: true) }
                        action("externaldrive.fill", "Sauvegarde", "Sauvegarder") { if suivi.trajets.isEmpty, suivi.lieux.isEmpty { exporter(csv: false) } else { avecTrajets = true } }
                        action("square.and.arrow.down.fill", "Importer", "Importer") { choixFichier = true }
                    }
                    Bloc {
                        if refusees {
                            Button { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { ouvrir(u) } } label: { Ligne("bell.slash.fill", "Notifications refusées", "Autoriser") }
                            Trait()
                        }
                        NavigationLink(value: Destination.seuils) { Ligne("slider.horizontal.3", "Seuils d’alerte") }
                        Trait()
                        Toggle(isOn: $magasin.rappel.actif.animation(.snappy)) { Ligne(icone: "alarm.fill", nom: "Rappel") { EmptyView() } }
                        if magasin.rappel.actif {
                            HStack {
                                Picker("Jour", selection: $magasin.rappel.jour) {
                                    ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1].capitalized).tag($0) }
                                }
                                Spacer()
                                Picker("Heure", selection: $magasin.rappel.heure) { ForEach(5...12, id: \.self) { Text("\($0) h").tag($0) } }
                            }
                            .labelsHidden().padding(.leading, F.l).padding(.trailing, -F.s).frame(minHeight: 45)
                        }
                    }
                    Pastilles(titre: "Thème", choix: Theme.allCases.map { (valeur: $0, nom: $0.nom) }, valeur: $theme)
                    Bloc {
                        Button { withAnimation { appli.basculerDemo() } } label: { Ligne("play.circle.fill", appli.demo ? "Quitter la démo" : "Voir la démo") }
                        Trait()
                        NavigationLink(value: Destination.diagnostic) { Ligne("waveform.path.ecg", "Diagnostic") }
                    }
                    Text("Volta 208 \(Self.version)\nFormules : EscoEvObdScanner, Esa Pelttari. Communes : GeoNames. CC BY 4.0")
                        .font(.footnote).multilineTextAlignment(.center).foregroundStyle(Color(Palette.texteDoux))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, F.s).padding(.top, F.xxs)
            }
            .racine("Réglages")
        }
        .background(Color(Palette.fond))
        .sheet(isPresented: $boitiers) { BoitierVue() }
        .sheet(item: $apercu) { ImportVue(apercu: $0) { message = $0 } }
        .sheet(item: $rapport) { RapportApercuVue(rapport: $0) }
        .fileExporter(isPresented: Binding(get: { fichier != nil }, set: { if !$0 { fichier = nil } }), document: fichier,
                      contentType: fichier?.type ?? .json, defaultFilename: "Volta 208 \(Date().formatted(.iso8601.year().month().day()))") { r in
            if case .failure = r { message = "Fichier non enregistré." }
        }
        .fileImporter(isPresented: $choixFichier, allowedContentTypes: [.json, .commaSeparatedText, .plainText], onCompletion: importer)
        .confirmationDialog("La sauvegarde contient tes trajets et tes lieux.", isPresented: $avecTrajets, titleVisibility: .visible) { Button("Sauvegarder") { exporter(csv: false) } }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
        .task {
            refusees = await Notifications.refusees()
            if appli.options.ecran == .rapport { rapport = RapportPDF(magasin) }
            if appli.options.ecran == .importation { apercu = .exemple }
        }
    }

    private func action(_ icone: String, _ nom: String, _ vocal: String, _ faire: @escaping () -> Void) -> some View {
        Button(action: faire) {
            VStack(spacing: F.xxs) {
                Image(systemName: icone).font(.title3.weight(.semibold)).foregroundStyle(Color(Palette.marque)).frame(height: F.l)
                Text(nom).font(.caption.weight(.semibold)).foregroundStyle(Color(Palette.texte)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .carte(F.xs, rayon: F.m)
        }
        .buttonStyle(Pression())
        .accessibilityLabel(vocal)
    }

    static var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] ?? "") (\(i?["CFBundleVersion"] ?? ""))"
    }

    /// Une année de trajets pèse lourd : le fichier se prépare à côté, l'écran reste libre.
    private func exporter(csv: Bool) {
        let base = magasin.base
        Task {
            do {
                let s = try magasin.sauvegarde()
                let d = try await Task.detached(priority: .userInitiated) { () throws -> Data in
                    if csv { return Data(s.csv().utf8) }
                    var tout = s
                    tout.trajets = try base.trajets().map { try base.complet($0) }
                    tout.lieux = try base.lieux()
                    return try tout.json()
                }.value
                fichier = Fichier(data: d, type: csv ? .commaSeparatedText : .json)
            } catch { message = "Export impossible. L’historique ne s’ouvre pas." }
        }
    }

    /// Une sauvegarde de l'app en JSON, ou un CSV de Car Scanner.
    private func importer(_ r: Result<URL, Error>) {
        guard case .success(let url) = r else { return }
        let acces = url.startAccessingSecurityScopedResource()
        defer { if acces { url.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: url) else { message = "Fichier illisible."; return }
        if url.pathExtension.lowercased() == "json" {
            do {
                let s = try Sauvegarde.lire(d), n = try magasin.importer(s), t = try suivi.importer(s)
                message = n + t == 0 ? "Rien de nouveau dans cette sauvegarde."
                    : [n > 0 ? Textes.compte(n, "mesure") : nil, t > 0 ? Textes.compte(t, "trajet") : nil].compactMap { $0 }.joined(separator: " et ") + " en plus."
            } catch { message = "Ce n’est pas une sauvegarde de Volta 208." }
            return
        }
        do {
            apercu = ApercuImport(nom: url.lastPathComponent, contenu: try ImportCSV(String(decoding: d, as: UTF8.self), fichier: url.lastPathComponent))
        } catch ErreurImport.sansHeure { message = "Aucune colonne d’heure dans ce CSV."
        } catch { message = "Aucune mesure dans ce CSV." }
    }
}

struct Fichier: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText, .gpx]
    let data: Data
    let type: UTType
    init(data: Data, type: UTType) { (self.data, self.type) = (data, type) }
    init(configuration c: ReadConfiguration) throws { (data, type) = (c.file.regularFileContents ?? Data(), c.contentType) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

// MARK: Import CSV

struct ApercuImport: Identifiable {
    let id = UUID()
    let nom: String
    var contenu: ImportCSV

    /// Pour les captures.
    static var exemple: ApercuImport? {
        let t = "\"SECONDS\";\"PID\";\"VALUE\";\"UNITS\"\n" + (0..<20).map {
            "\(29700 + $0 * 60);Battery SOH;93,5;%\n\(29700 + $0 * 60);State of charge;\(72 - $0 / 4);%\n\(29700 + $0 * 60);Tension 12V;14,4;V\n\(29700 + $0 * 60);Vehicle speed;42;km/h"
        }.joined(separator: "\n")
        return (try? ImportCSV(t, fichier: "2026-12-28_08-15-00.csv")).map { ApercuImport(nom: "2026-12-28_08-15-00.csv", contenu: $0) }
    }
}

private struct ImportVue: View {
    @Environment(Magasin.self) private var magasin
    @Environment(\.dismiss) private var fermer
    @State var apercu: ApercuImport
    let fini: (String) -> Void
    @State private var jour = Date()

    var body: some View {
        let r = apercu.contenu.mesures(connues: magasin.mesures)
        NavigationStack {
            Form {
                Group {
                    Section {
                        LabeledContent("À ajouter", value: "\(r.nouvelles.count)").fontWeight(.bold)
                        if r.doublons > 0 { LabeledContent("Déjà là", value: "\(r.doublons)") }
                        if apercu.contenu.jourManquant { DatePicker("Jour du trajet", selection: $jour, in: ...Date(), displayedComponents: .date) }
                        if let a = r.nouvelles.first, let b = r.nouvelles.last {
                            LabeledContent("Période", value: "\(a.date.formatted(.dateTime.day().month().hour().minute())) – \(b.date.formatted(.dateTime.hour().minute()))")
                        }
                    } footer: { Text("Une mesure par minute est gardée.").foregroundStyle(Color(Palette.texteDoux)) }
                    Section("Colonnes") {
                        ForEach(apercu.contenu.colonnes) { c in
                            Picker(selection: Binding(get: { c.grandeur }, set: { apercu.contenu.associer(c.id, $0) })) {
                                Text("Ignorer").tag(Grandeur?.none)
                                ForEach(Grandeur.allCases.filter { $0 != .cableBranche && $0 != .tension12VVoiture }, id: \.self) { Text(Textes.nom($0)).tag(Grandeur?.some($0)) }
                            } label: { Text(c.nom + (c.unite.isEmpty ? "" : " (\(c.unite))")) }
                        }
                    }
                }
                .listRowBackground(Color(Palette.surface))
            }
            .formulaire("Importer")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        do { try magasin.importer(csv: r.nouvelles); fini("\(Textes.compte(r.nouvelles.count, "mesure")) ajoutée\(r.nouvelles.count > 1 ? "s" : "").") } catch { fini("Rien n’a été importé. L’historique ne s’ouvre pas.") }
                        fermer()
                    }.fontWeight(.bold).disabled(r.nouvelles.isEmpty)
                }
            }
            .onChange(of: jour) { apercu.contenu.choisirJour(jour) }
        }
    }
}

// MARK: Seuils

struct SeuilsVue: View {
    @Environment(Magasin.self) private var magasin

    var body: some View {
        @Bindable var magasin = magasin
        let s = magasin.seuils
        ScrollView {
            VStack(spacing: F.s) {
                Bloc {
                    // Les zones bougent avec les réglages, autour de la dernière tension au repos.
                    BarreZones(zones: magasin.zones12V, position: magasin.bilan.derniereAuRepos.map { Magasin.position($0.valeur) }).padding(.top, F.m).padding(.bottom, F.xs)
                    // Chaque seuil reste sous le précédent.
                    reglage(.surveiller, \.bonne, (s.faible + 0.05)...12.8)
                    Trait()
                    reglage(.faible, \.faible, (s.urgent + 0.05)...(s.bonne - 0.05))
                    Trait()
                    reglage(.urgent, \.urgent, 11.5...(s.faible - 0.05))
                }
                Bloc {
                    Toggle(isOn: $magasin.seuils.alerteChargeBasse.animation(.snappy)) { Ligne(icone: "battery.25percent", nom: "Charge basse") { EmptyView() } }
                    if s.alerteChargeBasse {
                        Trait()
                        Reglage(icone: "percent", nom: "Sous", valeur: "\(Textes.nombre(s.chargeBasse)) %") { magasin.seuils.chargeBasse = borner(s.chargeBasse + 5 * $0, 5...50) }
                    }
                }
                Bloc {
                    Text("Garantie").font(.large(.headline)).padding(.top, F.s)
                    Reglage(icone: "heart.fill", nom: "Santé", valeur: "\(Textes.nombre(s.garantieSante)) %") { magasin.seuils.garantieSante = borner(s.garantieSante + 5 * $0, 50...90) }
                    Trait()
                    Reglage(icone: "calendar", nom: "Durée", valeur: Textes.compte(s.garantieAnnees, "an")) { magasin.seuils.garantieAnnees = Int(borner(Double(s.garantieAnnees) + $0, 1...15)) }
                    Trait()
                    Reglage(icone: "road.lanes", nom: "Distance", valeur: "\(Textes.nombre(s.garantieKm)) km") { magasin.seuils.garantieKm = borner(s.garantieKm + 10_000 * $0, 50_000...300_000) }
                }
                if s != Seuils() { Button("Valeurs d’origine") { withAnimation { magasin.seuils = Seuils() } }.buttonStyle(BoutonDoux()) }
            }
            .padding(F.s)
        }
        .ecran("Seuils")
    }

    private func borner(_ v: Double, _ b: ClosedRange<Double>) -> Double { min(b.upperBound, max(b.lowerBound, v)) }

    private func reglage(_ a: Affichage12V, _ c: WritableKeyPath<Seuils, Double>, _ bornes: ClosedRange<Double>) -> some View {
        Reglage(icone: a.icone, nom: a.mot, valeur: "< \(Textes.volts(magasin.seuils[keyPath: c]))", couleur: a.encre) {
            magasin.seuils[keyPath: c] = (borner(magasin.seuils[keyPath: c] + 0.05 * $0, bornes) * 100).rounded() / 100
        }
    }
}

// MARK: Étalonnage

struct EtalonnageVue: View {
    @Environment(Magasin.self) private var magasin
    @State private var texte = ""
    @FocusState private var actif: Bool

    /// La dernière tension lue par le boîtier, telle qu'il l'a donnée.
    private var boitier: Double? {
        magasin.mesures.last { $0.grandeur == .tension12V && $0.source != .manuel && $0.source != .csv }.flatMap { (try? ReponseELM.tension($0.brute)) ?? $0.valeur }
    }

    var body: some View {
        let e = Textes.lireTension(texte).flatMap { m in boitier.flatMap { Etalonnage(multimetre: m, boitier: $0) } }
        ScrollView {
            VStack(spacing: F.s) {
                HStack(spacing: F.s) {
                    colonne("powerplug.fill", "Boîtier") { Text(boitier.map { Textes.nombre($0, min: 1, max: 2) } ?? "–") }
                    colonne("gauge.with.needle", "Multimètre") {
                        TextField("Multimètre", text: $texte, prompt: Text(boitier.map { Textes.nombre($0, min: 1, max: 2) } ?? "12,6").foregroundStyle(Color(Palette.texteDoux)))
                            .keyboardType(.decimalPad).focused($actif).multilineTextAlignment(.center)
                    }
                }
                if !texte.isEmpty, e == nil { Text("Plus de 1 V d’écart : refais la mesure.").foregroundStyle(Color(Affichage12V.urgent.encre)) }
                Button(e.map { "Appliquer \($0.decalage > 0 ? "+" : "")\(Textes.volts($0.decalage))" } ?? "Appliquer") {
                    magasin.etalonnage = e
                    (texte, actif) = ("", false)
                }
                .buttonStyle(BoutonPlein()).disabled(e == nil)
                if let a = magasin.etalonnage {
                    Button("Retirer \(a.decalage > 0 ? "+" : "")\(Textes.volts(a.decalage))") { magasin.etalonnage = nil }.buttonStyle(BoutonDoux())
                }
                Text("Mesure les deux au même moment, voiture éteinte.").font(.footnote).foregroundStyle(Color(Palette.texteDoux))
            }
            .padding(F.s)
        }
        .ecran("Étalonnage")
    }

    private func colonne(_ icone: String, _ nom: String, @ViewBuilder _ v: () -> some View) -> some View {
        VStack(spacing: F.xs) {
            Image(systemName: icone).font(.title2).foregroundStyle(Color(Palette.marque)).frame(height: F.l).accessibilityHidden(true)
            v().font(.large(F.l)).foregroundStyle(Color(Palette.texte)).lineLimit(1).minimumScaleFactor(0.5).frame(height: 45)
            Text(nom).font(.subheadline).foregroundStyle(Color(Palette.texteDoux)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .carte(F.s)
    }
}

// MARK: Diagnostic

struct DiagnosticVue: View {
    @Environment(Liaison.self) private var liaison
    var body: some View {
        ScrollView {
            if liaison.journal.lignes.isEmpty {
                Vide(icone: "waveform.path.ecg", texte: "Aucun échange").padding(F.s)
            } else {
                LazyVStack(alignment: .leading, spacing: F.xxs) {
                    ForEach(Array(liaison.journal.lignes.suffix(233).enumerated().reversed()), id: \.offset) { _, l in
                        HStack(alignment: .firstTextBaseline, spacing: F.s) {
                            Text(l.date.formatted(.dateTime.hour().minute().second())).foregroundStyle(Color(Palette.texteDoux))
                            Text(l.texte).foregroundStyle(Color(l.texte.hasPrefix("→") ? Palette.marque : Palette.texte))
                        }
                    }
                }
                .font(.footnote.monospaced())
                .frame(maxWidth: .infinity, alignment: .leading)
                .carte()
                .padding(F.s)
            }
        }
        .ecran("Diagnostic")
        .toolbar { ShareLink(item: liaison.journal.texte()).disabled(liaison.journal.lignes.isEmpty) }
    }
}
