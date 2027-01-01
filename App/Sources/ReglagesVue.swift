import SwiftUI
import UniformTypeIdentifiers
import VoltaCoeur

struct ReglagesVue: View {
    @Environment(Magasin.self) private var magasin
    @AppStorage("theme") private var theme = Theme.systeme
    @AppStorage("rappel") private var rappel = true
    @AppStorage("rappelJour") private var jour = 7
    @AppStorage("rappelHeure") private var heure = 9
    @State private var chemin: Page?
    @State private var fichier: Fichier?
    @State private var import_ = false
    @State private var message: String?

    enum Page: Hashable, Identifiable { case seuils, diagnostic; var id: Self { self } }

    var body: some View {
        Form {
            Section("Boîtier") {
                LabeledContent("Vgate iCar Pro", value: magasin.boitier.texte)
                Button("Chercher un autre boîtier", action: magasin.relever)
            }
            Section("Notifications") {
                NavigationLink("Seuils d’alerte", value: Page.seuils)
                Toggle("Rappel de relevé", isOn: $rappel)
                if rappel {
                    Picker("Jour", selection: $jour) {
                        ForEach(1...7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 % 7].capitalized).tag($0) }
                    }
                    Picker("Heure", selection: $heure) { ForEach(5...12, id: \.self) { Text("\($0) h").tag($0) } }
                }
            }
            Section("Données") {
                Button("Exporter en CSV") { fichier = Fichier(data: Data(magasin.sauvegarde.csv().utf8), type: .commaSeparatedText) }
                Button("Sauvegarder tout") { fichier = (try? magasin.sauvegarde.json()).map { Fichier(data: $0, type: .json) } }
                Button("Restaurer une sauvegarde") { import_ = true }
            }
            Section("Apparence") {
                Picker("Thème", selection: $theme) { ForEach(Theme.allCases, id: \.self) { Text($0.nom) } }
            }
            Section {
                NavigationLink("Diagnostic", value: Page.diagnostic)
                LabeledContent("Version", value: version)
            } footer: {
                Text("Formules de lecture : EscoEvObdScanner, par Esa Pelttari, CC BY 4.0.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(Palette.fond))
        .navigationTitle("Réglages")
        .navigationDestination(for: Page.self, destination: page)
        .navigationDestination(item: $chemin, destination: page)
        .fileExporter(isPresented: Binding(get: { fichier != nil }, set: { if !$0 { fichier = nil } }), document: fichier,
                      contentType: fichier?.type ?? .json, defaultFilename: "Volta 208 \(Date().formatted(.iso8601.year().month().day()))") { r in
            if case .failure = r { message = "L’export n’a pas pu être enregistré." }
        }
        .fileImporter(isPresented: $import_, allowedContentTypes: [.json], onCompletion: restaurer)
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
        .task {
            if magasin.options.ecran == .seuils { chemin = .seuils }
            if magasin.options.ecran == .diagnostic { chemin = .diagnostic }
        }
    }

    @ViewBuilder private func page(_ p: Page) -> some View {
        switch p {
        case .seuils: SeuilsVue()
        case .diagnostic: DiagnosticVue()
        }
    }

    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] ?? "") (\(i?["CFBundleVersion"] ?? ""))"
    }

    private func restaurer(_ r: Result<URL, Error>) {
        guard case .success(let url) = r else { return }
        let acces = url.startAccessingSecurityScopedResource()
        defer { if acces { url.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: url), let s = try? Sauvegarde.lire(d) else {
            message = "Ce fichier n’est pas une sauvegarde de Volta 208."
            return
        }
        let n = magasin.importer(s)
        message = n == 0 ? "Aucune nouvelle mesure dans cette sauvegarde." : "\(n) mesures ajoutées."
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

private struct SeuilsVue: View {
    @Environment(Magasin.self) private var magasin

    var body: some View {
        @Bindable var magasin = magasin
        Form {
            Section("12 V au repos") {
                // Chaque seuil reste sous le précédent.
                reglage("À surveiller", $magasin.seuils.bonne, (magasin.seuils.faible + 0.05)...12.8)
                reglage("Faible", $magasin.seuils.faible, (magasin.seuils.urgent + 0.05)...(magasin.seuils.bonne - 0.05))
                reglage("Urgent", $magasin.seuils.urgent, 11.5...(magasin.seuils.faible - 0.05))
            }
            Section("Grosse batterie") {
                Toggle("Alerte de charge basse", isOn: $magasin.seuils.alerteChargeBasse)
                if magasin.seuils.alerteChargeBasse {
                    Stepper(value: $magasin.seuils.chargeBasse, in: 5...50, step: 5) {
                        LabeledContent("Sous", value: "\(Textes.nombre(magasin.seuils.chargeBasse)) %")
                    }
                }
                Stepper(value: $magasin.seuils.garantieSante, in: 50...90, step: 5) {
                    LabeledContent("Santé garantie", value: "\(Textes.nombre(magasin.seuils.garantieSante)) %")
                }
            }
            Section { Button("Revenir aux valeurs d’origine") { magasin.seuils = Seuils() }.disabled(magasin.seuils == Seuils()) }
        }
        .scrollContentBackground(.hidden)
        .background(Color(Palette.fond))
        .navigationTitle("Seuils d’alerte")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func reglage(_ nom: String, _ v: Binding<Double>, _ bornes: ClosedRange<Double>) -> some View {
        Stepper {
            LabeledContent("\(nom) sous", value: Textes.volts(v.wrappedValue)).monospacedDigit()
        } onIncrement: {
            v.wrappedValue = min(bornes.upperBound, ((v.wrappedValue + 0.05) * 100).rounded() / 100)
        } onDecrement: {
            v.wrappedValue = max(bornes.lowerBound, ((v.wrappedValue - 0.05) * 100).rounded() / 100)
        }
    }
}

private struct DiagnosticVue: View {
    @Environment(Magasin.self) private var magasin
    var body: some View {
        Form {
            if magasin.journal.isEmpty {
                Text("Fais un relevé pour remplir le journal").foregroundStyle(Color(Palette.texteDoux))
            } else {
                Section("Commandes du dernier relevé") {
                    ForEach(Array(magasin.journal.enumerated()), id: \.offset) { Text($1).font(.body.monospaced()) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(Palette.fond))
        .navigationTitle("Diagnostic")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ShareLink(item: magasin.journal.joined(separator: "\n")).disabled(magasin.journal.isEmpty)
        }
    }
}
