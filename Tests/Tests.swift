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
