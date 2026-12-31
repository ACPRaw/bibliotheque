import UIKit

struct Fiche {
    var titre = "", auteur = "", editeur = "", annee = "", resume = ""
    var pages = 0
    var images: [URL] = []
    var image: UIImage?
}

enum ISBN {
    /// ISBN-13 valide à partir d'un ISBN-10 ou 13, avec ou sans tirets ; nil si la clé est fausse.
    static func normaliser(_ s: String) -> String? {
        let c = s.uppercased().filter { $0.isASCII && ($0.isNumber || $0 == "X") }
        if c.count == 13, c.hasPrefix("978") || c.hasPrefix("979"), !c.contains("X") {
            return cle13(String(c.prefix(12))) == c.last ? c : nil
        }
        if c.count == 10, !c.dropLast().contains("X") {
            return cle10(String(c.prefix(9))) == c.last ? isbn13(String(c.prefix(9))) : nil
        }
        return nil
    }
    static func dix(_ s: String) -> String? {
        guard s.count == 13, s.hasPrefix("978") else { return nil }
        let n = String(s.dropFirst(3).prefix(9))
        return n + String(cle10(n))
    }
    private static func isbn13(_ neuf: String) -> String { "978" + neuf + String(cle13("978" + neuf)) }
    private static func cle13(_ s: String) -> Character {
        let t = s.enumerated().reduce(0) { $0 + $1.element.wholeNumberValue! * ($1.offset % 2 == 0 ? 1 : 3) }
        return Character(String((10 - t % 10) % 10))
    }
    private static func cle10(_ s: String) -> Character {
        let t = s.enumerated().reduce(0) { $0 + $1.element.wholeNumberValue! * (10 - $1.offset) }
        let k = (11 - t % 11) % 11
        return k == 10 ? "X" : Character(String(k))
    }
}

enum Reponse { case trouve(Fiche), rien, panne }

struct Trouvaille: Identifiable {
    let id = UUID()
    var isbn: String
    var fiche: Fiche
    var vignette: URL? { fiche.images.first ?? (isbn.isEmpty ? nil : URL(string: "https://covers.openlibrary.org/b/isbn/\(isbn)-M.jpg?default=false")) }
}

/// Interroge la BnF, Google Livres et Open Library, puis réunit leurs réponses.
enum Catalogue {
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 7
        c.timeoutIntervalForResource = 10
        c.httpAdditionalHeaders = ["User-Agent": "Bibliotheque/1.0 (iOS)", "Accept-Language": "fr"]
        return URLSession(configuration: c)
    }()

    static func chercher(_ isbn: String) async -> Reponse {
        async let a = bnf(isbn)
        async let b = google(isbn)
        async let c = openLibrary(isbn)
        let r = await [a, b, c]
        let fiches: [Fiche] = r.compactMap { if case .trouve(let f) = $0 { f } else { nil } }
        guard var f = fiches.first else {
            return r.allSatisfy { if case .panne = $0 { true } else { false } } ? .panne : .rien
        }
        for g in fiches.dropFirst() {
            if f.titre.isEmpty { f.titre = g.titre }
            if f.auteur.isEmpty { f.auteur = g.auteur }
            if f.editeur.isEmpty { f.editeur = g.editeur }
            if f.annee.isEmpty { f.annee = g.annee }
            if f.resume.isEmpty { f.resume = g.resume }
            if f.pages == 0 { f.pages = g.pages }
            f.images += g.images
        }
        f.images.append(URL(string: "https://covers.openlibrary.org/b/isbn/\(isbn)-L.jpg?default=false")!)
        let limite = Date().addingTimeInterval(9)
        for u in f.images where Date() < limite {
            if let (d, rep) = try? await session.data(for: URLRequest(url: u, timeoutInterval: 5)), (rep as? HTTPURLResponse)?.statusCode == 200,
               let i = UIImage(data: d), i.size.width > 60, i.size.height > 60 { f.image = i; break }
        }
        return .trouve(f)
    }

    private static func json(_ u: String) async -> (Any?, Bool) {
        guard let (d, r) = try? await session.data(from: URL(string: u)!), let h = r as? HTTPURLResponse else { return (nil, true) }
        if h.statusCode == 404 { return (nil, false) }
        guard h.statusCode == 200 else { return (nil, true) }
        return (try? JSONSerialization.jsonObject(with: d), false)
    }

    static func google(_ isbn: String) async -> Reponse {
        let (o, panne) = await json("https://www.googleapis.com/books/v1/volumes?q=isbn:\(isbn)&country=FR")
        if panne { return .panne }
        guard let items = (o as? [String: Any])?["items"] as? [[String: Any]],
              let v = items.first?["volumeInfo"] as? [String: Any] else { return .rien }
        let f = ficheGoogle(v)
        return f.titre.isEmpty ? .rien : .trouve(f)
    }

    private static func ficheGoogle(_ v: [String: Any]) -> Fiche {
        var f = Fiche()
        f.titre = [v["title"] as? String, v["subtitle"] as? String].compactMap { $0 }.joined(separator: " : ")
        f.auteur = (v["authors"] as? [String] ?? []).joined(separator: ", ")
        f.editeur = v["publisher"] as? String ?? ""
        f.annee = String((v["publishedDate"] as? String ?? "").prefix(4))
        f.resume = v["description"] as? String ?? ""
        f.pages = v["pageCount"] as? Int ?? 0
        if let l = v["imageLinks"] as? [String: String], let t = l["thumbnail"] ?? l["smallThumbnail"],
           let u = URL(string: t.replacingOccurrences(of: "http://", with: "https://").replacingOccurrences(of: "&edge=curl", with: "")) { f.images = [u] }
        return f
    }

    static func openLibrary(_ isbn: String) async -> Reponse {
        let (o, panne) = await json("https://openlibrary.org/api/books?bibkeys=ISBN:\(isbn)&format=json&jscmd=data")
        if panne { return .panne }
        guard let v = (o as? [String: Any])?["ISBN:\(isbn)"] as? [String: Any], let titre = v["title"] as? String else { return .rien }
        func noms(_ k: String) -> [String] { (v[k] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String } }
        var f = Fiche()
        f.titre = titre
        f.auteur = noms("authors").joined(separator: ", ")
        f.editeur = noms("publishers").first ?? ""
        f.annee = (v["publish_date"] as? String ?? "").premier(#"\d{4}"#) ?? ""
        f.pages = v["number_of_pages"] as? Int ?? 0
        if let s = (v["cover"] as? [String: Any])?["large"] as? String, let u = URL(string: s) { f.images = [u] }
        return .trouve(f)
    }

    static func bnf(_ isbn: String) async -> Reponse {
        var q = "bib.isbn adj \"\(isbn)\""
        if let d = ISBN.dix(isbn) { q += " or bib.isbn adj \"\(d)\"" }
        var c = URLComponents(string: "https://catalogue.bnf.fr/api/SRU")!
        c.queryItems = [.init(name: "version", value: "1.2"), .init(name: "operation", value: "searchRetrieve"),
                        .init(name: "query", value: q), .init(name: "recordSchema", value: "dublincore"), .init(name: "maximumRecords", value: "1")]
        guard let (d, r) = try? await session.data(from: c.url!), (r as? HTTPURLResponse)?.statusCode == 200 else { return .panne }
        let x = DublinCore(d)
        let f = ficheBnF(x.notices.first ?? [:])
        return f.titre.isEmpty ? .rien : .trouve(f)
    }

    private static func ficheBnF(_ champs: [String: [String]]) -> Fiche {
        var f = Fiche()
        guard let t = champs["title"]?.first else { return f }
        f.titre = titreBnF(t)
        f.auteur = (champs["creator"] ?? []).prefix(2).map(auteurBnF).joined(separator: ", ")
        f.editeur = (champs["publisher"]?.first ?? "").replacingOccurrences(of: #"\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression)
        f.annee = (champs["date"]?.first ?? "").premier(#"\d{4}"#) ?? ""
        f.pages = Int((champs["format"] ?? []).joined(separator: " ").premier(#"\d+(?=\s*(p\.|pages))"#) ?? "") ?? 0
        return f
    }

    static func titreBnF(_ s: String) -> String {
        let t = s.replacingOccurrences(of: #"\s*\[[^\]]*\]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*\(\s*\)"#, with: " / ", options: .regularExpression)
            .replacingOccurrences(of: #"\s*\((Nouv|Éd|Ed|Rééd|\d+e éd)[^)]*\)"#, with: " / ", options: .regularExpression)
        return (t.components(separatedBy: " / ").first ?? t).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// « Camus, Albert (1913-1960). Auteur du texte » devient « Albert Camus ».
    static func auteurBnF(_ s: String) -> String {
        var n = s
        if let r = n.range(of: " (") { n = String(n[..<r.lowerBound]) }
        else if let r = n.range(of: ". ", options: .backwards), n[r.upperBound...].first?.isUppercase == true, n[r.upperBound...].count > 5 { n = String(n[..<r.lowerBound]) }
        let p = n.components(separatedBy: ", ")
        return p.count == 2 ? "\(p[1]) \(p[0])" : n
    }
}

final class DublinCore: NSObject, XMLParserDelegate {
    private(set) var notices: [[String: [String]]] = []
    private var champs: [String: [String]] = [:]
    private var texte = ""
    init(_ d: Data) {
        super.init()
        let p = XMLParser(data: d); p.delegate = self; p.parse()
    }
    func parser(_ parser: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) { texte = "" }
    func parser(_ parser: XMLParser, foundCharacters s: String) { texte += s }
    func parser(_ parser: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        if e.hasPrefix("dc:") { champs[String(e.dropFirst(3)), default: []].append(texte.trimmingCharacters(in: .whitespacesAndNewlines)) }
        if e.hasSuffix(":recordData") { notices.append(champs); champs = [:] }
    }
}

extension String {
    func premier(_ regex: String) -> String? { range(of: regex, options: .regularExpression).map { String(self[$0]) } }
}

// MARK: Recherche dans tous les livres

extension Catalogue {
    /// nil : aucun catalogue n'a répondu.
    static func explorer(_ texte: String) async -> [Trouvaille]? {
        async let a = explorerGoogle(texte)
        async let b = explorerOpenLibrary(texte)
        async let c = explorerBnF(texte)
        let r = await [a, b, c]
        guard r.contains(where: { $0 != nil }) else { return nil }
        var vus: [String: Int] = [:], out: [Trouvaille] = []
        for t in r.compactMap({ $0 }).joined() where !t.fiche.titre.isEmpty {
            let titre = (t.fiche.titre.components(separatedBy: " : ").first ?? t.fiche.titre).simple.filter { $0.isLetter || $0.isNumber }
            let cle = titre + "|" + t.fiche.auteur.nomDeFamille
            if let i = vus[cle] {
                // Même œuvre : on complète ce qui manque sans changer d'édition.
                if out[i].isbn.isEmpty { out[i].isbn = t.isbn }
                if out[i].fiche.images.isEmpty { out[i].fiche.images = t.fiche.images }
                if out[i].fiche.resume.isEmpty { out[i].fiche.resume = t.fiche.resume }
            } else { vus[cle] = out.count; out.append(t) }
        }
        // D'abord les livres dont le titre ou l'auteur contient tous les mots tapés, donc plutôt en français.
        let mots = texte.simple.split { !$0.isLetter && !$0.isNumber }
        func exact(_ t: Trouvaille) -> Bool { let f = "\(t.fiche.titre) \(t.fiche.auteur)".simple; return mots.allSatisfy { f.contains($0) } }
        return out.filter(exact) + out.filter { !exact($0) }
    }

    private static func url(_ base: String, _ q: [String: String]) -> String {
        var c = URLComponents(string: base)!
        c.queryItems = q.map { .init(name: $0.key, value: $0.value) }
        return c.url!.absoluteString
    }

    static func explorerGoogle(_ texte: String) async -> [Trouvaille]? {
        let (o, panne) = await json(url("https://www.googleapis.com/books/v1/volumes", ["q": texte, "maxResults": "20", "country": "FR", "printType": "books"]))
        if panne { return nil }
        return ((o as? [String: Any])?["items"] as? [[String: Any]] ?? []).compactMap { $0["volumeInfo"] as? [String: Any] }.map { v in
            let ids = (v["industryIdentifiers"] as? [[String: String]] ?? []).compactMap { $0["identifier"].flatMap(ISBN.normaliser) }
            return Trouvaille(isbn: ids.first ?? "", fiche: ficheGoogle(v))
        }
    }

    static func explorerOpenLibrary(_ texte: String) async -> [Trouvaille]? {
        let champs = "title,author_name,first_publish_year,cover_i,isbn,publisher,editions,editions.title,editions.isbn,editions.cover_i,editions.publisher,editions.publish_date"
        let (o, panne) = await json(url("https://openlibrary.org/search.json", ["q": texte, "fields": champs, "limit": "20", "lang": "fr"]))
        if panne { return nil }
        return ((o as? [String: Any])?["docs"] as? [[String: Any]] ?? []).map { v in
            let e = ((v["editions"] as? [String: Any])?["docs"] as? [[String: Any]])?.first ?? [:]
            var f = Fiche()
            f.titre = e["title"] as? String ?? v["title"] as? String ?? ""
            f.auteur = (v["author_name"] as? [String] ?? []).prefix(2).joined(separator: ", ")
            f.editeur = (e["publisher"] as? [String])?.first ?? ""
            f.annee = (v["first_publish_year"] as? Int).map(String.init) ?? ""
            if let c = e["cover_i"] as? Int ?? v["cover_i"] as? Int, c > 0 { f.images = [URL(string: "https://covers.openlibrary.org/b/id/\(c)-L.jpg")!] }
            let codes = ((e["isbn"] as? [String] ?? []) + (v["isbn"] as? [String] ?? []).filter { $0.hasPrefix("9782") }).compactMap(ISBN.normaliser)
            return Trouvaille(isbn: codes.first ?? "", fiche: f)
        }
    }

    static func explorerBnF(_ texte: String, champ: String = "bib.anywhere") async -> [Trouvaille]? {
        let mots = texte.filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "'" || $0 == "-" }
        let u = url("https://catalogue.bnf.fr/api/SRU", ["version": "1.2", "operation": "searchRetrieve", "recordSchema": "dublincore", "maximumRecords": "30",
                                                       "query": "\(champ) all \"\(mots)\" and bib.doctype any \"a\""])
        guard let (d, r) = try? await session.data(from: URL(string: u)!), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let t = DublinCore(d).notices.map { n in
            Trouvaille(isbn: (n["identifier"] ?? []).filter { $0.hasPrefix("ISBN") }.compactMap { ISBN.normaliser(String($0.dropFirst(4))) }.first ?? "", fiche: ficheBnF(n))
        }
        return t.filter { !$0.isbn.isEmpty } + t.filter { $0.isbn.isEmpty }
    }
}
