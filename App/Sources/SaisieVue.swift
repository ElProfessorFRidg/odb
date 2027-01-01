import SwiftUI
import VoltaCoeur

/// Ajoute une tension lue au multimètre, ou corrige une mesure.
struct SaisieVue: View {
    @Environment(Magasin.self) private var magasin
    @Environment(\.dismiss) private var fermer
    var mesure: Mesure?
    @State private var tension = ""
    @State private var date = Date()
    @State private var contexte = Contexte.arretConfirme
    @FocusState private var actif: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var corps: CGFloat = F.xl

    private var valeur: Double? { Textes.lireTension(tension) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: F.xs) {
                        TextField("Tension", text: $tension, prompt: Text(Textes.nombre(magasin.bilan.derniere?.valeur ?? 12.6, min: 1, max: 2)))
                            .keyboardType(.decimalPad)
                            .focused($actif)
                            .font(.system(size: min(corps, F.xxl), weight: .semibold).width(.expanded).monospacedDigit())
                            .minimumScaleFactor(0.5)
                        Text("V").font(.title2).foregroundStyle(Color(Palette.texteDoux))
                    }
                    if !tension.isEmpty, valeur == nil {
                        Text("Entre une tension entre 5 et 17 V").foregroundStyle(Color(Affichage12V.urgent.encre))
                    }
                }
                Section("Voiture") {
                    Picker("Voiture", selection: $contexte) {
                        Text("Éteinte depuis plus de 2 h").tag(Contexte.arretConfirme)
                        Text("Éteinte depuis moins de 2 h").tag(Contexte.arretRecent)
                        Text("Allumée").tag(Contexte.allumee)
                    }
                    .pickerStyle(.inline).labelsHidden()
                }
                Section { DatePicker("Mesurée", selection: $date, in: ...Date()) }
            }
            .listRowBackground(Color(Palette.surface))
            .scrollContentBackground(.hidden)
            .background(Color(Palette.fond))
            .navigationTitle(mesure == nil ? "Nouvelle mesure" : "Modifier la mesure")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer", action: enregistrer).disabled(valeur == nil) }
            }
        }
        .onAppear {
            if let m = mesure {
                tension = Textes.nombre(m.valeur, min: 1, max: 2)
                date = m.date
                contexte = m.contexte ?? .arretConfirme
            }
            actif = mesure == nil
        }
    }

    private func enregistrer() {
        guard let valeur else { return }
        // Une correction garde la source et la réponse brute d'origine.
        var m = mesure ?? Mesure(date: date, source: .manuel, grandeur: .tension12V, brute: tension, valeur: valeur)
        m.date = date
        m.valeur = valeur
        m.contexte = contexte
        magasin.enregistrer(m)
        fermer()
    }
}
