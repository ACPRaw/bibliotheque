import XCTest
@testable import Bibliotheque

final class Tests: XCTestCase {
    func testISBN() {
        XCTAssertEqual(ISBN.normaliser("978-2-07-036002-4"), "9782070360024")
        XCTAssertEqual(ISBN.normaliser("2-07-036002-4"), "9782070360024")
        XCTAssertNil(ISBN.normaliser("9782070360025"))
        XCTAssertNil(ISBN.normaliser("3017620422003"))
        XCTAssertEqual(ISBN.dix("9782070360024"), "2070360024")
        XCTAssertEqual(ISBN.normaliser("080442957X"), "9780804429573")
    }
    func testNettoyage() {
        XCTAssertEqual(Catalogue.titreBnF("Harry Potter et la chambre des secrets (Nouv. présentation) J. K. Rowling ; traduit"), "Harry Potter et la chambre des secrets")
        XCTAssertEqual(Catalogue.auteurBnF("Camus, Albert (1913-1960). Auteur du texte"), "Albert Camus")
        XCTAssertEqual(Catalogue.auteurBnF("Rowling, J. K.. Auteur du texte"), "J. K. Rowling")
        XCTAssertEqual(Catalogue.titreBnF("L'étranger [Texte imprimé] / Albert Camus"), "L'étranger")
        XCTAssertEqual(Catalogue.titreBnF("Astérix le Gaulois ([Texte imprimé]) texte de René Goscinny ; dessins d'albert Uderzo"), "Astérix le Gaulois")
    }
    /// Vraies requêtes : un résultat par service dans le journal, et au moins une fiche complète.
    func testCatalogues() async {
        for isbn in ["9782070360024", "9782070612758", "9782012101333"] {
            for (n, r) in [("BnF", await Catalogue.bnf(isbn)), ("Google", await Catalogue.google(isbn)), ("OpenLibrary", await Catalogue.openLibrary(isbn))] {
                print("FICHE \(isbn) \(n): \(r)".replacingOccurrences(of: "\n", with: " ").prefix(420))
            }
            guard case .trouve(let f) = await Catalogue.chercher(isbn) else { XCTFail("rien pour \(isbn)"); continue }
            print("FICHE \(isbn) RETENU: \(f.titre) | \(f.auteur) | \(f.editeur) | \(f.annee) | \(f.pages) p | image \(f.image?.size.debugDescription ?? "aucune")")
            XCTAssertFalse(f.titre.isEmpty); XCTAssertFalse(f.titre.contains("("), f.titre); XCTAssertFalse(f.auteur.isEmpty)
        }
    }
    func testExplorer() async {
        for q in ["le petit prince", "harry potter chambre des secrets", "leurs enfants après eux", "asterix"] {
            for (n, r) in [("Google", await Catalogue.explorerGoogle(q)), ("OpenLibrary", await Catalogue.explorerOpenLibrary(q)), ("BnF", await Catalogue.explorerBnF(q))] {
                print("FICHE [\(q)] \(n): \(r.map { "\($0.count) : " + $0.prefix(4).map { "\($0.fiche.titre) (\($0.fiche.auteur), \($0.isbn))" }.joined(separator: " / ") } ?? "panne")")
            }
            let t = await Catalogue.explorer(q) ?? []
            print("FICHE [\(q)] RETENU \(t.count) : " + t.prefix(8).map { "\($0.fiche.titre) (\($0.fiche.auteur))" }.joined(separator: " / "))
            XCTAssertFalse(t.isEmpty, q)
        }
    }
    func testTranche() throws {
        let p = Demo.photo.reduite(1800)
        let c = try XCTUnwrap(Tranche.detecter(p)); print("FICHE coins \(c)")
        let r = try XCTUnwrap(Tranche.redresser(p, c))
        print("FICHE tranche \(r.size)")
        XCTAssertEqual(r.size.width / r.size.height, 150.0 / 900, accuracy: 0.03)
        XCTAssertNotNil(UIFont(name: "DMSans-SemiBold", size: 12))
    }
    func testRapprochement() {
        let l = [Livre(titre: "Les Misérables", auteur: "Victor Hugo"), Livre(titre: "Notre-Dame de Paris", auteur: "Victor Hugo"), Livre(titre: "Ça", auteur: "Stephen King")]
        XCTAssertEqual(Rapprochement.possede(["LES MISERABIES", "Hugo"], l), l[0].id)
        XCTAssertEqual(Rapprochement.possede(["Notre-Dame de Pans"], l), l[1].id)
        XCTAssertNil(Rapprochement.possede(["Victor Hugo"], l)); XCTAssertNil(Rapprochement.possede(["Ca va bien"], l))
        XCTAssertEqual(Rapprochement.possede(["ÇA", "STEPHEN KING"], l), l[2].id)
    }
    func testEtagere() {
        let r = LecteurEtagere.analyser(Demo.photoEtagere)
        for g in r { print("FICHE rang \(g.zone) : " + g.tranches.map { $0.lignes.joined(separator: " + ") }.joined(separator: " | ")) }
        XCTAssertEqual(r.map(\.tranches.count), Demo.etagere.map(\.count))
        let livres = Demo.etagere.joined().map { Livre(titre: $0.0, auteur: $0.1) }
        XCTAssertEqual(r.flatMap(\.tranches).map { t in livres.first { $0.id == Rapprochement.possede(t.lignes, livres) }?.titre }, livres.map(\.titre))
    }
    @MainActor func testMeubles() throws {
        let s = Store(), e = CGSize(width: 390, height: 520)
        let livres = (0..<8).map { Livre(titre: "M\($0)", pages: 300) }; livres.forEach { s.garder($0) }
        let avant = s.meubles.count
        let a = s.ajouterMeuble(etages: 2, ecran: e), b = s.ajouterMeuble(etages: 2, ecran: e)
        defer { s.supprimerMeuble(a); s.supprimerMeuble(b); livres.forEach { s.supprimer($0.id) } }
        func m(_ i: UUID) -> Meuble { s.meubles.first { $0.id == i }! }
        func separes() -> Bool { !s.cadre(m(a)).insetBy(dx: 1, dy: 1).intersects(s.cadre(m(b))) }
        XCTAssertEqual(s.meubles.count, avant + 2); XCTAssert(separes())
        s.changerMeuble(a) { $0.largeur = 1500 }; XCTAssert(separes()); s.ajouterEtage(a); XCTAssertEqual(s.etages(a).count, 3); XCTAssert(separes())
        s.deposer(b, x: m(a).x + 50, bas: m(a).bas); XCTAssert(separes())
        s.changerMeuble(a) { $0.largeur = 150 }; s.remplir(a, livres.map(\.id))
        XCTAssertEqual(s.etages(a).flatMap(\.places).compactMap(\.livre), livres.map(\.id)); XCTAssertGreaterThan(s.etages(a).count, 2)
        // Déplacer : jamais en double, à l'endroit visé.
        let p = s.etages(b)[1].id
        for k in 0..<3 { s.poser(livres[k].id, place: nil, sur: p, 0) }
        XCTAssertEqual(s.etages(b)[1].places.compactMap(\.livre), [livres[2].id, livres[1].id, livres[0].id])
        s.poser(nil, place: s.etages(b)[1].places[0], sur: p, 3)
        XCTAssertEqual(s.etages(b)[1].places.compactMap(\.livre), [livres[1].id, livres[0].id, livres[2].id])
        XCTAssertEqual(s.etages(a).flatMap(\.places).count, 5); XCTAssert(s.emplacement(livres[0].id)!.contains("étagère 2, 2e livre") || s.emplacement(livres[0].id)!.contains("Étagère 2, 2e livre"))
        // Marque-page.
        s.marquer(livres[0].id, page: 999); XCTAssertEqual(s.livre(livres[0].id)?.page, 300); XCTAssertEqual(s.livre(livres[0].id)?.statut, .enCours)
        // Sauvegarde, suppression, restauration.
        let u = try s.exporter(); let noms = s.etages(b)[1].places.map(\.livre)
        s.supprimerMeuble(a); s.supprimerMeuble(b); XCTAssertEqual(s.aRanger.filter { $0.titre.hasPrefix("M") }.count, 8)
        _ = try s.importer(u); XCTAssertEqual(s.etages(b)[1].places.map(\.livre), noms); XCTAssertEqual(Store().etages(a).flatMap(\.places).count, 5)
    }
    @MainActor func testLiens() throws {
        let s = Store(), e = CGSize(width: 390, height: 520)
        let livres = (0..<10).map { Livre(titre: "L\($0)", pages: 600) }; livres.forEach { s.garder($0) }
        let a = s.ajouterMeuble(etages: 3, ecran: e), b = s.ajouterMeuble(etages: 2, ecran: e), c = s.ajouterMeuble(etages: 4, ecran: e)
        defer { for x in [a, b, c] { s.supprimerMeuble(x) }; livres.forEach { s.supprimer($0.id) } }
        func m(_ i: UUID) -> CGRect { s.cadre(s.meubles.first { $0.id == i }!) }
        func bord(_ x: UUID, _ y: UUID, _ g: Double = 0) { let (p, q) = m(x).minX < m(y).minX ? (m(x), m(y)) : (m(y), m(x)); XCTAssertEqual(q.minX - p.maxX, g, accuracy: 0.5); XCTAssertEqual(p.maxY, q.maxY, accuracy: 0.5) }
        s.relier(a, b, planche: false); bord(a, b); XCTAssertEqual(s.ensemble(a), [a, b]); XCTAssertFalse(m(c).insetBy(dx: 1, dy: 1).intersects(m(a).union(m(b))))
        // Ils bougent et s'allongent ensemble.
        s.changerMeuble(a) { $0.largeur = 900 }; bord(a, b)
        let x0 = m(b).minX; s.deposer(a, x: m(a).minX - 3000, bas: m(a).maxY - 4000); bord(a, b); XCTAssertEqual(m(b).minX, x0 - 3000, accuracy: 60)
        // Une planche entre b et c : pleine, elle écarte les meubles.
        let p = try XCTUnwrap(s.relier(b, c, planche: true)); XCTAssertEqual(s.ensemble(a), [a, b, c, p]); XCTAssertNotNil(s.pont(c, b) ?? s.pont(a, c))
        let pl = s.etages(p)[0].id; for l in livres { s.poser(l.id, place: nil, sur: pl, 99) }
        let k = s.meubles.first { $0.id == p }!.pont!; bord(k.a, k.b, m(p).width); XCTAssertGreaterThan(m(p).width, 400)
        XCTAssertEqual(s.emplacement(livres[1].id), "Planche 1, 2e livre"); XCTAssertNil(s.relier(a, c, planche: false))
        // Sauvegarde et reprise.
        let u = try s.exporter(); for x in [a, b, c] { s.supprimerMeuble(x) }; XCTAssertTrue(s.liens.filter { [$0.a, $0.b].contains(a) }.isEmpty); XCTAssertFalse(s.meubles.contains { $0.id == p })
        _ = try s.importer(u); XCTAssertEqual(s.ensemble(a), [a, b, c, p]); bord(a, b); bord(k.a, k.b, m(p).width)
        s.supprimerMeuble(p); XCTAssertEqual(s.aRanger.filter { $0.titre.hasPrefix("L") && $0.pages == 600 }.count, 10)
        s.decrocher(a, b); XCTAssertEqual(s.ensemble(a), [a])
    }
    /// Un fichier de la 3.1 : étagères sans meuble.
    @MainActor func testReprise() throws {
        let p = #"{"livres":[{"id":"11111111-1111-4111-8111-111111111111","titre":"Ancien"}],"categories":[],"planches":[{"id":"22222222-2222-4222-8222-222222222222","nom":"Planche 1","photo":"33333333-3333-4333-8333-333333333333","zone":[0,0,1,1],"places":[{"id":"44444444-4444-4444-8444-444444444444","livre":"11111111-1111-4111-8111-111111111111","texte":"ANCIEN","cadre":[0.1,0.1,0.1,0.8]}]}]}"#
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ancien.json"); try Data(p.utf8).write(to: u)
        let s = Store(); XCTAssertEqual(try s.importer(u), 1)
        let id = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        XCTAssertNotNil(s.emplacement(id)); let m = try XCTUnwrap(s.planches.first { $0.places.contains { $0.livre == id } }?.meuble); XCTAssert(s.meubles.contains { $0.id == m })
        s.supprimerMeuble(m); s.supprimer(id)
    }
    @MainActor func testImports() throws {
        let s = Store(), avant = Set(s.d.livres.map(\.id))
        defer { for l in s.d.livres where !avant.contains(l.id) { s.supprimer(l.id) } }
        func fichier(_ t: String) throws -> URL { let u = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json"); try Data(t.utf8).write(to: u); return u }
        let k = Int.random(in: 1000...9999)
        // Liste venue d'ailleurs, clés en français ou en anglais, avec BOM.
        XCTAssertEqual(try s.importer(fichier("\u{FEFF}[{\"title\":\"Essai A\(k)\",\"authors\":[\"Jean Test\"],\"rating\":4,\"status\":\"read\"},{\"Titre\":\"Essai B\(k)\",\"Auteur\":\"Anne Test\",\"Pages\":\"210\",\"Catégorie\":\"Romans\"}]")), 2)
        let a = try XCTUnwrap(s.d.livres.first { $0.titre == "Essai A\(k)" }); XCTAssertEqual(a.auteur, "Jean Test"); XCTAssertEqual(a.statut, .lu)
        let b = try XCTUnwrap(s.d.livres.first { $0.titre == "Essai B\(k)" }); XCTAssertEqual(b.pages, 210); XCTAssertEqual(s.nomCategorie(b.categorie), "Romans")
        XCTAssertEqual(try s.importer(fichier("{\"books\":[{\"title\":\"Essai A\(k)\",\"author\":\"Jean Test\"},{\"title\":\"Essai C\(k)\"}]}")), 1)
        // Fichier interne sans couvertures, et champs manquants.
        XCTAssertEqual(try s.importer(fichier("{\"livres\":[{\"id\":\"\(UUID())\",\"titre\":\"Essai D\(k)\",\"statut\":\"enCours\"}],\"categories\":[]}")), 1)
        XCTAssertTrue(s.importerEtDire(try fichier("bonjour")).contains("JSON")); XCTAssertTrue(s.importerEtDire(try fichier("{\"a\":1}")).contains("aucun livre"))
    }
    @MainActor func testSauvegarde() throws {
        let s = Store()
        let l = Livre(isbn: "x-\(UUID())", titre: "Essai", categorie: s.d.categories.first?.id)
        let img = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 150)).image { c in UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 100, height: 150)) }
        s.garder(l, image: img, tranche: Demo.tranche(l))
        XCTAssertNotNil(s.livre(l.id)?.tranche)
        XCTAssertNotNil(s.livre(l.id)?.teinteAuto)
        s.statut(l.id, .lu); XCTAssertNotNil(s.livre(l.id)?.fini)
        let u = try s.exporter()
        XCTAssertEqual(try s.importer(u), 0)
        s.supprimer(l.id); XCTAssertNil(s.image(l.id))
        XCTAssertEqual(try s.importer(u), 1)
        XCTAssertNotNil(s.image(l.id)); XCTAssertNotNil(s.tranche(try XCTUnwrap(s.livre(l.id)))); XCTAssertEqual(s.livre(l.id)?.categorie, l.categorie)
        XCTAssertEqual(Store().livre(l.id)?.statut, .lu)
        s.supprimer(l.id)
    }
}
