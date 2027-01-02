import SwiftUI
import UIKit
import VoltaCoeur

extension Magasin: DepotLiaison {
    var tension: Mesure? { bilan.derniere }
}

extension Liaison {
    /// La démo et les essais ont un boîtier simulé, avec les mêmes états que le vrai.
    static func creer(_ m: Magasin) -> Liaison {
        let o = m.options
        var lien: any LienBoitier = Vgate()
        if m.demo { lien = FauxLien(demo: true) } else if let s = o.scenario {
            let f = FauxLien(s, radio: o.radio)
            (f.aPortee, f.muet) = (o.panne != .absent, o.panne == .muet)
            lien = f
        }
        return Liaison(m, lien, demo: m.demo, etat: o.etat, manquantes: o.demo == .partielle ? [.sante, .temperature] : [],
                       animer: { f in withAnimation(.snappy(duration: 0.35)) { f() } }, prolonger: Self.prolonger)
    }

    /// Quelques secondes de plus pour finir un relevé quand l'app passe en arrière-plan.
    private static func prolonger() -> @MainActor () -> Void {
        var fond = UIBackgroundTaskIdentifier.invalid
        @MainActor func finir() {
            if fond != .invalid { UIApplication.shared.endBackgroundTask(fond) }
            fond = .invalid
        }
        fond = UIApplication.shared.beginBackgroundTask { finir() }
        return finir
    }

    struct Statut { let texte, icone: String; let couleur: Teinte }
    /// Le mot, l'icône et la couleur du boîtier, les mêmes sur tous les écrans.
    var statut: Statut {
        demo && etat == .connecte ? Statut(texte: "Démo", icone: "play.circle.fill", couleur: Palette.marque) : Statut(texte: etat.texte, icone: etat.icone, couleur: etat.encre)
    }

    func exporterReleves() -> Data? {
        try? ReleveComplet.exporter(releves.compactMap { releve($0.id) }, app: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
    }
}
