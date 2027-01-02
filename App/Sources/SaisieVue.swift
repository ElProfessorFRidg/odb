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

    @Namespace private var choix

    private var valeur: Double? { Textes.lireTension(tension) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: F.s) {
                    VStack(spacing: F.xs) {
                        HStack(alignment: .firstTextBaseline, spacing: F.xxs) {
                            TextField("Tension", text: $tension, prompt: Text(Textes.nombre(magasin.bilan.derniere?.valeur ?? 12.6, min: 1, max: 2)).foregroundStyle(Color(Palette.texteDoux)))
                                .keyboardType(.decimalPad)
                                .focused($actif)
                                .font(.large(63))
                                .fixedSize()
                                .accessibilityIdentifier("tension")
                            Text("V").font(.large(.title2)).foregroundStyle(Color(Palette.texteDoux))
                        }
                        .frame(maxWidth: .infinity)
                        // Le curseur suit la frappe : on voit tout de suite dans quelle zone tombe la mesure.
                        if tension.count > 1, valeur == nil {
                            Text("Entre 5 et 17 V").font(.footnote.weight(.bold)).foregroundStyle(Color(Affichage12V.urgent.encre)).frame(height: 18)
                        } else {
                            BarreZones(zones: magasin.zones12V, position: valeur.map(Magasin.position))
                        }
                    }
                    .carte(17)
                    VStack(spacing: F.xs) {
                        option(.arretConfirme, "Éteinte depuis 2 h", "parkingsign.circle.fill")
                        option(.arretRecent, "Éteinte depuis peu", "timer")
                        option(.allumee, "Allumée", "key.fill")
                    }
                    DatePicker("Mesurée", selection: $date, in: ...Date()).fontWeight(.medium).frame(minHeight: F.l).carte(F.s, rayon: F.m)
                }
                .foregroundStyle(Color(Palette.texte))
                .padding(F.s)
            }
            .scrollDismissesKeyboard(.interactively)
            .ecran(mesure == nil ? "Tension" : "Modifier")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer", action: enregistrer).fontWeight(.bold).disabled(valeur == nil) }
            }
        }
        .sensoryFeedback(.selection, trigger: contexte)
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
        return Button { withAnimation(.snappy(duration: 0.3)) { contexte = c } } label: {
            HStack(spacing: F.s) {
                Image(systemName: icone).frame(width: F.l)
                Text(nom).fontWeight(.semibold)
                Spacer()
                if actif { Image(systemName: "checkmark").fontWeight(.bold).transition(.scale.combined(with: .opacity)) }
            }
            .foregroundStyle(Color(actif ? Palette.surMarque : Palette.texte))
            .padding(.horizontal, F.s)
            .frame(minHeight: F.xl)
            .background { if actif { RoundedRectangle(cornerRadius: F.m, style: .continuous).fill(Color(Palette.marqueVive)).matchedGeometryEffect(id: "choix", in: choix) } }
            .surface(RoundedRectangle(cornerRadius: F.m, style: .continuous))
        }
        .buttonStyle(Pression())
        .accessibilityAddTraits(actif ? .isSelected : [])
    }

    private func enregistrer() {
        guard let valeur else { return }
        // Une correction garde la source et la réponse brute d'origine.
        var m = mesure ?? Mesure(date: date, source: .manuel, grandeur: .tension12V, brute: tension, valeur: valeur)
        (m.date, m.valeur, m.contexte) = (date, valeur, contexte)
        withAnimation(.snappy) { magasin.enregistrer(m) }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        fermer()
    }
}
