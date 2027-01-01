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

    private var valeur: Double? { Textes.lireTension(tension) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: F.s) {
                    HStack(alignment: .firstTextBaseline, spacing: F.xxs) {
                        TextField("Tension", text: $tension, prompt: Text(Textes.nombre(magasin.bilan.derniere?.valeur ?? 12.6, min: 1, max: 2)).foregroundStyle(Color(Palette.texteDoux)))
                            .keyboardType(.decimalPad)
                            .focused($actif)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: F.xl, weight: .bold, design: .rounded)).monospacedDigit()
                            .frame(maxWidth: 178)
                            .accessibilityIdentifier("tension")
                        Text("V").font(.title2.weight(.semibold)).foregroundStyle(Color(Palette.texteDoux))
                    }
                    .frame(maxWidth: .infinity)
                    .carte()
                    .overlay(alignment: .bottom) {
                        if !tension.isEmpty, valeur == nil {
                            Text("Entre 5 et 17 V").font(.footnote.weight(.semibold)).foregroundStyle(Color(Affichage12V.urgent.encre)).padding(.bottom, F.xxs)
                        }
                    }
                    VStack(spacing: F.xs) {
                        option(.arretConfirme, "Éteinte depuis 2 h", "parkingsign.circle.fill")
                        option(.arretRecent, "Éteinte depuis peu", "timer")
                        option(.allumee, "Allumée", "key.fill")
                    }
                    DatePicker("Mesurée", selection: $date, in: ...Date()).frame(minHeight: F.l).carte(F.s, rayon: F.m)
                }
                .foregroundStyle(Color(Palette.texte))
                .padding(F.s)
            }
            .scrollDismissesKeyboard(.interactively)
            .ecran(mesure == nil ? "Nouvelle mesure" : "Modifier")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer", action: enregistrer).fontWeight(.bold).disabled(valeur == nil) }
            }
        }
        .onAppear {
            if let m = mesure {
                (tension, date) = (Textes.nombre(m.valeur, min: 1, max: 3), m.date)
                contexte = m.contexte ?? (magasin.arretProbable(a: m.date, sauf: m) ? .arretConfirme : .arretRecent)
            } else {
                contexte = magasin.arretProbable(a: date) ? .arretConfirme : .arretRecent
            }
            actif = mesure == nil
        }
    }

    private func option(_ c: Contexte, _ nom: String, _ icone: String) -> some View {
        let actif = contexte == c
        return Button { withAnimation(.snappy) { contexte = c } } label: {
            HStack(spacing: F.s) {
                Image(systemName: icone).frame(width: F.l)
                Text(nom).fontWeight(.semibold)
                Spacer()
                if actif { Image(systemName: "checkmark").fontWeight(.bold) }
            }
            .foregroundStyle(Color(actif ? Palette.surMarque : Palette.texte))
            .padding(.horizontal, F.s)
            .frame(minHeight: F.xl)
            .background(Color(actif ? Palette.marqueVive : Palette.surface), in: .rect(cornerRadius: F.m, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(actif ? .isSelected : [])
    }

    private func enregistrer() {
        guard let valeur else { return }
        // Une correction garde la source et la réponse brute d'origine.
        var m = mesure ?? Mesure(date: date, source: .manuel, grandeur: .tension12V, brute: tension, valeur: valeur)
        (m.date, m.valeur, m.contexte) = (date, valeur, contexte)
        withAnimation(.snappy) { magasin.enregistrer(m) }
        fermer()
    }
}
