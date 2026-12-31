import XCTest

final class UITests: XCTestCase {
    let app = XCUIApplication()
    func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/shots/\(n).png")) }
    func lancer(_ a: String...) { continueAfterFailure = false; app.launchArguments = a; app.launch() }
    func id(_ s: String) -> XCUIElement { app.descendants(matching: .any)[s].firstMatch }

    func testParcours() {
        lancer("-demo", "-prenom", "Jon")
        XCTAssert(id("croix").waitForExistence(timeout: 15)); sleep(1); shot("1-accueil")
        XCTAssertEqual(app.buttons.matching(identifier: "croix").count, 2)
        id("croix").tap(); sleep(1); shot("2-croix")
        app.buttons["Je l'ai lu"].firstMatch.tap(); sleep(1)
        XCTAssertEqual(app.buttons.matching(identifier: "croix").count, 1)
        id("fini").tap(); sleep(1)
        XCTAssertFalse(app.buttons["croix"].exists)
        app.tabBars.buttons["Étagères"].tap(); XCTAssert(id("dos").waitForExistence(timeout: 5)); sleep(1); shot("3-etageres")
        app.swipeUp(); sleep(1); shot("4-etageres-bas"); app.swipeDown(); sleep(1)
        id("dos").tap(); XCTAssert(id("coche").waitForExistence(timeout: 5)); sleep(1); shot("5-fiche")
        app.buttons["Fermer"].tap(); sleep(1)
        app.tabBars.buttons["Lus"].tap(); sleep(1); shot("6-lus")
        let n = app.buttons.matching(identifier: "coche").count
        id("coche").tap(); sleep(1)
        XCTAssertLessThanOrEqual(app.buttons.matching(identifier: "coche").count, n)
        app.tabBars.buttons["Rechercher"].tap()
        let champ = app.searchFields.firstMatch; XCTAssert(champ.waitForExistence(timeout: 5))
        champ.tap(); champ.typeText("emile zola"); sleep(1); shot("7-recherche")
        XCTAssertEqual(app.buttons.matching(identifier: "ligne").count, 1)
    }

    func testReliures() {
        for r in ["cuir", "toile", "texte"] {
            lancer("-demo", "-reliure", r)
            app.tabBars.buttons["Étagères"].tap(); XCTAssert(id("dos").waitForExistence(timeout: 10)); sleep(1); shot("8-\(r)")
        }
        app.tabBars.buttons["Accueil"].tap(); id("reglages").tap(); sleep(1); shot("9-reglages")
    }

    func testImport() {
        lancer("-demo"); id("reglages").tap(); app.swipeUp(); sleep(1); shot("50-reglages-bas")
        app.buttons["Importer un fichier JSON"].tap()
        let ouvert = app.navigationBars.buttons["Cancel"].waitForExistence(timeout: 40) || app.buttons["Annuler"].exists || app.staticTexts["Recents"].exists; sleep(2); shot("51-fichiers")
        if !ouvert { print("FICHE fichiers : " + app.debugDescription.prefix(1500).replacingOccurrences(of: "\n", with: " / ")) }
        // Partager > Bibliothèque : un fichier reçu d'une autre appli.
        app.terminate(); lancer("-vide"); XCTAssert(id("scanner").waitForExistence(timeout: 10))
        let u = URL(fileURLWithPath: "/tmp/shots/mes-livres.json")
        try? Data("[{\"titre\":\"Livre importé\",\"auteur\":\"Jean Test\",\"statut\":\"en cours\"},{\"titre\":\"Autre livre\"}]".utf8).write(to: u)
        app.launchArguments = []; app.open(u)
        XCTAssert(app.alerts.staticTexts["2 livres ajoutés à ta bibliothèque."].waitForExistence(timeout: 15)); shot("52-importe")
        app.alerts.buttons["OK"].tap(); XCTAssert(app.staticTexts["Livre importé"].firstMatch.waitForExistence(timeout: 5)); shot("53-accueil-importe")
        XCTAssert(ouvert, "sélecteur de fichiers")
    }

    func testTranche() {
        lancer("-demo", "-tranches", "-photoTest")
        app.tabBars.buttons["Étagères"].tap(); XCTAssert(id("dos").waitForExistence(timeout: 10)); sleep(1); shot("16-vraies-tranches")
        id("dos").tap(); let b = id("tranche"); XCTAssert(b.waitForExistence(timeout: 5)); if !b.isHittable { app.swipeUp() }; b.tap()
        app.buttons["Prendre en photo"].tap(); XCTAssert(app.buttons["Valider"].waitForExistence(timeout: 5)); sleep(2); shot("17-recadrage")
        app.buttons["Valider"].tap(); sleep(1); shot("18-fiche-tranche")
        app.buttons["Fermer"].tap(); sleep(1); shot("19-etagere-tranche")
    }

    func testVraieEtagere() {
        lancer("-demo", "-photoTest")
        app.tabBars.buttons["Étagères"].tap(); app.buttons["Ma vraie étagère"].tap(); sleep(1); shot("30-vraie-vide")
        id("photographier").tap(); XCTAssert(app.buttons["Prendre la photo"].waitForExistence(timeout: 5)); shot("31-conseils"); app.buttons["Prendre la photo"].tap()
        XCTAssert(id("repere").waitForExistence(timeout: 240)); sleep(1); shot("32-resultat"); app.swipeUp(); sleep(1); shot("33-resultat-bas")
        app.buttons["Ranger ces livres"].firstMatch.tap(); XCTAssert(id("place").waitForExistence(timeout: 10)); sleep(3); shot("34-rangee")
        let c = id("ou"); c.tap(); c.typeText("dracula\n"); sleep(1); shot("35-clignote")
        XCTAssert(id("resultat").label.contains("Planche 2, 1er"), id("resultat").label)
        id("vue-photo").tap(); sleep(1); shot("36-clignote-photo")
        app.tabBars.buttons["Rechercher"].tap(); let r = app.searchFields.firstMatch; XCTAssert(r.waitForExistence(timeout: 10)); r.tap(); r.typeText("goriot\n"); sleep(1); shot("37-recherche-lieu")
        id("ligne").tap(); sleep(1)
        for n in [2, 9] { id("eval-\(n)").tap(); sleep(1); shot("38-note-\(n)") }
        let t = id("notes"); t.tap(); t.typeText("Lu en vacances, la fin est superbe."); app.buttons["Enregistrer les notes"].tap(); sleep(1); shot("39-notes")
        id("localiser").tap(); sleep(2); shot("40-localise")
        XCTAssert(id("resultat").label.contains("Planche 1, 8e"), id("resultat").label)
        app.terminate(); app.launchArguments = []; app.launch(); app.tabBars.buttons["Rechercher"].tap(); let s = app.searchFields.firstMatch; XCTAssert(s.waitForExistence(timeout: 10)); s.tap(); s.typeText("goriot\n"); sleep(1)
        id("ligne").tap(); XCTAssert(id("notes").waitForExistence(timeout: 5)); XCTAssertEqual(id("notes").value as? String, "Lu en vacances, la fin est superbe.")
    }

    func testTousLesLivres() {
        lancer("-demo")
        app.tabBars.buttons["Rechercher"].tap(); app.buttons["Tous les livres"].tap(); sleep(1); shot("20-tous-vide")
        let champ = app.searchFields.firstMatch; champ.tap(); champ.typeText("le petit prince\n")
        XCTAssert(id("trouvaille").waitForExistence(timeout: 40)); sleep(5); shot("21-tous")
        id("trouvaille").tap(); XCTAssert(id("ajouter").waitForExistence(timeout: 5)); sleep(8); shot("22-trouvaille")
        id("ajouter").tap(); sleep(1); shot("23-ajoute"); XCTAssertFalse(app.buttons["ajouter"].exists)
        app.navigationBars.buttons.matching(identifier: "Fermer").allElementsBoundByIndex.last { $0.isHittable }!.tap(); sleep(1); app.buttons["Ma bibliothèque"].tap(); sleep(1)
        XCTAssert(id("ligne").exists)
    }

    func testAjout() {
        lancer("-vide")
        XCTAssert(id("scanner").waitForExistence(timeout: 15)); shot("10-vide")
        id("scanner").tap(); sleep(2)
        // Le simulateur n'a pas d'appareil photo ; le reste du parcours est le même.
        let refus = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.element(boundBy: 1)
        if refus.waitForExistence(timeout: 2) { refus.tap() }
        for isbn in ["9782070360024", "9782070612758"] {
            app.buttons["Taper l'ISBN"].tap()
            let c = app.alerts.textFields.firstMatch; XCTAssert(c.waitForExistence(timeout: 5)); c.typeText(isbn)
            app.alerts.buttons["Chercher"].tap()
            let vu = id("trouve").waitForExistence(timeout: 40); if !vu { shot("echec-\(isbn)") }
            XCTAssert(vu); sleep(1); shot("11-trouve-\(isbn)")
            app.buttons["En cours"].tap(); app.buttons["Ajouter"].tap()
            XCTAssert(app.buttons["Taper l'ISBN"].waitForExistence(timeout: 5))
        }
        app.buttons["Taper l'ISBN"].tap()
        XCTAssert(app.alerts.textFields.firstMatch.waitForExistence(timeout: 5)); app.alerts.textFields.firstMatch.typeText("2-07-036002-4")
        app.alerts.buttons["Chercher"].tap()
        XCTAssert(app.buttons["Scanner un autre livre"].waitForExistence(timeout: 5)); shot("12-deja")
        app.buttons["Scanner un autre livre"].tap()
        app.buttons["Ajouter à la main"].tap()
        let t = id("titre"); XCTAssert(t.waitForExistence(timeout: 5)); t.tap(); t.typeText("Carnet de famille")
        app.buttons["Enregistrer"].tap(); sleep(1)
        app.buttons["Fermer"].tap(); sleep(1); shot("13-accueil-reel")
        XCTAssertEqual(app.buttons.matching(identifier: "croix").count, 2)
        app.tabBars.buttons["Étagères"].tap(); id("categories").tap()
        let k = id("nouvelle-categorie"); XCTAssert(k.waitForExistence(timeout: 5)); k.tap(); k.typeText("Pompiers\n")
        XCTAssert(app.staticTexts["Pompiers"].waitForExistence(timeout: 5)); shot("14-categories")
        app.buttons["Fermer"].tap(); sleep(1); shot("15-etageres-reelles")
        XCTAssertEqual(app.buttons.matching(identifier: "dos").count, 3)
        // Tout doit rester après une fermeture complète.
        app.terminate(); app.launchArguments = []; app.launch()
        XCTAssert(id("croix").waitForExistence(timeout: 15)); XCTAssertEqual(app.buttons.matching(identifier: "croix").count, 2)
    }
}
