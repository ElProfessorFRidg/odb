import CoreLocation
import XCTest

/// Le parcours entier sur un iPhone simulé, avec le faux boîtier et une vraie base sur disque.
/// `outils/captures.sh tests` lance `test1` et `test4`, redémarre l'iPhone, installe une version plus récente par-dessus, puis lance `test2` et `test6`.
final class ParcoursTests: XCTestCase {
    // Les machines de GitHub sont parfois très lentes : ce délai n'est atteint que si quelque chose manque vraiment.
    private let attente = 55.0

    override func setUp() { continueAfterFailure = false }

    override func tearDown() async throws {
        guard let t = testRun, t.totalFailureCount > 0 else { return }
        await photo("echec-\(name.split(separator: " ").last?.dropLast() ?? "")")
    }

    @MainActor private func lancer(base: String = "parcours", _ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(fr-FR)", "-AppleLocale", "fr_FR", "-base", base] + arguments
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
        relier(app, "traction")

        // Le relevé part seul. iOS demande alors l'accord pour les notifications : sa fenêtre couvre tout jusqu'à la réponse.
        let accord = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Autoriser"]
        XCTAssertTrue(accord.waitForExistence(timeout: attente), "L'accord pour les notifications n'est pas demandé")
        accord.tap()
        XCTAssertTrue(accord.waitForNonExistence(timeout: attente))
        XCTAssertTrue(accueil12V(app, "12,1 volts").waitForExistence(timeout: attente))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Grosse batterie, charge 72'")).firstMatch.waitForExistence(timeout: attente))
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

    /// Choisit le boîtier, puis comment lire la voiture. Avant ce choix, elle n'est pas interrogée.
    @MainActor private func relier(_ app: XCUIApplication, _ mode: String) {
        let connecter = app.buttons["Connecter mon boîtier"]
        XCTAssertTrue(connecter.waitForExistence(timeout: attente))
        connecter.tap()
        let b = app.buttons.matching(NSPredicate(format: "label CONTAINS 'IOS-Vlink'")).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: attente))
        b.tap()
        let m = app.buttons["mode \(mode)"]
        XCTAssertTrue(m.waitForExistence(timeout: attente), "Le mode de lecture n'est pas demandé")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Grosse batterie, charge'")).firstMatch.exists, "La voiture a été lue avant le choix")
        photo("boitier-choix-\(mode)")
        m.tap()
        XCTAssertTrue(m.waitForNonExistence(timeout: attente))
    }

    @MainActor private func lireStatut(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any).matching(identifier: "statut").firstMatch }

    @MainActor private func attendre(_ e: XCUIElement, _ etat: String, _ ou: String) {
        let attendu = expectation(for: NSPredicate(format: "label == %@", etat), evaluatedWith: e)
        XCTAssertTrue(XCTWaiter().wait(for: [attendu], timeout: attente) == .completed, "\(ou) : « \(e.label) » au lieu de « \(etat) »")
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

    /// Le trajet enregistré avant le redémarrage et la mise à jour.
    @MainActor func test6CarnetMisAJour() throws {
        let trajets = lancer(base: "trajets")
        trajets.buttons["Historique"].tap()
        XCTAssertTrue(ligneTrajet(trajets).waitForExistence(timeout: attente), "Le trajet a disparu")
        XCTAssertEqual(trajets.descendants(matching: .any).matching(identifier: "trajet").count, 1)
    }

    // MARK: Trajets

    /// Une route inventée, plein est, au milieu de l'océan.
    private func placer(_ metres: Double, kmh: Double) {
        let c = CLLocationCoordinate2D(latitude: 1, longitude: -30 + metres / 111_178)
        XCUIDevice.shared.location = XCUILocation(location: CLLocation(coordinate: c, altitude: 210, horizontalAccuracy: 5, verticalAccuracy: 5, course: 90, speed: kmh / 3.6, timestamp: Date()))
    }

    /// Avance à vitesse constante, une position par seconde. Rend la nouvelle distance depuis le départ.
    private func rouler(_ depart: Double, kmh: Double, secondes: Int) -> Double {
        let debut = Date()
        var x = depart
        while Date().timeIntervalSince(debut) < Double(secondes) {
            Thread.sleep(forTimeInterval: 1)
            x = depart + Date().timeIntervalSince(debut) * kmh / 3.6
            placer(x, kmh: kmh)
        }
        return x
    }

    @MainActor private func ligneTrajet(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any).matching(identifier: "trajet").firstMatch }

    /// Le réglage est à droite de sa ligne : toucher le milieu ne le change pas.
    @MainActor private func activerLesTrajets(_ app: XCUIApplication) {
        app.buttons["Réglages"].tap()
        let page = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Trajets'")).firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: attente))
        page.tap()
        let reglage = app.switches.firstMatch
        XCTAssertTrue(reglage.waitForExistence(timeout: attente))
        XCTAssertEqual(reglage.value as? String, "0", "Les trajets sont activés sans accord")
        reglage.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    /// Selon sa version, iOS écrit « Refuser » ou « Ne pas autoriser ».
    @MainActor private func repondre(_ mots: String...) {
        let choix = NSCompoundPredicate(orPredicateWithSubpredicates: mots.map { NSPredicate(format: "label CONTAINS[c] %@", $0) })
        let b = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons.matching(choix).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: attente), "iOS ne propose pas « \(mots.joined(separator: " » ou « ")) »")
        b.tap()
        XCTAssertTrue(b.waitForNonExistence(timeout: attente))
    }

    /// Un trajet simulé, app en arrière-plan, fermée au milieu puis rouverte. Il ne dit rien du réveil par un vrai iPhone.
    @MainActor func test4Trajet() throws {
        placer(0, kmh: 0)
        let app = lancer(base: "trajets", "-arret", "20")
        activerLesTrajets(app)
        // La seconde fenêtre parle aussi de l'app « active » : le début du mot les distingue.
        repondre("Autoriser lorsque")
        photo("trajet-1-toujours")
        repondre("Toujours autoriser")
        photo("trajet-2-active")
        XCTAssertFalse(app.buttons["Autoriser"].waitForExistence(timeout: 3), "La position n'est pas autorisée")

        XCUIDevice.shared.press(.home)
        var x = rouler(0, kmh: 72, secondes: 55)
        app.activate()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Accueil"].tap()
        let enRoute = app.descendants(matching: .any)["enRoute"]
        print("AUDIT trajet commencé en arrière-plan : \(enRoute.exists)")
        x = rouler(x, kmh: 72, secondes: 13)
        XCTAssertTrue(enRoute.exists, "Le trajet n'a pas commencé")
        photo("trajet-3-en-route")
        // Écran verrouillé : l'activité en direct. Ce que montre CarPlay ne se voit pas ici.
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        x = rouler(x, kmh: 72, secondes: 3)
        XCUIDevice.shared.press(.home)
        x = rouler(x, kmh: 72, secondes: 5)
        photo("trajet-3-verrouille")

        // iOS tue l'app en pleine route.
        app.terminate()
        x = rouler(x, kmh: 72, secondes: 5)
        app.launch()
        x = rouler(x, kmh: 72, secondes: 21)
        XCTAssertTrue(enRoute.exists, "Le trajet n'a pas repris")

        // Garé : des positions continuent d'arriver, à l'arrêt.
        for i in 0..<40 where enRoute.exists { placer(x + Double(i % 2), kmh: 0); Thread.sleep(forTimeInterval: 1) }
        XCTAssertFalse(enRoute.exists, "Le trajet ne s'arrête pas")
        app.buttons["Historique"].tap()
        XCTAssertTrue(ligneTrajet(app).waitForExistence(timeout: attente))
        print("AUDIT \(Int(x)) m simulés, lu : \(ligneTrajet(app).label)")
        photo("trajet-4-carnet")
        // Rien ne prouve que c'était la voiture : l'app le demande.
        app.buttons["Oui"].tap()
        XCTAssertTrue(app.buttons["Oui"].waitForNonExistence(timeout: attente))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "trajet").count, 1)

        // Supprimé, puis repris.
        ligneTrajet(app).swipeLeft()
        app.buttons["Supprimer"].tap()
        XCTAssertTrue(app.buttons["Annuler"].waitForExistence(timeout: attente))
        XCTAssertFalse(ligneTrajet(app).exists)
        app.buttons["Annuler"].tap()
        XCTAssertTrue(ligneTrajet(app).waitForExistence(timeout: attente))
        photo("trajet-5-confirme")
        verifierPage(app)
    }

    /// La page du trajet : courbe au doigt, lieu nommé, coupe, fusion, export. Le carnet finit comme il a commencé.
    @MainActor private func verifierPage(_ app: XCUIApplication) {
        let trajets = app.descendants(matching: .any).matching(identifier: "trajet"), avant = ligneTrajet(app).label
        func ouvrir() {
            ligneTrajet(app).tap()
            XCTAssertTrue(app.descendants(matching: .any)["courbeVitesse"].firstMatch.waitForExistence(timeout: attente))
        }
        func choisir(_ mot: String) {
            app.buttons["Actions"].tap()
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", mot)).firstMatch
            XCTAssertTrue(b.waitForExistence(timeout: attente), "\(mot) manque")
            b.tap()
        }
        func nombre(_ n: Int, _ raison: String) {
            XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: NSPredicate { _, _ in trajets.count == n }, evaluatedWith: nil)], timeout: attente), .completed, raison)
        }

        ouvrir()
        XCTAssertTrue(app.descendants(matching: .any)["carte"].firstMatch.exists)
        let courbe = app.descendants(matching: .any)["courbeVitesse"].firstMatch
        courbe.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.5, thenDragTo: courbe.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.3)
        photo("trajet-7-page")
        let depart = app.buttons["depart"]
        for _ in 0..<4 where !depart.isHittable { app.swipeUp() }
        photo("trajet-8-page-bas")
        depart.tap()
        let champ = app.alerts.firstMatch.textFields.firstMatch
        XCTAssertTrue(champ.waitForExistence(timeout: attente))
        champ.typeText("Atelier")
        app.alerts.buttons["Enregistrer"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'depart' AND label CONTAINS 'Atelier'")).firstMatch.waitForExistence(timeout: attente))

        // Un fichier GPX, départ et arrivée masqués.
        choisir("Exporter")
        XCTAssertEqual(app.switches.firstMatch.value as? String, "1", "Le départ et l'arrivée ne sont pas masqués d'office")
        photo("trajet-9-export")
        app.buttons["Exporter"].firstMatch.tap()
        let enregistrer = app.buttons.matching(NSPredicate(format: "label IN {'Enregistrer', 'Déplacer', 'Save'}")).firstMatch
        XCTAssertTrue(enregistrer.waitForExistence(timeout: attente))
        enregistrer.tap()
        XCTAssertTrue(enregistrer.waitForNonExistence(timeout: attente))
        XCTAssertFalse(app.alerts.firstMatch.exists, "L'export a échoué")

        // Coupé, repris, recoupé, puis réuni.
        choisir("Couper")
        let couper = app.buttons["couperIci"]
        XCTAssertTrue(couper.waitForExistence(timeout: attente))
        photo("trajet-10-couper")
        couper.tap()
        nombre(2, "Le trajet n'est pas coupé")
        app.buttons["Annuler"].tap()
        nombre(1, "La coupe ne se reprend pas")
        XCTAssertTrue(ligneTrajet(app).label.hasSuffix(avant.suffix(13)), "\(ligneTrajet(app).label) au lieu de \(avant)")
        ouvrir()
        choisir("Couper")
        XCTAssertTrue(couper.waitForExistence(timeout: attente))
        couper.tap()
        nombre(2, "Le trajet n'est pas coupé")
        ouvrir()
        choisir("Fusionner")
        nombre(1, "Les trajets ne sont pas réunis")
        print("AUDIT avant : \(avant) | après coupe et fusion : \(ligneTrajet(app).label)")
    }

    /// Position refusée : l'app le dit, et le reste marche.
    @MainActor func test5Refus() throws {
        XCUIApplication().resetAuthorizationStatus(for: .location)
        let app = lancer(base: "refus")
        activerLesTrajets(app)
        repondre("Ne pas autoriser")
        XCTAssertTrue(app.staticTexts["Position refusée"].waitForExistence(timeout: attente))
        photo("trajet-6-refus")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Accueil"].tap()
        app.buttons["Saisir une tension"].tap()
        let champ = app.textFields["tension"]
        XCTAssertTrue(champ.waitForExistence(timeout: attente))
        champ.tap()
        champ.typeText("12,6")
        app.buttons["Éteinte depuis 2 h"].tap()
        app.buttons["Enregistrer"].tap()
        XCTAssertTrue(accueil12V(app, "12,6 volts").waitForExistence(timeout: attente))
    }

    /// Le tableau de bord vit, et le relevé complet montre ce qui change quand on freine.
    @MainActor func test7TableauDeBord() throws {
        let app = lancer("-demo", "bonne", "-apparence", "sombre")
        let ouvrir = app.buttons["En direct"].firstMatch
        XCTAssertTrue(ouvrir.waitForExistence(timeout: attente))
        ouvrir.tap()
        let compteur = app.descendants(matching: .any)["compteur"].firstMatch
        XCTAssertTrue(compteur.waitForExistence(timeout: attente))
        XCTAssertTrue(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "value CONTAINS 'kilowatts' AND value CONTAINS 'Marche avant'"), evaluatedWith: compteur)], timeout: attente) == .completed,
                      "Le compteur reste vide : \(String(describing: compteur.value))")
        let avant = compteur.value as? String
        photo("direct-1-compteur")
        XCTAssertTrue(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "value != %@", avant ?? ""), evaluatedWith: compteur)], timeout: attente) == .completed, "Le compteur ne bouge pas")
        let couple = app.buttons["Couple"]
        while !couple.isHittable { app.swipeUp(velocity: .slow) }
        couple.tap()
        XCTAssertTrue(couple.isSelected)
        XCTAssertEqual(app.descendants(matching: .any)["courbeDirect"].firstMatch.label, "Couple, dernière minute")
        XCTAssertFalse(couple.value as? String == "–")
        photo("direct-2-tuiles")
        let chassis = app.descendants(matching: .any)["chassis"].firstMatch
        while !chassis.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "value CONTAINS 'avant gauche' AND value CONTAINS 'bars'"), evaluatedWith: chassis)], timeout: attente) == .completed, "Pas de freins : \(String(describing: chassis.value))")
        photo("direct-3-freins")
        app.swipeUp()
        sleep(1)
        photo("direct-4-temperatures")

        // Écoute seule : ce qui n'est pas diffusé disparaît, le reste continue.
        let ecoute = app.buttons["Écoute seule"]
        while !ecoute.isHittable { app.swipeUp(velocity: .slow) }
        ecoute.tap()
        XCTAssertTrue(app.buttons["Courant"].waitForNonExistence(timeout: attente))
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        XCTAssertTrue(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "value CONTAINS 'kilomètres-heure'"), evaluatedWith: compteur)], timeout: attente) == .completed, "Rien en écoute : \(String(describing: compteur.value))")
        photo("direct-5-ecoute")
        app.terminate()

        let garee = lancer("-demo", "bonne", "-ecran", "releves", "-apparence", "sombre")
        for (i, m) in ["prete", "frein"].enumerated() {
            let b = garee.buttons["moment \(m)"]
            XCTAssertTrue(b.waitForExistence(timeout: attente))
            b.tap()
            if i == 0 { sleep(3); photo("releve-1-en-cours") }
            XCTAssertTrue(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "value == 'Déjà fait'"), evaluatedWith: b)], timeout: 90) == .completed, "Le relevé \(m) ne finit pas")
        }
        photo("releve-2-liste")
        garee.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Frein appuyé'")).firstMatch.tap()
        XCTAssertTrue(garee.staticTexts.matching(NSPredicate(format: "label CONTAINS 'D403'")).firstMatch.waitForExistence(timeout: attente))
        sleep(1)
        photo("releve-3-comparaison")
    }

    /// Le boîtier dit la même chose partout, et ouvrir sa page ne change rien.
    @MainActor func test9Boitier() throws {
        func verifier(_ app: XCUIApplication, _ etat: String, _ nom: String, recherche: Bool = true) {
            let statut = lireStatut(app)
            attendre(statut, etat, "Accueil")
            photo("boitier-\(nom)-1-accueil")
            app.buttons["Réglages"].tap()
            let ligne = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'IOS-Vlink'")).firstMatch
            XCTAssertTrue(ligne.waitForExistence(timeout: attente))
            XCTAssertTrue(ligne.label.contains(etat), "Réglages : « \(ligne.label) » au lieu de « \(etat) »")
            ligne.tap()
            XCTAssertTrue(app.buttons["Changer de boîtier"].waitForExistence(timeout: attente))
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'statut' AND label == %@", etat)).firstMatch.exists, "La page du boîtier ne dit pas « \(etat) »")
            sleep(1)
            photo("boitier-\(nom)-2-page")
            // Chercher un autre boîtier, puis renoncer. Hors de portée, la recherche ne trouve rien.
            app.buttons["Changer de boîtier"].tap()
            let trouve = app.buttons.matching(NSPredicate(format: "label CONTAINS 'IOS-Vlink' AND NOT (label CONTAINS %@)", etat)).firstMatch
            XCTAssertEqual(trouve.waitForExistence(timeout: recherche ? attente : 3), recherche)
            app.buttons["Fermer"].tap()
            XCTAssertTrue(ligne.waitForExistence(timeout: attente))
            XCTAssertTrue(ligne.label.contains(etat), "Réglages, après la recherche : « \(ligne.label) »")
            app.buttons["Accueil"].tap()
            XCTAssertEqual(statut.label, etat)
        }
        func accorder() {
            let accord = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Autoriser"]
            if accord.waitForExistence(timeout: 8) { accord.tap() }
        }
        // Voiture éteinte : une fois lu, le boîtier est libéré.
        let normal = lancer(base: "boitier", "-scenario", "normal")
        relier(normal, "traction")
        accorder()
        XCTAssertTrue(normal.buttons.matching(NSPredicate(format: "label CONTAINS 'Grosse batterie, charge'")).firstMatch.waitForExistence(timeout: attente))
        verifier(normal, "En veille", "relie")
        normal.terminate()

        // Le même boîtier, resté dans la voiture. Un essai demandé dit quoi faire.
        let absent = lancer(base: "boitier", "-scenario", "normal", "-panne", "absent")
        verifier(absent, "Hors de portée", "absent", recherche: false)
        absent.buttons["Faire un relevé"].tap()
        XCTAssertTrue(absent.staticTexts["Approche-toi, ou rebranche le boîtier"].waitForExistence(timeout: attente))
        XCTAssertTrue(absent.buttons["Réessayer"].exists)
        photo("boitier-absent-3-consigne")
        absent.terminate()

        // Relié, mais muet.
        let fige = lancer(base: "boitier", "-scenario", "normal", "-panne", "muet")
        XCTAssertTrue(fige.staticTexts["Rebranche le boîtier"].waitForExistence(timeout: attente))
        verifier(fige, "Ne répond pas", "fige")
        fige.terminate()

        // En conduite, le lien reste ouvert.
        let roule = lancer(base: "boitier", "-scenario", "conduite")
        verifier(roule, "Connecté", "roule")
        roule.terminate()

        // Voiture endormie : la consigne reste en place pendant le nouvel essai.
        let muette = lancer(base: "muette", "-scenario", "sansReponse")
        relier(muette, "traction")
        accorder()
        verifier(muette, "Voiture endormie", "muette")
        muette.buttons["Réessayer"].tap()
        photo("boitier-muette-3-reprise")
        sleep(1)
        XCTAssertTrue(muette.staticTexts["Mets le contact"].waitForExistence(timeout: attente), "Le nouvel essai ne finit pas")
        attendre(lireStatut(muette), "Voiture endormie", "Après le nouvel essai")
    }

    /// Sans Bluetooth, l'app dit quoi faire, la même chose partout, et le reste marche.
    @MainActor func test10Bluetooth() throws {
        for (radio, etat, geste) in [("eteinte", "Bluetooth coupé", "Active le Bluetooth"), ("refusee", "Bluetooth refusé", "Bluetooth refusé")] {
            let app = lancer(base: "radio-\(radio)", "-scenario", "normal", "-radio", radio)
            // Rien n'est demandé à iOS avant ce bouton.
            XCTAssertTrue(app.buttons["Connecter mon boîtier"].waitForExistence(timeout: attente))
            app.buttons["Connecter mon boîtier"].tap()
            XCTAssertTrue(app.staticTexts[geste].waitForExistence(timeout: attente))
            XCTAssertEqual(app.buttons["Autoriser"].exists, radio == "refusee")
            photo("bluetooth-\(radio)-1-recherche")
            app.buttons["Fermer"].tap()
            attendre(lireStatut(app), etat, "Accueil")
            XCTAssertTrue(app.staticTexts[geste].waitForExistence(timeout: attente))
            photo("bluetooth-\(radio)-2-accueil")
            app.buttons["Saisir une tension"].tap()
            let champ = app.textFields["tension"]
            XCTAssertTrue(champ.waitForExistence(timeout: attente))
            champ.tap()
            champ.typeText("12,6")
            app.buttons["Éteinte depuis 2 h"].tap()
            app.buttons["Enregistrer"].tap()
            XCTAssertTrue(accueil12V(app, "12,6 volts").waitForExistence(timeout: attente))
            app.terminate()
        }
    }

    /// Notifications refusées : les relevés continuent, et les réglages le disent. Lancé sur une app fraîchement installée.
    @MainActor func test11NotificationsRefusees() throws {
        let app = lancer(base: "notifications", "-scenario", "batterieFaible")
        relier(app, "ecoute")
        repondre("Refuser", "Ne pas autoriser")
        XCTAssertTrue(accueil12V(app, "12,1 volts").waitForExistence(timeout: attente))
        app.buttons["Oui"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["alerte"].waitForExistence(timeout: attente))
        app.buttons["Réglages"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Notifications refusées'")).firstMatch.waitForExistence(timeout: attente))
        photo("notifications-refusees")
    }

    /// Le labo : le vrai moteur de scripts, sur la voiture simulée.
    @MainActor func test8Labo() throws {
        let app = lancer("-demo", "bonne", "-ecran", "labo", "-apparence", "sombre")
        let titre = app.staticTexts["laboTitre"]
        func attendre(_ debut: String, _ delai: TimeInterval = 90) {
            XCTAssertTrue(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label BEGINSWITH %@", debut), evaluatedWith: titre)], timeout: delai) == .completed, "« \(debut) » attendu, lu « \(titre.label) »")
        }
        XCTAssertTrue(app.buttons["Lancer"].waitForExistence(timeout: attente))
        photo("labo-1-pret")
        app.buttons["Lancer"].tap()
        attendre("Prête")
        app.buttons["C’est fait"].tap()
        attendre("Codes")
        photo("labo-2-lecture")
        attendre("Appuie sur le frein")
        photo("labo-3-question")
        for _ in 0..<7 { app.buttons["Passer"].tap() }
        attendre("Terminé")
        app.buttons["Envoyer"].tap()
        attendre("Envoyé")
        photo("labo-4-envoye")
        app.terminate()

        // Ce qu'un script ne peut pas faire, même écrit par quelqu'un d'autre.
        let script = """
        const refus = [];
        for (const f of [() => lire('VCU F190'), () => lire('22D410'), () => ecouter('492', 1), () => ecouter('6A2', 1), () => ecouterGroupe('7E0', '7F0', 1)]) {
          try { await f(); refus.push('PASSE'); } catch (e) { refus.push('non'); }
        }
        const acces = [typeof fetch, typeof XMLHttpRequest, typeof require, typeof process].every((t) => t === 'undefined');
        const r = await Promise.all([lire('BMS D410'), lire('VCU D402')]);
        noter('refus', refus);
        afficher(refus.join(' ') + ' ' + acces + ' ' + r[0].valeur);
        await demander(refus.join(' ') + ' ' + acces + ' ' + r[0].valeur);
        inconnu();
        """
        let essai = lancer("-demo", "bonne", "-ecran", "labo", "-script", Data(script.utf8).base64EncodedString())
        XCTAssertTrue(essai.buttons["Lancer"].waitForExistence(timeout: attente))
        essai.buttons["Lancer"].tap()
        let lu = essai.staticTexts["laboTitre"]
        XCTAssertTrue(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "label == 'non non non non non true 72'"), evaluatedWith: lu)], timeout: 60) == .completed, "Lu : \(lu.label)")
        essai.buttons["C’est fait"].tap()
        // Une faute dans le script se voit, et ce qui a été lu reste.
        XCTAssertTrue(essai.staticTexts.matching(NSPredicate(format: "label CONTAINS 'inconnu'")).firstMatch.waitForExistence(timeout: attente))
        XCTAssertTrue(essai.buttons["Envoyer"].exists)
        essai.terminate()

        // Un script qui ne rend jamais la main s'arrête quand même, et le suivant démarre.
        let boucle = lancer("-demo", "bonne", "-ecran", "labo", "-script", Data("afficher('Sans fin'); await attendre(0.2); while (true) {}".utf8).base64EncodedString())
        for _ in 0..<2 {
            XCTAssertTrue(boucle.buttons["Lancer"].waitForExistence(timeout: attente))
            boucle.buttons["Lancer"].tap()
            XCTAssertTrue(boucle.staticTexts["Sans fin"].waitForExistence(timeout: attente))
            sleep(2)
            boucle.buttons["Arrêter"].tap()
        }
        XCTAssertTrue(boucle.buttons["Lancer"].waitForExistence(timeout: attente))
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
        for onglet in ["Historique", "Réglages", "Historique"] { app.buttons[onglet].tap(); sleep(2) }
        ligneTrajet(app).tap()
        let vitesse = app.descendants(matching: .any)["courbeVitesse"].firstMatch
        XCTAssertTrue(vitesse.waitForExistence(timeout: attente))
        sleep(4)
        vitesse.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            .press(forDuration: 0.5, thenDragTo: vitesse.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.5)
        photo("visite-trajet")
        app.swipeUp()
        sleep(2)
        photo("visite-trajet-bas")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(1)
        app.buttons["Accueil"].tap()
        sleep(2)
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

    /// Contrastes, zones de touche, noms VoiceOver : l'audit d'Apple sur chaque écran.
    @MainActor func test3Accessibilite() throws {
        continueAfterFailure = true
        for theme in ["sombre", "clair"] {
            for ecran in ["accueil", "detail12V", "detailPack", "historique", "saisie", "reglages", "seuils", "etalonnage", "trajets", "trajet", "exportTrajets", "reglagesTrajets", "releves", "boitiers", "labo"] {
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
