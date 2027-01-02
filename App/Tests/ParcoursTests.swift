import XCTest

/// Le parcours entier sur un iPhone simulé, avec le faux boîtier et une vraie base sur disque.
/// `outils/captures.sh tests` lance `test1`, installe une version plus récente par-dessus, puis lance `test2`.
final class ParcoursTests: XCTestCase {
    // Les machines de GitHub sont parfois très lentes : ce délai n'est atteint que si quelque chose manque vraiment.
    private let attente = 55.0

    override func setUp() { continueAfterFailure = false }

    override func tearDown() async throws {
        guard let t = testRun, t.totalFailureCount > 0 else { return }
        await photo("echec-\(name.split(separator: " ").last?.dropLast() ?? "")")
    }

    @MainActor private func lancer(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(fr-FR)", "-AppleLocale", "fr_FR", "-base", "parcours"] + arguments
        app.launch()
        return app
    }

    @MainActor private func photo(_ nom: String) {
        let p = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        (p.name, p.lifetime) = (nom, .keepAlways)
        add(p)
    }

    @MainActor private func accueil12V(_ app: XCUIApplication, _ texte: String) -> XCUIElement {
        app.buttons.matching(identifier: "carte12V").matching(NSPredicate(format: "label CONTAINS %@", texte)).firstMatch
    }

    @MainActor func test1Parcours() throws {
        let app = lancer("-scenario", "batterieFaible")

        // Aucune donnée, puis recherche et choix du boîtier.
        XCTAssertTrue(accueil12V(app, "aucune mesure").waitForExistence(timeout: attente))
        photo("parcours-1-vide")
        app.buttons["Connecter mon boîtier"].tap()
        let boitier = app.buttons.matching(NSPredicate(format: "label CONTAINS 'IOS-Vlink'")).firstMatch
        XCTAssertTrue(boitier.waitForExistence(timeout: attente))
        boitier.tap()

        // Le relevé part seul. iOS demande alors l'accord pour les notifications : sa fenêtre couvre tout jusqu'à la réponse.
        let accord = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Autoriser"]
        XCTAssertTrue(accord.waitForExistence(timeout: attente), "L'accord pour les notifications n'est pas demandé")
        accord.tap()
        XCTAssertTrue(accord.waitForNonExistence(timeout: attente))
        XCTAssertTrue(accueil12V(app, "12,1 volts").waitForExistence(timeout: attente))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Grosse batterie, charge 72'")).firstMatch.exists)
        photo("parcours-2-releve")

        // Confirmée au repos, la tension basse déclenche une alerte.
        app.buttons["Oui"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["alerte"].waitForExistence(timeout: attente))
        photo("parcours-3-alerte")

        // La courbe.
        app.buttons["carte12V"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["courbe"].waitForExistence(timeout: attente))
        photo("parcours-4-courbe")
        app.navigationBars.buttons.firstMatch.tap()

        // Une saisie au clavier.
        app.buttons["Saisir une tension"].tap()
        let champ = app.textFields["tension"]
        XCTAssertTrue(champ.waitForExistence(timeout: attente))
        champ.tap()
        champ.typeText("12,55")
        photo("parcours-5-clavier")
        app.buttons["Éteinte depuis 2 h"].tap()
        app.buttons["Enregistrer"].tap()
        XCTAssertTrue(accueil12V(app, "12,55 volts").waitForExistence(timeout: attente))

        // Suppression annulée dans l'historique.
        app.buttons["Historique"].tap()
        let ligne = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Saisie' AND label CONTAINS '12,55'")).firstMatch
        XCTAssertTrue(ligne.waitForExistence(timeout: attente))
        for _ in 0..<3 where !ligne.isHittable { app.swipeUp() }
        ligne.swipeLeft()
        app.buttons["Supprimer"].tap()
        photo("parcours-6-suppression")
        XCTAssertTrue(app.buttons["Annuler"].waitForExistence(timeout: attente))
        XCTAssertFalse(ligne.exists)
        app.buttons["Annuler"].tap()
        XCTAssertTrue(ligne.waitForExistence(timeout: attente))

        // L'export ouvre l'enregistrement dans Fichiers.
        app.buttons["Réglages"].tap()
        let exporter = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Exporter en CSV'")).firstMatch
        for _ in 0..<3 where !exporter.isHittable { app.swipeUp() }
        exporter.tap()
        let enregistrer = app.buttons.matching(NSPredicate(format: "label IN {'Enregistrer', 'Déplacer', 'Exporter', 'Save'}")).firstMatch
        XCTAssertTrue(enregistrer.waitForExistence(timeout: attente))
        photo("parcours-7-export")
        enregistrer.tap()
        XCTAssertTrue(enregistrer.waitForNonExistence(timeout: attente))
        XCTAssertFalse(app.alerts.firstMatch.exists, "L'export a échoué")

        // Fermée puis rouverte, l'app retrouve tout.
        app.terminate()
        verifierDonnees(lancer("-scenario", "batterieFaible"))
    }

    /// Lancé après l'installation d'une version plus récente.
    @MainActor func test2MiseAJour() throws {
        let app = lancer("-scenario", "batterieFaible")
        verifierDonnees(app)
        app.buttons["Réglages"].tap()
        for _ in 0..<5 { app.swipeUp() }
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '(999)'")).firstMatch.waitForExistence(timeout: attente), "La nouvelle version n'est pas installée")
        photo("parcours-8-mise-a-jour")
    }

    /// Une visite filmée, pour juger les animations. Lancée seulement par `outils/captures.sh apercu`.
    @MainActor func test0Visite() throws {
        let app = lancer("-demo", "bonne", "-apparence", "sombre")
        XCTAssertTrue(app.buttons["carte12V"].waitForExistence(timeout: attente))
        sleep(3)
        app.buttons["Faire un relevé"].tap()
        sleep(4)
        app.buttons["carte12V"].tap()
        sleep(2)
        app.buttons["1 an"].tap()
        sleep(2)
        let courbe = app.descendants(matching: .any)["courbe"].firstMatch
        courbe.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.5, thenDragTo: courbe.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.5)
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        for onglet in ["Historique", "Réglages", "Historique", "Accueil"] { app.buttons[onglet].tap(); sleep(2) }
        app.buttons["Saisir une tension"].tap()
        let champ = app.textFields["tension"]
        XCTAssertTrue(champ.waitForExistence(timeout: attente))
        champ.tap()
        champ.typeText("12,2")
        sleep(1)
    }

    @MainActor private func verifierDonnees(_ app: XCUIApplication) {
        XCTAssertTrue(accueil12V(app, "12,55 volts").waitForExistence(timeout: attente))
        XCTAssertTrue(app.descendants(matching: .any)["alerte"].exists)
        XCTAssertFalse(app.buttons["Connecter mon boîtier"].exists, "Le boîtier choisi est oublié")
    }

    /// Provisoire : compare quatre variantes de surface et d'icône.
    @MainActor func testEssai() throws {
        for v in ["A", "B", "C", "D"] {
            for ecran in ["saisie", "reglages", "seuils", "etalonnage"] {
                let app = lancer("-demo", "faible", "-ecran", ecran, "-apparence", "sombre", "-essai", v)
                XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: attente))
                sleep(1)
                print("AUDIT \(v) \(ecran)")
                try app.performAccessibilityAudit(for: .contrast) { p in
                    print("AUDIT \(v) \(ecran) | \(p.compactDescription) | \(p.element?.label ?? "-") | \(p.element?.elementType.rawValue ?? 0) | \(p.element?.frame ?? .zero) | \(p.detailedDescription)")
                    return true
                }
            }
        }
    }

    /// Contrastes, zones de touche, noms VoiceOver : l'audit d'Apple sur chaque écran.
    @MainActor func test3Accessibilite() throws {
        continueAfterFailure = true
        for theme in ["sombre", "clair"] {
            for ecran in ["accueil", "detail12V", "detailPack", "historique", "saisie", "reglages", "seuils", "etalonnage"] {
                let app = lancer("-demo", "faible", "-ecran", ecran, "-apparence", theme)
                XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: attente), "\(ecran) reste vide")
                sleep(1)
                try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .trait]) { p in
                    guard let e = p.element else { return true }
                    // Sont écartés : ce que la barre du bas recouvre avant de défiler, les boutons désactivés, et les segments
                    // de courbe que Swift Charts crée pour VoiceOver.
                    if e.frame.maxY > 743 || !e.isEnabled || (p.auditType == .hitRegion && e.elementType == .other) { return true }
                    print("AUDIT \(ecran) \(theme) | \(p.compactDescription) | \(e.label) | \(e.elementType.rawValue) | \(e.frame)")
                    return false
                }
            }
        }
    }
}
