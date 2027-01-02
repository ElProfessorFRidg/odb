import ActivityKit
import SwiftUI
import VoltaCoeur
import WidgetKit

@main
struct VoltaWidgets: WidgetBundle {
    var body: some Widget {
        WidgetVolta()
        ActiviteTrajet()
    }
}

// MARK: Activité en direct

struct ActiviteTrajet: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TrajetEnDirect.self) { c in
            Ecran(contexte: c).activityBackgroundTint(Color(Palette.fond.sombre)).activitySystemActionForegroundColor(Color(Palette.marque.sombre))
        } dynamicIsland: { c in
            let e = c.state.sansNouvelles(c.isStale), v = e.enAttente ? [] : e.affichees(c.attributes.valeurs)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { if let p = v.first { ValeurVue(valeur: p, etat: e, police: 42).padding(.leading, F.xs) } }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) { ForEach(v.dropFirst(), id: \.self) { ValeurVue(valeur: $0, etat: e, police: F.m) } }.padding(.trailing, F.xs)
                }
                DynamicIslandExpandedRegion(.bottom) { if e.enAttente { ActiviteVue(etat: e, valeurs: []) } }
            } compactLeading: {
                Image(systemName: "car.fill").foregroundStyle(Color(Palette.marque.sombre))
            } compactTrailing: {
                if let p = v.first { ValeurVue(valeur: p, etat: e, police: 15).frame(maxWidth: F.xxl) } else {
                    Image(systemName: "location.fill").foregroundStyle(Color(Palette.marque.sombre)).accessibilityLabel("Prêt à rouler")
                }
            } minimal: {
                Image(systemName: "car.fill").foregroundStyle(Color(Palette.marque.sombre))
            }
            .keylineTint(Color(Palette.marque.sombre))
        }
        .petitFormat()
    }
}

private struct Ecran: View {
    let contexte: ActivityViewContext<TrajetEnDirect>
    var body: some View {
        if #available(iOS 18, *) { SelonLaPlace(contexte: contexte) } else { ActiviteVue(etat: contexte.state, valeurs: contexte.attributes.valeurs, perimee: contexte.isStale) }
    }
}

/// Le petit format s'affiche dans CarPlay à partir d'iOS 26, et sur l'Apple Watch.
@available(iOS 18, *)
private struct SelonLaPlace: View {
    let contexte: ActivityViewContext<TrajetEnDirect>
    @Environment(\.activityFamily) private var format
    var body: some View { ActiviteVue(etat: contexte.state, valeurs: contexte.attributes.valeurs, petite: format == .small, perimee: contexte.isStale) }
}

private extension WidgetConfiguration {
    func petitFormat() -> some WidgetConfiguration {
        if #available(iOS 18, *) { return supplementalActivityFamilies([.small]) }
        return self
    }
}

// MARK: Widget

private struct SelonLeFond: View {
    let resume: Resume?
    let date: Date
    @Environment(\.showsWidgetContainerBackground) private var fond
    @Environment(\.widgetRenderingMode) private var rendu
    var body: some View { WidgetVue(resume: resume, maintenant: date, fond: fond && rendu == .fullColor) }
}

struct WidgetVolta: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "volta", provider: Lecteur()) { e in
            SelonLeFond(resume: e.resume, date: e.date).containerBackground(for: .widget) { WidgetVue.orange }
        }
        .configurationDisplayName("e-208")
        .description("Charge et trajet.")
        .supportedFamilies([.systemSmall])
    }

    struct Entree: TimelineEntry {
        let date: Date
        let resume: Resume?
    }

    struct Lecteur: TimelineProvider {
        func placeholder(in _: Context) -> Entree { Entree(date: .now, resume: Resume(charge: 72, dateCharge: .now, mot12V: "Bonne")) }
        func getSnapshot(in c: Context, completion: @escaping (Entree) -> Void) { completion(c.isPreview ? placeholder(in: c) : Entree(date: .now, resume: .lire())) }
        /// L'app redemande un dessin quand quelque chose change. Sans elle, seuls l'heure devenue date et un état trop vieux changent.
        func getTimeline(in _: Context, completion: @escaping (Timeline<Entree>) -> Void) {
            let r = Resume.lire(), demain = Calendar.current.startOfDay(for: .now).addingTimeInterval(86400 + 60)
            completion(Timeline(entries: ([.now, demain] + [r?.finMot].compactMap { $0 }.filter { $0 > .now }).sorted().map { Entree(date: $0, resume: r) }, policy: .never))
        }
    }
}
