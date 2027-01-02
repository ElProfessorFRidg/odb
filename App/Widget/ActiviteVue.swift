import SwiftUI
import VoltaCoeur
import WidgetKit

/// Une valeur de l'activité, à la taille voulue.
struct ValeurVue: View {
    let valeur: ValeurDirect
    let etat: TrajetEnDirect.ContentState
    let police: CGFloat

    var body: some View {
        Group {
            if valeur == .duree, !etat.fini {
                // iOS fait avancer cette durée tout seul, même sans nouvelle de l'app.
                Text(timerInterval: etat.debut...etat.debut.addingTimeInterval(12 * 3600), countsDown: false).font(.large(police))
            } else {
                Valeur(texte: texte, police: .large(police), unite: .large(max(11, police * 0.36)))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .foregroundStyle(Color(valeur == .puissance && (etat.puissance ?? 0) < 0 ? Affichage12V.enCharge.encre.sombre : Palette.texte.sombre))
        .contentTransition(.numericText())
        .accessibilityLabel(valeur.nom).accessibilityValue(texte)
    }

    private var texte: String {
        switch valeur {
        case .vitesse: "\(etat.vitesse.map { Textes.nombre($0, max: 0) } ?? "–") km/h"
        case .duree: Textes.dureeTrajet(etat.duree ?? 0)
        case .distance: Textes.distance(etat.distance)
        case .puissance: "\(etat.puissance.map { Textes.nombre($0, max: 0) } ?? "–") kW"
        case .charge: "\(etat.charge.map { Textes.nombre($0, max: 0) } ?? "–") %"
        }
    }
}

/// L'activité en direct : la première valeur en très grand, deux autres au plus.
struct ActiviteVue: View {
    let etat: TrajetEnDirect.ContentState
    let valeurs: [ValeurDirect]
    /// Le format de CarPlay et de la montre.
    var petite = false
    var perimee = false

    var body: some View {
        let e = etat.sansNouvelles(perimee), v = e.affichees(valeurs)
        return Group {
            if e.enAttente {
                Label { Text("Prêt à rouler").font(.large(petite ? 17 : F.m)).foregroundStyle(Color(Palette.texte.sombre)) } icon: {
                    Image(systemName: "car.fill").font(.title2).foregroundStyle(Color(Palette.marque.sombre))
                }
                .frame(maxWidth: .infinity, minHeight: petite ? nil : F.xl, alignment: .leading)
            } else if petite {
                VStack(alignment: .leading, spacing: 0) {
                    if let p = v.first { ValeurVue(valeur: p, etat: e, police: 55).frame(maxWidth: .infinity, alignment: .leading) }
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline) {
                        ForEach(Array(v.dropFirst().enumerated()), id: \.offset) { i, x in
                            if i > 0 { Spacer(minLength: F.xs) }
                            ValeurVue(valeur: x, etat: e, police: F.m)
                        }
                    }
                }
            } else {
                HStack(spacing: F.m) {
                    if let p = v.first { ValeurVue(valeur: p, etat: e, police: 68).frame(maxWidth: .infinity, alignment: .leading) }
                    VStack(alignment: .leading, spacing: F.xs) {
                        ForEach(v.dropFirst(), id: \.self) { x in
                            HStack(spacing: F.xs) {
                                Image(systemName: x.icone).font(.headline).foregroundStyle(Color(Palette.marque.sombre)).frame(width: F.m).accessibilityHidden(true)
                                ValeurVue(valeur: x, etat: e, police: 24)
                            }
                        }
                    }
                    .frame(width: 131, alignment: .leading)
                }
            }
        }
        .padding(petite ? F.s : 17)
    }
}

/// Le widget : la charge en très grand, et un bouton pour lancer le trajet à la main.
struct WidgetVue: View {
    let resume: Resume?
    var maintenant = Date()
    /// CarPlay, le mode veille et l'écran teinté retirent le fond orange : l'encre devient claire.
    var fond = true

    private var encre: Color { fond ? Color(Palette.surMarque) : Color(Palette.texte.sombre) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let c = resume?.charge {
                Valeur(texte: "\(Textes.nombre(c, max: 0)) %", police: .large(48), unite: .large(F.m), douce: encre).minimumScaleFactor(0.5)
                Group {
                    if let d = resume?.dateCharge { Text(quand(d)) }
                    if let m = resume?.mot12V, resume?.finMot ?? .distantFuture > maintenant { Text("12 V : \(m.lowercased())") }
                }
                .font(.footnote.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            } else {
                Image(systemName: "car.side.fill").font(.system(size: 48)).accessibilityHidden(true)
            }
            Spacer(minLength: F.xs)
            Group {
                if resume?.trajetEnCours == true { Button(intent: TerminerTrajet()) { mot("Terminer", "stop.fill") } } else { Button(intent: DemarrerTrajet()) { mot("Démarrer", "play.fill") } }
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(encre)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// L'heure de la lecture si c'est aujourd'hui, sinon le jour.
    private func quand(_ d: Date) -> String {
        Calendar.current.isDate(d, inSameDayAs: maintenant) ? "à \(d.formatted(date: .omitted, time: .shortened))" : "le \(d.formatted(.dateTime.day().month(.abbreviated)))"
    }

    private func mot(_ t: String, _ icone: String) -> some View {
        Label(t, systemImage: icone).font(.headline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(Color(Palette.texte.sombre))
            .frame(maxWidth: .infinity, minHeight: 45)
            .background(fond ? Color(Palette.surMarque) : Color(Palette.texte.sombre).opacity(0.2), in: .capsule)
    }

    static var orange: LinearGradient { LinearGradient(colors: [Color(Palette.marqueHaute), Color(Palette.marqueBasse)], startPoint: .topLeading, endPoint: .bottomTrailing) }
}
