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
        id("couverture").tap(); app.buttons["Prendre en photo"].tap(); XCTAssert(app.buttons["Valider"].waitForExistence(timeout: 5)); sleep(2); shot("100-couverture")
        app.buttons["Valider"].tap(); sleep(1); app.segmentedControls.buttons["Couverture"].tap(); sleep(1); shot("101-de-face")
        app.buttons["Fermer"].tap(); sleep(1); shot("19-etagere-tranche")
    }

    func testPhotoEtagere() {
        lancer("-demo", "-photoTest")
        app.tabBars.buttons["Étagères"].tap(); app.buttons["Bibliothèque"].firstMatch.tap(); sleep(1); shot("30-biblio-vide")
        id("photographier").tap(); XCTAssert(app.buttons["Prendre la photo"].waitForExistence(timeout: 5)); app.buttons["Prendre la photo"].tap()
        XCTAssert(id("repere").waitForExistence(timeout: 240)); sleep(1); shot("32-resultat")
        app.buttons["Ranger ces livres"].firstMatch.tap(); XCTAssert(id("place").waitForExistence(timeout: 10)); sleep(3); shot("34-rangee")
        let c = id("ou"); c.tap(); c.typeText("dracula\n"); sleep(1); shot("35-clignote")
        XCTAssert(id("resultat").label.contains("Étagère 2, 1er"), id("resultat").label); XCTAssert(id("clignote").exists)
        id("vue-photo").tap(); sleep(1); shot("36-clignote-photo"); app.buttons["Fermer"].tap(); sleep(1)
        app.tabBars.buttons["Rechercher"].tap(); let r = app.searchFields.firstMatch; XCTAssert(r.waitForExistence(timeout: 10)); r.tap(); r.typeText("goriot\n"); sleep(1); shot("37-recherche-lieu")
        id("ligne").tap(); sleep(1); app.swipeUp(); sleep(1)
        id("eval-9").tap(); let t = id("notes"); t.tap(); t.typeText("Lu en vacances, la fin est superbe."); app.buttons["Enregistrer les notes"].tap(); sleep(1); shot("39-notes")
        id("localiser").tap(); sleep(2); shot("40-localise")
        XCTAssert(id("resultat").label.contains("Étagère 1, 8e"), id("resultat").label)
    }

    private func glisser(_ a: XCUICoordinate, _ b: XCUICoordinate, tenu: Double = 0.05) { a.press(forDuration: tenu, thenDragTo: b, withVelocity: 260, thenHoldForDuration: 0.4); sleep(1) }
    private func milieu(_ e: XCUIElement, _ x: Double = 0.5, _ y: Double = 0.5) -> XCUICoordinate { e.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    func testMeubles() {
        lancer("-demo")
        app.tabBars.buttons["Étagères"].tap(); app.buttons["Bibliothèque"].firstMatch.tap()
        id("premier-meuble").tap(); XCTAssert(id("poignee-droite").waitForExistence(timeout: 5)); sleep(1); shot("60-meuble")
        // Allonger avec le doigt : au bord de l'écran, le meuble continue de grandir.
        let avant = id("meuble").frame, d = milieu(id("poignee-droite"))
        d.press(forDuration: 0.05, thenDragTo: milieu(app, 0.985, 0.4), withVelocity: 260, thenHoldForDuration: 1.5); sleep(2); shot("61-allonge")
        XCTAssertGreaterThan(id("meuble").frame.width / id("meuble").frame.height, avant.width / avant.height * 1.3)
        // Tirer le haut : une étagère de plus.
        let h = id("poignee-haut"); glisser(milieu(h), h.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 0, dy: -id("meuble").frame.height / 3))); shot("62-hauteur")
        XCTAssertFalse(id("meuble").label.contains("3 étagères"), id("meuble").label); continueAfterFailure = true
        app.buttons["Couleur Noyer"].tap(); sleep(1); shot("63-couleur")
        app.buttons["Remplir"].tap(); XCTAssert(id("tout-cocher").waitForExistence(timeout: 5)); sleep(1); shot("64-remplir")
        for t in ["Le Père Goriot", "Les Fleurs du mal", "Baskerville", "Une étude en rouge", "La Princesse"] { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch.tap() }
        id("ranger-choix").tap(); sleep(2); shot("65-rempli"); id("meuble-ok").tap(); sleep(1)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "place").count, 5)
        // Glisser un livre de la réserve vers une étagère.
        shot("66-reserve")
        let m = id("meuble"), a = id("attente"); let titre = a.label.replacingOccurrences(of: ", à ranger", with: "")
        a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.6, thenDragTo: milieu(m, 0.5, 0.85), withVelocity: 260, thenHoldForDuration: 0.4); sleep(2); shot("67-glisse")
        let place = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'place' AND label == %@", titre)).firstMatch
        XCTAssert(place.exists, titre); XCTAssertFalse((place.value as? String ?? "tagère 1,").contains("tagère 1,"), "\(place.value ?? "")")
        // Déplacer un livre déjà posé.
        glisser(milieu(place), milieu(m, 0.9, 0.15), tenu: 0.7); XCTAssert((place.value as? String ?? "").contains("tagère 1,"), "\(place.value ?? "")"); shot("68-deplace")
        // Toucher un livre ouvre sa fiche.
        milieu(place).tap(); XCTAssert(id("marque-page").waitForExistence(timeout: 5)); app.buttons["Fermer"].tap(); sleep(1)
        // Un second meuble, à côté, sans se chevaucher.
        id("ajouter-meuble").tap(); app.buttons["Ajouter un meuble"].tap(); sleep(2); shot("69-deux")
        let f = app.descendants(matching: .any).matching(identifier: "meuble").allElementsBoundByIndex.map(\.frame); XCTAssertEqual(f.count, 2); XCTAssertFalse(f[0].insetBy(dx: 2, dy: 2).intersects(f[1]), "\(f)")
        id("meuble-ok").tap(); app.terminate(); app.launchArguments = []; app.launch(); app.tabBars.buttons["Étagères"].tap(); app.buttons["Bibliothèque"].firstMatch.tap(); sleep(2); shot("70-relance")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "place").count, 6)
    }

    func testLiens() {
        lancer("-demo", "-meubles")
        app.tabBars.buttons["Étagères"].tap(); app.buttons["Bibliothèque"].firstMatch.tap(); sleep(2)
        func m(_ k: Int) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'meuble' AND label BEGINSWITH %@", "Meuble \(k)")).firstMatch }
        milieu(m(2), 0.5, 0.8).tap(); sleep(1); shot("90-choisi"); XCTAssert(id("maillon").waitForExistence(timeout: 5)); id("maillon").tap(); sleep(1); shot("91-accroche")
        continueAfterFailure = true
        XCTAssert(id("ferrure").exists); XCTAssertEqual(m(1).frame.maxX, m(2).frame.minX, accuracy: 2)
        // Déplacer l'un emporte l'autre.
        let avant = m(1).frame.minX - m(2).frame.minX
        glisser(milieu(m(2), 0.5, 0.8), milieu(m(2), 0.5, 0.8).withOffset(CGVector(dx: -60, dy: -50))); sleep(1)
        XCTAssertEqual(m(1).frame.minX - m(2).frame.minX, avant, accuracy: 3)
        // La planche.
        app.buttons["Relier"].tap(); sleep(1); shot("92-relier"); app.buttons.matching(NSPredicate(format: "label CONTAINS 'Poser une planche'")).firstMatch.tap(); sleep(2); shot("93-planche")
        XCTAssert(id("pont").exists); XCTAssertGreaterThan(m(2).frame.minX - m(1).frame.maxX, 20)
        let y = id("pont").frame.midY; glisser(milieu(id("pont"), 0.5, 0.5), milieu(id("pont"), 0.5, 0.5).withOffset(CGVector(dx: 0, dy: -id("pont").frame.height * 0.9))); shot("94-plus-haut")
        XCTAssertLessThan(id("pont").frame.midY, y - 15)
        app.buttons["Remplir"].tap(); XCTAssert(id("tout-cocher").waitForExistence(timeout: 5)); id("tout-cocher").tap(); id("ranger-choix").tap(); sleep(2); id("meuble-ok").tap(); sleep(1); shot("95-garnie")
        id("ou").tap(); id("ou").typeText("dracula\n"); sleep(1); shot("96-clignote"); XCTAssert(id("resultat").label.contains("Planche 1"), id("resultat").label)
    }

    func testApparence() {
        lancer("-demo", "-meubles", "-relies"); continueAfterFailure = true
        id("reglages").tap(); app.segmentedControls.buttons["Sombre"].tap(); sleep(1); shot("110-sombre-reglages")
        app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1); shot("111-sombre-accueil")
        app.tabBars.buttons["Étagères"].tap(); XCTAssert(id("dos").waitForExistence(timeout: 5)); sleep(1); shot("112-sombre-etageres")
        let premier = id("dos").label
        id("affichage").tap(); sleep(1); shot("113-menu"); app.buttons["Auteur, de Z à A"].tap(); sleep(1); XCTAssertNotEqual(id("dos").label, premier)
        id("affichage").tap(); app.buttons["Par couverture"].tap(); sleep(2); shot("114-couvertures")
        app.buttons["Bibliothèque"].firstMatch.tap(); sleep(2); shot("115-biblio-couvertures")
        id("affichage").tap(); app.buttons["Par tranche"].tap(); sleep(2); shot("116-biblio-sombre")
        milieu(id("meuble"), 0.97, 0.5).tap(); sleep(1); id("trier-meuble").tap(); app.buttons["Titre, de A à Z"].tap(); sleep(1); app.buttons["Titre, de A à Z"].firstMatch.tap(); sleep(1); shot("117-trie")
        app.tabBars.buttons["Lus"].tap(); id("trier").tap(); app.buttons["Titre, de A à Z"].tap(); sleep(1); shot("118-lus")
        app.tabBars.buttons["Rechercher"].tap(); sleep(1); id("trier").tap(); app.buttons["Titre, de Z à A"].tap(); sleep(1); shot("119-recherche"); XCTAssert(id("ligne").label.hasPrefix("Vingt"), id("ligne").label)
        id("ligne").tap(); sleep(1); shot("120-sombre-fiche"); app.buttons["Fermer"].firstMatch.tap(); sleep(1)
        app.tabBars.buttons["Accueil"].tap(); sleep(1); id("reglages").tap(); app.segmentedControls.buttons["Clair"].tap(); app.buttons["Fond Lavande"].tap(); sleep(1); shot("121-lavande")
        app.tabBars.buttons["Étagères"].tap(); sleep(1); shot("122-lavande-biblio")
        // On remet les réglages d'origine pour les autres essais.
        app.tabBars.buttons["Accueil"].tap(); app.buttons["Fond Sauge"].tap(); app.segmentedControls.buttons["Auto"].tap()
    }

    func testMarquePage() {
        lancer("-demo", "-meubles")
        XCTAssert(id("marque-page").waitForExistence(timeout: 10)); id("marque-page").tap()
        let c = app.alerts.textFields.element(boundBy: 0); XCTAssert(c.waitForExistence(timeout: 5)); c.tap(); c.typeText("124"); sleep(1); shot("80-saisie"); app.alerts.buttons["Enregistrer"].tap(); sleep(1); shot("81-accueil")
        XCTAssert(id("marque-page").label.contains("Page 124 sur"), id("marque-page").label)
        app.tabBars.buttons["Étagères"].tap(); app.buttons["Bibliothèque"].firstMatch.tap(); sleep(2); shot("82-ensemble")
        app.pinch(withScale: 2.5, velocity: 2); sleep(1); shot("83-zoom"); XCTAssert(id("tout-voir").exists); id("tout-voir").tap(); sleep(1); XCTAssertFalse(id("tout-voir").exists)
        id("ou").tap(); id("ou").typeText("hugo\n"); sleep(1); shot("84-plusieurs")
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
