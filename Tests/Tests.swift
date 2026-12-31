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
    /// Vraies photos de bibliothèques (Wikimedia Commons) : résultat à regarder, sans exigence.
    func testVraiesPhotos() async throws {
        let ses = URLSession(configuration: { let c = URLSessionConfiguration.ephemeral; c.httpAdditionalHeaders = ["User-Agent": "BibliothequeTest/1.0 (https://github.com/ACPRaw/bibliotheque)"]; return c }())
        var urls: [String] = []
        for q in ["incategory:Bookshelves", "intitle:bookshelf", "incategory:\"Book spines\"", "intitle:bookshelves", "intitle:bibliothèque intitle:livres"] {
            var c = URLComponents(string: "https://commons.wikimedia.org/w/api.php")!
            c.queryItems = [.init(name: "action", value: "query"), .init(name: "format", value: "json"), .init(name: "generator", value: "search"), .init(name: "gsrnamespace", value: "6"),
                            .init(name: "gsrsearch", value: q + " filemime:jpeg"), .init(name: "gsrlimit", value: "10"), .init(name: "prop", value: "imageinfo"), .init(name: "iiprop", value: "url|size")]
            do {
                let (d, h) = try await ses.data(from: c.url!)
                let o = try JSONSerialization.jsonObject(with: d) as? [String: Any]
                let p = (o?["query"] as? [String: Any])?["pages"] as? [String: [String: Any]] ?? [:]
                print("FICHE commons \(q) : \((h as? HTTPURLResponse)?.statusCode ?? 0), \(p.count) images")
                for v in p.values { if let i = (v["imageinfo"] as? [[String: Any]])?.first, let w = i["width"] as? Int, (2000...7000).contains(w), let u = i["url"] as? String { urls.append(u) } }; if urls.count > 40 { break }
            } catch { print("FICHE commons \(q) : \(error)") }
        }
        for (k, a) in urls.filter { x in ["IKEA", "Books_on", "A_small", "LibraryB", "Kawiarnia", "Bookshelf_of"].contains { x.contains($0) } }.enumerated() {
            guard let u = URL(string: a), let (d, _) = try? await ses.data(from: u), let img = UIImage(data: d)?.reduite(5000) else { print("FICHE photo \(k) refusée \(a)"); continue }
            let v = ["title": a]
            let t0 = Date(), r = LecteurEtagere.analyser(img)
            print("FICHE photo \(k) \(v["title"] ?? "") \(Int(Date().timeIntervalSince(t0))) s")
            for (n, g) in r.enumerated() { print("FICHE   \(k).\(n) : " + g.tranches.map { $0.lignes.joined(separator: " + ") }.joined(separator: " | ").prefix(900)) }
            let s = UIGraphicsImageRenderer(size: img.size).image { x in
                img.draw(at: .zero)
                for (n, g) in r.enumerated() { for t in g.tranches {
                    UIColor(hue: CGFloat(n) * 0.37.truncatingRemainder(dividingBy: 1), saturation: 1, brightness: 1, alpha: 1).setStroke()
                    let f = Penche(place: Place(cadre: [t.cadre.minX, t.cadre.minY, t.cadre.width, t.cadre.height], pente: t.pente), zone: CGRect(x: 0, y: 0, width: 1, height: 1)).path(in: CGRect(origin: .zero, size: img.size)); let b = UIBezierPath(cgPath: f.cgPath); b.lineWidth = 7; b.stroke()
                } }
            }
            try? s.reduite(1800).pngData()?.write(to: URL(fileURLWithPath: "/tmp/shots/vraie-\(k).png"))
        }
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
