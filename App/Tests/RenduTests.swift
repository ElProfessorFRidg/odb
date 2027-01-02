import SwiftUI
import VoltaCoeur
import XCTest

/// Dessine à part ce que le simulateur ne montre pas : le petit format, pour CarPlay, et le widget.
/// Ces images servent à juger la lisibilité. Elles ne prouvent rien sur CarPlay.
final class RenduTests: XCTestCase {
    @MainActor private func dessiner(_ nom: String, _ largeur: CGFloat, _ hauteur: CGFloat, _ vue: some View) throws {
        let r = ImageRenderer(content: vue.frame(width: largeur, height: hauteur).environment(\.locale, Locale(identifier: "fr_FR")).environment(\.colorScheme, .dark))
        r.scale = 3
        let image = try XCTUnwrap(r.uiImage)
        XCTAssertEqual(image.size, CGSize(width: largeur, height: hauteur))
        let p = XCTAttachment(image: image)
        (p.name, p.lifetime) = (nom, .keepAlways)
        add(p)
    }

    @MainActor func testRendus() throws {
        let roule = TrajetEnDirect.ContentState(debut: Date().addingTimeInterval(-1240), vitesse: 128, distance: 23_400, puissance: 31, charge: 64)
        var freine = roule, sansBoitier = roule, fini = roule, attente = roule
        freine.puissance = -28
        (sansBoitier.puissance, sansBoitier.charge) = (nil, nil)
        fini.duree = 1860
        attente.enAttente = true
        let fond = Color(Palette.fond.sombre)
        let choix = ValeurDirect.parDefaut
        let cas: [(String, TrajetEnDirect.ContentState, [ValeurDirect], Bool)] = [
            ("roule", roule, choix, false), ("freine", freine, [.puissance, .vitesse, .charge], false), ("sans-boitier", sansBoitier, choix, false),
            ("sans-nouvelles", roule, choix, true), ("fini", fini, choix, false), ("attente", attente, choix, false),
        ]
        for (nom, etat, valeurs, perimee) in cas {
            XCTAssertLessThanOrEqual(etat.affichees(valeurs).count, 3)
            try dessiner("activite-\(nom)", 361, 110, ActiviteVue(etat: etat, valeurs: valeurs, perimee: perimee).frame(maxHeight: .infinity).background(fond))
            try dessiner("activite-\(nom)-petite", 180, 116, ActiviteVue(etat: etat, valeurs: valeurs, petite: true, perimee: perimee).frame(maxHeight: .infinity).background(fond))
        }
        let r = Resume(charge: 72, dateCharge: Date(), mot12V: "Bonne")
        var enCours = r
        enCours.trajetEnCours = true
        try dessiner("widget", 158, 158, WidgetVue(resume: r).padding(16).background(WidgetVue.orange))
        try dessiner("widget-en-cours", 158, 158, WidgetVue(resume: enCours).padding(16).background(WidgetVue.orange))
        try dessiner("widget-sans-partage", 158, 158, WidgetVue(resume: nil).padding(16).background(WidgetVue.orange))
        try dessiner("widget-sans-fond", 158, 158, WidgetVue(resume: r, fond: false).padding(16).background(.black))
    }

    /// Sans le boîtier, rien n'est inventé : la durée prend la place de la charge.
    func testValeursSansBoitier() {
        let e = TrajetEnDirect.ContentState(debut: Date(), vitesse: 50, distance: 1000)
        XCTAssertEqual(e.affichees([.vitesse, .distance, .charge]), [.vitesse, .distance, .duree])
        XCTAssertEqual(e.affichees([.puissance]), [.duree])
        XCTAssertEqual(e.affichees([.vitesse, .puissance, .charge]), [.vitesse, .duree, .distance])
    }
}
