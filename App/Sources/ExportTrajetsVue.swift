import SwiftUI
import UniformTypeIdentifiers
import VoltaCoeur

extension UTType { static let gpx = UTType(importedAs: "com.topografix.gpx", conformingTo: .xml) }

/// Le seul moyen de sortir des trajets de l'iPhone. Départ et arrivée sont cachés, sauf si l'on décide de les montrer.
struct ExportTrajetsVue: View {
    enum Format { case csv, gpx }
    enum Etendue { case mois, annee, tout }
    enum Filtre { case tous, perso, pro }

    @Environment(Suivi.self) private var suivi
    @Environment(\.dismiss) private var fermer
    /// Un trajet précis, depuis sa page.
    var seul: Trajet?
    @State private var format = Format.csv
    @State private var etendue = Etendue.mois
    @State private var filtre = Filtre.tous
    @State private var masquer = true
    @State private var fichier: Fichier?
    @State private var prepare = false
    @State private var erreur = false

    private var choisis: [Trajet] {
        if let seul { return [seul] }
        let c = Calendar.current
        let debut: Date? = switch etendue {
        case .mois: c.dateInterval(of: .month, for: Date())?.start
        case .annee: c.dateInterval(of: .year, for: Date())?.start
        case .tout: nil
        }
        return suivi.trajets.filter { t in (debut.map { t.debut >= $0 } ?? true) && (filtre == .tous || (t.usage == .pro) == (filtre == .pro)) }
    }

    var body: some View {
        let l = choisis
        NavigationStack {
            ScrollView {
                VStack(spacing: F.s) {
                    Pastilles(titre: "Format", choix: [(.csv, "CSV"), (.gpx, "GPX")], valeur: $format)
                    if seul == nil {
                        Pastilles(titre: "Période", choix: [(.mois, "Ce mois"), (.annee, "Cette année"), (.tout, "Tout")], valeur: $etendue)
                        Pastilles(titre: "Usage", choix: [(.tous, "Tous"), (.perso, "Perso"), (.pro, "Pro")], valeur: $filtre)
                    }
                    Bloc { Toggle(isOn: $masquer) { Ligne(icone: "eye.slash.fill", nom: "Masquer départ et arrivée") { EmptyView() } } }
                    Button { exporter(l) } label: {
                        if prepare { ProgressView().tint(Color(Palette.texteDoux)) } else { Text(seul == nil ? "Exporter \(l.count) trajet\(l.count > 1 ? "s" : "")" : "Exporter") }
                    }
                    .buttonStyle(BoutonPlein()).disabled(l.isEmpty || prepare)
                }
                .padding(F.s)
            }
            .ecran("Exporter")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { fermer() } } }
        }
        .presentationDetents([.height(seul == nil ? 430 : 300), .large])
        .onAppear { if seul != nil { format = .gpx } }
        .fileExporter(isPresented: Binding(get: { fichier != nil }, set: { if !$0 { fichier = nil } }), document: fichier, contentType: fichier?.type ?? .commaSeparatedText,
                      defaultFilename: "Trajets \((seul?.debut ?? Date()).formatted(.iso8601.year().month().day()))") { r in
            if case .success = r { fermer() } else { erreur = true }
        }
        .alert("Fichier non enregistré.", isPresented: $erreur) { Button("OK") {} }
    }

    private func exporter(_ l: [Trajet]) {
        prepare = true
        Task {
            let (f, m) = (format, masquer)
            let noms = Dictionary(uniqueKeysWithValues: Set(l.flatMap { [$0.depart, $0.arrivee].compactMap { $0 } }).compactMap { p in suivi.nom(p).map { (p, $0) } })
            let nom: @Sendable (Position?) -> String? = { $0.flatMap { noms[$0] } }
            let base = suivi.base
            // Une année de GPX fait des centaines de milliers de points : l'écran ne doit pas se figer.
            let d = await Task.detached(priority: .userInitiated) {
                f == .csv ? Data(ExportTrajets.csv(l, masquer: m, nom: nom).utf8)
                    : Data(ExportTrajets.gpx(l.compactMap { try? base.complet($0) }, masquer: m, nom: nom).utf8)
            }.value
            fichier = Fichier(data: d, type: f == .csv ? .commaSeparatedText : .gpx)
            prepare = false
        }
    }
}
