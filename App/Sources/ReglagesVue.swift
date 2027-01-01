import SwiftUI
import UniformTypeIdentifiers
import VoltaCoeur

struct ReglagesVue: View {
    @Environment(Appli.self) private var appli
    @Environment(Magasin.self) private var magasin
    @Environment(Liaison.self) private var liaison
    @Environment(\.openURL) private var ouvrir
    @AppStorage("theme") private var theme = Theme.sombre
    @State private var boitiers = false
    @State private var fichier: Fichier?
    @State private var choixFichier = false
    @State private var apercu: ApercuImport?
    @State private var rapport: RapportPDF?
    @State private var message: String?
    @State private var refusees = false

    var body: some View {
        @Bindable var magasin = magasin
        Form {
            Group {
                Section("Boîtier") {
                    Button { boitiers = true } label: { ligne("powerplug.fill", liaison.nom ?? "Choisir un boîtier", liaison.nom == nil ? "" : liaison.etat.texte) }
                    NavigationLink(value: Destination.etalonnage) {
                        ligne("plusminus", "Étalonnage", magasin.etalonnage.map { ($0.decalage > 0 ? "+" : "") + Textes.volts($0.decalage) } ?? "")
                    }
                    if liaison.nom != nil, !appli.demo {
                        Button("Oublier ce boîtier", role: .destructive, action: liaison.oublier).foregroundStyle(Color(Affichage12V.urgent.encre))
                    }
                }
                Section("Alertes") {
                    if refusees {
                        Button { if let u = URL(string: UIApplication.openNotificationSettingsURLString) { ouvrir(u) } } label: { ligne("bell.slash.fill", "Notifications refusées", "Autoriser") }
                    }
                    NavigationLink(value: Destination.seuils) { ligne("slider.horizontal.3", "Seuils", "") }
                    Toggle(isOn: $magasin.rappel.actif) { ligne("alarm.fill", "Rappel de relevé", "") }
                    if magasin.rappel.actif {
                        Picker("Jour", selection: $magasin.rappel.jour) {
                            ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1].capitalized).tag($0) }
                        }
                        Picker("Heure", selection: $magasin.rappel.heure) { ForEach(5...12, id: \.self) { Text("\($0) h").tag($0) } }
                    }
                }
                Section("Données") {
                    Button { rapport = RapportPDF(magasin) } label: { ligne("doc.richtext.fill", "Rapport PDF", "") }
                    Button { exporter(csv: true) } label: { ligne("tablecells.fill", "Exporter en CSV", "") }
                    Button { exporter(csv: false) } label: { ligne("externaldrive.fill", "Sauvegarder", "") }
                    Button { choixFichier = true } label: { ligne("square.and.arrow.down.fill", "Importer", "") }
                }
                Section("Apparence") {
                    Picker(selection: $theme) { ForEach(Theme.allCases, id: \.self) { Text($0.nom) } } label: { ligne("circle.lefthalf.filled", "Thème", "") }
                    Button { withAnimation { appli.basculerDemo() } } label: { ligne("play.circle.fill", appli.demo ? "Quitter la démo" : "Voir la démo", "") }
                }
                Section {
                    NavigationLink(value: Destination.diagnostic) { ligne("waveform.path.ecg", "Diagnostic", "") }
                    LabeledContent("Version", value: Self.version)
                } footer: {
                    Text("Formules : EscoEvObdScanner, Esa Pelttari, CC BY 4.0").foregroundStyle(Color(Palette.texteDoux))
                }
            }
            .listRowBackground(Color(Palette.surface))
            .foregroundStyle(Color(Palette.texte))
        }
        .formulaire("Réglages")
        .sheet(isPresented: $boitiers) { ChoixBoitierVue() }
        .sheet(item: $apercu) { ImportVue(apercu: $0) { message = $0 } }
        .sheet(item: $rapport) { RapportApercuVue(rapport: $0) }
        .fileExporter(isPresented: Binding(get: { fichier != nil }, set: { if !$0 { fichier = nil } }), document: fichier,
                      contentType: fichier?.type ?? .json, defaultFilename: "Volta 208 \(Date().formatted(.iso8601.year().month().day()))") { r in
            if case .failure = r { message = "Fichier non enregistré." }
        }
        .fileImporter(isPresented: $choixFichier, allowedContentTypes: [.json, .commaSeparatedText, .plainText], onCompletion: importer)
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
        .task {
            refusees = await Notifications.refusees()
            if appli.options.ecran == .rapport { rapport = RapportPDF(magasin) }
            if appli.options.ecran == .importation { apercu = .exemple }
        }
    }

    private func ligne(_ icone: String, _ nom: String, _ valeur: String) -> some View {
        HStack(spacing: F.s) {
            Image(systemName: icone).foregroundStyle(Color(Palette.marque)).frame(width: F.m)
            Text(nom).foregroundStyle(Color(Palette.texte))
            if !valeur.isEmpty { Spacer(minLength: F.xs); Text(valeur).monospacedDigit().foregroundStyle(Color(Palette.texteDoux)) }
        }
        .frame(minHeight: F.l)
    }

    static var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] ?? "") (\(i?["CFBundleVersion"] ?? ""))"
    }

    private func exporter(csv: Bool) {
        do {
            let s = try magasin.sauvegarde()
            fichier = csv ? Fichier(data: Data(s.csv().utf8), type: .commaSeparatedText) : Fichier(data: try s.json(), type: .json)
        } catch { message = "Export impossible : \(error)" }
    }

    /// Une sauvegarde de l'app en JSON, ou un CSV de Car Scanner.
    private func importer(_ r: Result<URL, Error>) {
        guard case .success(let url) = r else { return }
        let acces = url.startAccessingSecurityScopedResource()
        defer { if acces { url.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: url) else { message = "Fichier illisible."; return }
        if url.pathExtension.lowercased() == "json" {
            do {
                let n = try magasin.importer(Sauvegarde.lire(d))
                message = n == 0 ? "Rien de nouveau dans cette sauvegarde." : "\(n) mesures ajoutées."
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
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]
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
                        do { try magasin.importer(csv: r.nouvelles); fini("\(r.nouvelles.count) mesures ajoutées.") } catch { fini("Import impossible : \(error)") }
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
        Form {
            Group {
                Section("12 V au repos") {
                    // Chaque seuil reste sous le précédent.
                    reglage(.surveiller, $magasin.seuils.bonne, (s.faible + 0.05)...12.8)
                    reglage(.faible, $magasin.seuils.faible, (s.urgent + 0.05)...(s.bonne - 0.05))
                    reglage(.urgent, $magasin.seuils.urgent, 11.5...(s.faible - 0.05))
                }
                Section("Grosse batterie") {
                    Toggle("Alerte de charge basse", isOn: $magasin.seuils.alerteChargeBasse)
                    if s.alerteChargeBasse {
                        Stepper(value: $magasin.seuils.chargeBasse, in: 5...50, step: 5) { LabeledContent("Sous", value: "\(Textes.nombre(s.chargeBasse)) %") }
                    }
                }
                Section("Garantie") {
                    Stepper(value: $magasin.seuils.garantieSante, in: 50...90, step: 5) { LabeledContent("Santé", value: "\(Textes.nombre(s.garantieSante)) %") }
                    Stepper(value: $magasin.seuils.garantieAnnees, in: 1...15) { LabeledContent("Durée", value: "\(s.garantieAnnees) ans") }
                    Stepper(value: $magasin.seuils.garantieKm, in: 50_000...300_000, step: 10_000) { LabeledContent("Distance", value: "\(Textes.nombre(s.garantieKm)) km") }
                }
                Section { Button("Valeurs d’origine") { withAnimation { magasin.seuils = Seuils() } }.disabled(s == Seuils()) }
            }
            .listRowBackground(Color(Palette.surface))
        }
        .formulaire("Seuils")
    }

    private func reglage(_ a: Affichage12V, _ v: Binding<Double>, _ bornes: ClosedRange<Double>) -> some View {
        Stepper {
            LabeledContent { Text("< \(Textes.volts(v.wrappedValue))").monospacedDigit() } label: {
                Label { Text(a.mot) } icon: { Image(systemName: a.icone).foregroundStyle(Color(a.encre)) }
            }
        } onIncrement: {
            v.wrappedValue = min(bornes.upperBound, ((v.wrappedValue + 0.05) * 100).rounded() / 100)
        } onDecrement: {
            v.wrappedValue = max(bornes.lowerBound, ((v.wrappedValue - 0.05) * 100).rounded() / 100)
        }
        .accessibilityIdentifier("seuil-\(a.mot)")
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
            Image(systemName: icone).font(.title2).foregroundStyle(Color(Palette.marque))
            v().font(.system(size: F.l, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(Color(Palette.texte)).lineLimit(1).minimumScaleFactor(0.5)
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
                ContentUnavailableView("Aucun échange", systemImage: "waveform.path.ecg")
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
