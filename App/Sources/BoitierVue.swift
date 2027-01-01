import SwiftUI
import UIKit
import VoltaCoeur

extension EtatBoitier {
    var texte: String {
        switch self {
        case .aucun: "Aucun boîtier"
        case .recherche: "Recherche du boîtier"
        case .connecte: "Boîtier connecté"
        case .lecture: "Lecture en cours"
        case .horsDePortee: "Boîtier hors de portée"
        case .endormi: "Boîtier endormi ?"
        case .bluetoothCoupe: "Bluetooth coupé"
        case .autorisationRefusee: "Bluetooth refusé"
        case .voitureMuette: "La voiture ne répond pas"
        }
    }

    var icone: String {
        switch self {
        case .connecte: "checkmark.circle"
        case .recherche, .lecture: "arrow.triangle.2.circlepath"
        case .aucun: "plus.circle"
        case .horsDePortee: "location.slash"
        case .endormi: "moon.zzz"
        case .bluetoothCoupe, .autorisationRefusee: "antenna.radiowaves.left.and.right.slash"
        case .voitureMuette: "car"
        }
    }
}

/// Le bas de l'accueil : l'état du boîtier et la seule action utile dans cet état.
struct ActionBoitier: View {
    @Environment(Magasin.self) private var magasin
    @Environment(\.openURL) private var ouvrir

    var body: some View {
        switch magasin.boitier {
        case .lecture, .recherche:
            VStack(alignment: .leading, spacing: F.xs) {
                Text(magasin.boitier == .lecture ? "Lecture en cours" : "Recherche du boîtier").font(.body.weight(.semibold))
                if magasin.boitier == .lecture { ProgressView(value: magasin.progression) } else { ProgressView().progressViewStyle(.linear) }
            }
            .frame(minHeight: F.xl)
            .accessibilityElement(children: .combine)
        case .connecte:
            Button("Faire un relevé", action: magasin.relever).buttonStyle(BoutonPrincipal())
        case .aucun:
            Button("Chercher mon boîtier", action: magasin.relever).buttonStyle(BoutonPrincipal())
        case .horsDePortee:
            Button("Réessayer près de la voiture", action: magasin.relever).buttonStyle(BoutonPrincipal())
        case .endormi:
            avecConsigne("Rebranche le boîtier", "Réessayer", magasin.relever)
        case .voitureMuette:
            avecConsigne("Mets le contact", "Réessayer", magasin.relever)
        case .bluetoothCoupe:
            avecConsigne("Active le Bluetooth dans le centre de contrôle", "Réessayer", magasin.relever)
        case .autorisationRefusee:
            Button("Autoriser le Bluetooth") {
                if let u = URL(string: UIApplication.openSettingsURLString) { ouvrir(u) }
            }.buttonStyle(BoutonPrincipal())
        }
    }

    private func avecConsigne(_ consigne: String, _ titre: String, _ action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: F.xs) {
            Text(consigne).font(.body.weight(.semibold)).foregroundStyle(Color(Palette.texte))
            Button(titre, action: action).buttonStyle(BoutonPrincipal())
        }
    }
}
