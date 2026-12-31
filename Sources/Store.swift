import SwiftUI

enum Statut: String, Codable, CaseIterable, Identifiable {
    case aLire, enCours, lu
    var id: String { rawValue }
    var nom: String { switch self { case .aLire: "À lire"; case .enCours: "En cours"; case .lu: "Lu" } }
}

enum Reliure: String, Codable, CaseIterable, Identifiable {
    case cuir, toile, couverture, texte
    var id: String { rawValue }
    var nom: String {
        switch self { case .cuir: "Cuir et dorures"; case .toile: "Toile"; case .couverture: "Couverture"; case .texte: "Texte seul" }
    }
}

struct Categorie: Identifiable, Codable, Hashable {
    var id = UUID()
    var nom: String
}

struct Livre: Identifiable, Codable, Hashable {
    var id = UUID()
    var isbn = ""
    var titre = ""
    var auteur = ""
    var editeur = ""
    var annee = ""
    var pages = 0
    var resume = ""
    var categorie: UUID?
    var statut = Statut.aLire
    var ajoute = Date()
    var fini: Date?
    /// nil : suit le réglage général.
    var reliure: Reliure?
    /// Couleur choisie (rang dans la palette) ; nil : tirée de la couverture.
    var teinte: Int?
    /// Couleur tirée de la couverture : rouge, vert, bleu.
    var teinteAuto: [Double]?
    /// Largeur / hauteur de la photo de la vraie tranche, si elle existe.
    var tranche: Double?
    var notes: String?
    /// De 1 à 10.
    var evaluation: Int?

    enum CodingKeys: String, CodingKey {
        case id, isbn, titre, auteur, editeur, annee, pages, resume, categorie, statut, ajoute, fini, reliure, teinte, teinteAuto, tranche, notes, evaluation
    }
}

/// Un livre à sa place sur une planche photographiée.
struct Place: Identifiable, Codable, Hashable {
    var id = UUID()
    var livre: UUID?
    var texte = ""
    /// x, y, largeur, hauteur, en proportion de la photo.
    var cadre: [Double]
    /// Inclinaison : déplacement horizontal du haut vers le bas, pour toute la hauteur de la photo.
    var pente: Double?
    var rect: CGRect { cadre.count == 4 ? CGRect(x: cadre[0], y: cadre[1], width: cadre[2], height: cadre[3]) : .zero }
}

struct Planche: Identifiable, Codable, Hashable {
    var id = UUID()
    var nom: String
    var photo: UUID
    var zone: [Double]
    var places: [Place]
}

struct Donnees: Codable {
    var livres: [Livre] = []
    var planches: [Planche]?
    var categories: [Categorie] = ["Romans", "Policier", "SF et fantasy", "BD et mangas", "Jeunesse", "Histoire", "Cuisine", "Pratique"].map { Categorie(nom: $0) }
}

struct Sauvegarde: Codable {
    var donnees: Donnees
    var couvertures: [String: Data]
}

@MainActor
final class Store: ObservableObject {
    @Published private(set) var d = Donnees()
    @Published var erreur: String?
    @Published var onglet = 0
    /// Livre à faire clignoter sur la vraie étagère.
    @Published var localiser: UUID?
    private let cache = NSCache<NSString, UIImage>()
    private let dossier = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var fichier: URL { dossier.appendingPathComponent("bibliotheque.json") }
    private var couvertures: URL { dossier.appendingPathComponent("couvertures", isDirectory: true) }

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-vide") || args.contains("-demo") {
            try? FileManager.default.removeItem(at: fichier)
            try? FileManager.default.removeItem(at: couvertures)
        }
        try? FileManager.default.createDirectory(at: couvertures, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: fichier) {
            if let lu = try? JSONDecoder().decode(Donnees.self, from: data) {
                d = lu
            } else {
                // Fichier illisible : on le garde de côté plutôt que de l'écraser.
                try? FileManager.default.moveItem(at: fichier, to: dossier.appendingPathComponent("illisible-\(Int(Date().timeIntervalSince1970)).json"))
                erreur = "Le fichier de la bibliothèque est illisible. Il a été mis de côté, tu peux restaurer une sauvegarde dans les réglages."
            }
        }
        if args.contains("-demo") { d.livres = Demo.livres(d.categories) }
        if args.contains("-tranches") { for l in d.livres.prefix(6) { poserTranche(l.id, Demo.tranche(l)) } }
    }

    private func enregistrer() {
        do { try JSONEncoder().encode(d).write(to: fichier, options: .atomic) }
        catch { erreur = "Enregistrement impossible : \(error.localizedDescription)" }
    }

    // MARK: Livres

    func livre(_ id: UUID) -> Livre? { d.livres.first { $0.id == id } }
    func parISBN(_ isbn: String) -> Livre? { isbn.isEmpty ? nil : d.livres.first { $0.isbn == isbn } }
    var enCours: [Livre] { d.livres.filter { $0.statut == .enCours }.sorted { $0.ajoute > $1.ajoute } }
    var lus: [Livre] { d.livres.filter { $0.statut == .lu }.sorted { ($0.fini ?? .distantPast) > ($1.fini ?? .distantPast) } }

    func garder(_ livre: Livre, image: UIImage? = nil, tranche: UIImage? = nil) {
        var l = livre
        if let image {
            ecrire(image, l.id)
            l.teinteAuto = image.teinteDeTranche
        }
        if let tranche { l.tranche = ecrire(tranche, l.id, "-tranche") }
        if let i = d.livres.firstIndex(where: { $0.id == l.id }) { d.livres[i] = l } else { d.livres.append(l) }
        enregistrer()
    }

    func changer(_ id: UUID, _ f: (inout Livre) -> Void) {
        guard let i = d.livres.firstIndex(where: { $0.id == id }) else { return }
        f(&d.livres[i])
        enregistrer()
    }

    func statut(_ id: UUID, _ s: Statut) {
        changer(id) { l in
            guard l.statut != s else { return }
            l.statut = s
            l.fini = s == .lu ? Date() : nil
        }
    }

    func supprimer(_ id: UUID) {
        d.livres.removeAll { $0.id == id }
        for i in planches.indices { d.planches![i].places.removeAll { $0.livre == id } }
        effacer(id); effacer(id, "-tranche")
        enregistrer()
    }

    // MARK: Vraie étagère

    var planches: [Planche] { d.planches ?? [] }

    /// « Planche 2, 5e livre »
    func emplacement(_ id: UUID) -> String? {
        for p in planches { if let i = p.places.firstIndex(where: { $0.livre == id }) { return "\(p.nom), \(i == 0 ? "1er" : "\(i + 1)e") livre" } }
        return nil
    }

    func ajouterPlanches(_ p: [Planche], photo: UIImage) {
        guard let f = p.first?.photo else { return }
        try? photo.reduite(3000).jpegData(compressionQuality: 0.75)?.write(to: chemin(f, "-planche"), options: .atomic)
        // Un livre n'est qu'à un seul endroit : le dernier rangement l'emporte.
        let ids = Set(p.flatMap { $0.places.compactMap(\.livre) })
        for i in planches.indices { d.planches![i].places.removeAll { $0.livre.map(ids.contains) ?? false } }
        d.planches = planches + p
        enregistrer()
    }

    func changerPlanche(_ id: UUID, _ f: (inout Planche) -> Void) {
        guard let i = planches.firstIndex(where: { $0.id == id }) else { return }
        f(&d.planches![i]); enregistrer()
    }

    func deplacerPlanche(_ id: UUID, _ pas: Int) {
        guard let i = planches.firstIndex(where: { $0.id == id }), planches.indices.contains(i + pas) else { return }
        d.planches!.swapAt(i, i + pas); enregistrer()
    }

    func supprimerPlanche(_ id: UUID) {
        guard let p = planches.first(where: { $0.id == id }) else { return }
        d.planches!.removeAll { $0.id == id }
        if !planches.contains(where: { $0.photo == p.photo }) { effacer(p.photo, "-planche") }
        enregistrer()
    }

    /// Un morceau de la photo d'une planche.
    func morceau(_ photo: UUID, _ r: CGRect) -> UIImage? {
        let cle = "\(photo)\(r)" as NSString
        if let i = cache.object(forKey: cle) { return i }
        guard let cg = image(photo, "-planche")?.cgImage else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        guard let c = cg.cropping(to: CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h).integral) else { return nil }
        let i = UIImage(cgImage: c); cache.setObject(i, forKey: cle)
        return i
    }

    /// Va chercher couverture, pages et résumé d'un livre ajouté depuis une photo.
    func completer(_ id: UUID) async {
        guard let l = livre(id), !l.isbn.isEmpty, case .trouve(let f) = await Catalogue.chercher(l.isbn), var n = livre(id) else { return }
        if n.pages == 0 { n.pages = f.pages }
        if n.resume.isEmpty { n.resume = f.resume }
        if n.editeur.isEmpty { n.editeur = f.editeur }
        garder(n, image: image(id) == nil ? f.image : nil)
    }

    // MARK: Catégories

    func nomCategorie(_ id: UUID?) -> String { d.categories.first { $0.id == id }?.nom ?? "Sans catégorie" }

    @discardableResult
    func ajouterCategorie(_ nom: String) -> UUID? {
        let n = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return nil }
        if let deja = d.categories.first(where: { $0.nom.simple == n.simple }) { return deja.id }
        let c = Categorie(nom: n)
        d.categories.append(c); enregistrer()
        return c.id
    }

    func renommer(_ id: UUID, _ nom: String) {
        let n = nom.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, let i = d.categories.firstIndex(where: { $0.id == id }) else { return }
        d.categories[i].nom = n; enregistrer()
    }

    func supprimerCategorie(_ id: UUID) {
        d.categories.removeAll { $0.id == id }
        for i in d.livres.indices where d.livres[i].categorie == id { d.livres[i].categorie = nil }
        enregistrer()
    }

    func deplacerCategories(_ de: IndexSet, _ vers: Int) {
        d.categories.move(fromOffsets: de, toOffset: vers); enregistrer()
    }

    // MARK: Couvertures

    private func chemin(_ id: UUID, _ suffixe: String = "") -> URL { couvertures.appendingPathComponent("\(id.uuidString)\(suffixe).jpg") }

    private func effacer(_ id: UUID, _ suffixe: String = "") {
        cache.removeObject(forKey: id.uuidString + suffixe as NSString)
        try? FileManager.default.removeItem(at: chemin(id, suffixe))
    }

    func tranche(_ l: Livre) -> UIImage? { l.tranche == nil ? nil : image(l.id, "-tranche") }

    func poserTranche(_ id: UUID, _ i: UIImage?) {
        guard let l = livre(id) else { return }
        if let i { garder(l, tranche: i) } else { effacer(id, "-tranche"); changer(id) { $0.tranche = nil } }
    }

    func possede(_ isbn: String, _ titre: String, _ auteur: String) -> Livre? {
        parISBN(isbn) ?? d.livres.first { $0.titre.simple == titre.simple && $0.auteur.nomDeFamille == auteur.nomDeFamille }
    }

    func image(_ id: UUID, _ suffixe: String = "") -> UIImage? {
        let cle = id.uuidString + suffixe as NSString
        if let i = cache.object(forKey: cle) { return i }
        guard let i = UIImage(contentsOfFile: chemin(id, suffixe).path) else { return nil }
        cache.setObject(i, forKey: cle)
        return i
    }

    @discardableResult
    private func ecrire(_ image: UIImage, _ id: UUID, _ suffixe: String = "") -> Double {
        let petite = image.reduite(700)
        cache.setObject(petite, forKey: id.uuidString + suffixe as NSString)
        try? petite.jpegData(compressionQuality: 0.82)?.write(to: chemin(id, suffixe), options: .atomic)
        return petite.size.width / petite.size.height
    }

    // MARK: Sauvegarde

    func exporter() throws -> URL {
        var images: [String: Data] = [:]
        for l in d.livres { for s in ["", "-tranche"] { if let data = try? Data(contentsOf: chemin(l.id, s)) { images[l.id.uuidString + s] = data } } }
        for p in planches { if let data = try? Data(contentsOf: chemin(p.photo, "-planche")) { images[p.photo.uuidString + "-planche"] = data } }
        let jour = Date().formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Bibliotheque-\(jour).json")
        try JSONEncoder().encode(Sauvegarde(donnees: d, couvertures: images)).write(to: url, options: .atomic)
        return url
    }

    /// Importe un fichier et dit en clair ce qui s'est passé.
    func importerEtDire(_ url: URL) -> String {
        do {
            let n = try importer(url)
            return n == 0 ? "Tous les livres de ce fichier étaient déjà dans ta bibliothèque." : "\(n) livre\(n > 1 ? "s ajoutés" : " ajouté") à ta bibliothèque."
        } catch let e as Import.Erreur { return e.texte }
        catch { return "Le fichier « \(url.lastPathComponent) » n'a pas pu être lu : \(error.localizedDescription)" }
    }

    /// Ajoute les livres absents ; ne supprime rien de ce qui est déjà là.
    func importer(_ url: URL) throws -> Int {
        let acces = url.startAccessingSecurityScopedResource()
        defer { if acces { url.stopAccessingSecurityScopedResource() } }
        let s = try Import.lire(Data(contentsOf: url))
        var ids: [UUID: UUID] = [:]
        for c in s.donnees.categories {
            if let deja = d.categories.first(where: { $0.id == c.id || $0.nom.simple == c.nom.simple }) { ids[c.id] = deja.id }
            else { d.categories.append(c); ids[c.id] = c.id }
        }
        var livres: [UUID: UUID] = [:]
        for l in s.donnees.livres { livres[l.id] = livre(l.id)?.id ?? possede(l.isbn, l.titre, l.auteur)?.id ?? l.id }
        var n = 0
        for var l in s.donnees.livres where livre(l.id) == nil && possede(l.isbn, l.titre, l.auteur) == nil {
            l.categorie = l.categorie.flatMap { ids[$0] }
            for x in ["", "-tranche"] { if let data = s.couvertures[l.id.uuidString + x] { try? data.write(to: chemin(l.id, x), options: .atomic) } }
            d.livres.append(l); n += 1
        }
        for var p in s.donnees.planches ?? [] where !planches.contains(where: { $0.id == p.id }) {
            guard let data = s.couvertures[p.photo.uuidString + "-planche"] else { continue }
            try? data.write(to: chemin(p.photo, "-planche"), options: .atomic)
            for i in p.places.indices { p.places[i].livre = p.places[i].livre.flatMap { livres[$0] } }
            d.planches = planches + [p]
        }
        enregistrer()
        return n
    }
}

extension String {
    var simple: String { folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")) }
}

extension UIImage {
    func reduite(_ max: CGFloat) -> UIImage {
        let k = min(1, max / Swift.max(size.width, size.height))
        let t = CGSize(width: size.width * k, height: size.height * k)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: t, format: f).image { _ in draw(in: CGRect(origin: .zero, size: t)) }
    }

    /// Couleur moyenne du bord gauche (côté dos).
    var teinteDeTranche: [Double]? {
        guard let cg = cgImage else { return nil }
        let bord = cg.cropping(to: CGRect(x: 0, y: 0, width: max(1, cg.width / 6), height: cg.height)) ?? cg
        var p = [UInt8](repeating: 0, count: 4)
        guard let c = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.interpolationQuality = .medium
        c.draw(bord, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red: CGFloat(p[0]) / 255, green: CGFloat(p[1]) / 255, blue: CGFloat(p[2]) / 255, alpha: 1).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0
        UIColor(hue: h, saturation: s, brightness: min(max(b, 0.2), 0.92), alpha: 1).getRed(&r, green: &g, blue: &bl, alpha: &a)
        return [Double(r), Double(g), Double(bl)]
    }
}

enum Demo {
    /// Une bibliothèque de deux planches, titres dans les deux sens de lecture.
    static let etagere: [[(String, String)]] = [
        [("Germinal", "Émile Zola"), ("Madame Bovary", "Gustave Flaubert"), ("La Peste", "Albert Camus"), ("Le Rouge et le Noir", "Stendhal"), ("Notre-Dame de Paris", "Victor Hugo"),
         ("L'Étranger", "Albert Camus"), ("Bel-Ami", "Guy de Maupassant"), ("Le Père Goriot", "Honoré de Balzac")],
        [("Dracula", "Bram Stoker"), ("Frankenstein", "Mary Shelley"), ("Le Grand Meaulnes", "Alain-Fournier"), ("Candide", "Voltaire"), ("Les Misérables", "Victor Hugo"),
         ("Une étude en rouge", "Arthur Conan Doyle"), ("Le Tour du monde en 80 jours", "Jules Verne")]]
    static var photoEtagere: UIImage {
        let t = CGSize(width: 2400, height: 2600), f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: t, format: f).image { c in
            UIColor(white: 0.25, alpha: 1).setFill(); c.fill(CGRect(origin: .zero, size: t))
            for (k, rang) in etagere.enumerated() {
                let bas = CGFloat(1220 + k * 1250); var x: CGFloat = 120
                UIColor(red: 0.8, green: 0.65, blue: 0.45, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: bas, width: t.width, height: 60))
                for (i, l) in rang.enumerated() {
                    let w = CGFloat(170 + (i * 37) % 90), h = CGFloat(960 + (i * 53) % 130)
                    let clair = i % 3 == 0
                    UIColor(hue: CGFloat((i * 3 + k) % 10) / 10, saturation: clair ? 0.15 : 0.7, brightness: clair ? 0.95 : 0.4, alpha: 1).setFill()
                    c.fill(CGRect(x: x, y: bas - h, width: w, height: h))
                    c.cgContext.saveGState(); c.cgContext.translateBy(x: x + w / 2, y: bas - h / 2); c.cgContext.rotate(by: i % 4 == 2 ? .pi / 2 : -.pi / 2)
                    let encre = clair ? UIColor.black : .white
                    (l.0 as NSString).draw(at: CGPoint(x: -h / 2 + 60, y: -60), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 58), .foregroundColor: encre])
                    (l.1 as NSString).draw(at: CGPoint(x: -h / 2 + 60, y: 14), withAttributes: [.font: UIFont.systemFont(ofSize: 36), .foregroundColor: encre])
                    c.cgContext.restoreGState(); x += w + 5
                }
            }
        }
    }
    /// Une fausse tranche, pour vérifier l'affichage des photos.
    static func tranche(_ l: Livre) -> UIImage {
        let t = CGSize(width: 60 + l.hasard % 50, height: 420)
        return UIGraphicsImageRenderer(size: t).image { c in
            UIColor(hue: CGFloat(l.hasard % 100) / 100, saturation: 0.5, brightness: 0.75, alpha: 1).setFill(); c.fill(CGRect(origin: .zero, size: t))
            UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 40, width: t.width, height: 90)); c.fill(CGRect(x: 0, y: 380, width: t.width, height: 8))
            c.cgContext.translateBy(x: t.width / 2 - 16, y: 370); c.cgContext.rotate(by: -.pi / 2)
            (l.titre as NSString).draw(at: .zero, withAttributes: [.font: UIFont.boldSystemFont(ofSize: 26), .foregroundColor: UIColor.black])
        }
    }
    /// Une photo de tranche prise de travers sur une table.
    static var photo: UIImage {
        let t = CGSize(width: 900, height: 1200)
        return UIGraphicsImageRenderer(size: t).image { c in
            UIColor(white: 0.86, alpha: 1).setFill(); c.fill(CGRect(origin: .zero, size: t))
            c.cgContext.translateBy(x: 450, y: 600); c.cgContext.rotate(by: 0.12)
            UIColor(red: 0.62, green: 0.1, blue: 0.16, alpha: 1).setFill(); c.fill(CGRect(x: -75, y: -450, width: 150, height: 900))
            UIColor.white.setFill(); c.fill(CGRect(x: -45, y: 330, width: 90, height: 60))
            c.cgContext.rotate(by: -.pi / 2)
            ("LE GRAND MEAULNES" as NSString).draw(at: CGPoint(x: -260, y: -32), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 54), .foregroundColor: UIColor.white])
        }
    }
    static func livres(_ c: [Categorie]) -> [Livre] {
        func cat(_ n: String) -> UUID? { c.first { $0.nom == n }?.id }
        let t: [(String, String, Int, String, Statut)] = [
            ("Les Misérables", "Victor Hugo", 900, "Romans", .enCours), ("Germinal", "Émile Zola", 540, "Romans", .lu),
            ("Madame Bovary", "Gustave Flaubert", 460, "Romans", .aLire), ("Le Rouge et le Noir", "Stendhal", 620, "Romans", .lu),
            ("Bel-Ami", "Guy de Maupassant", 400, "Romans", .aLire), ("Candide", "Voltaire", 150, "Romans", .lu),
            ("Le Père Goriot", "Honoré de Balzac", 380, "Romans", .aLire), ("Notre-Dame de Paris", "Victor Hugo", 700, "Romans", .aLire),
            ("Les Fleurs du mal", "Charles Baudelaire", 250, "Romans", .aLire), ("La Princesse de Clèves", "Madame de La Fayette", 220, "Romans", .aLire),
            ("Arsène Lupin, gentleman-cambrioleur", "Maurice Leblanc", 260, "Policier", .enCours), ("Le Mystère de la chambre jaune", "Gaston Leroux", 330, "Policier", .lu),
            ("Une étude en rouge", "Arthur Conan Doyle", 200, "Policier", .aLire), ("Le Chien des Baskerville", "Arthur Conan Doyle", 280, "Policier", .aLire),
            ("Vingt mille lieues sous les mers", "Jules Verne", 610, "SF et fantasy", .aLire), ("La Machine à explorer le temps", "H. G. Wells", 160, "SF et fantasy", .lu),
            ("Frankenstein", "Mary Shelley", 340, "SF et fantasy", .aLire), ("Dracula", "Bram Stoker", 600, "SF et fantasy", .aLire),
            ("Les Fables", "Jean de La Fontaine", 480, "Jeunesse", .aLire), ("Le Tour du monde en 80 jours", "Jules Verne", 330, "Jeunesse", .lu)]
        return t.enumerated().map { i, x in
            var l = Livre(titre: x.0, auteur: x.1, pages: x.2, categorie: cat(x.3), statut: x.4)
            l.id = UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", i * 7919 + 13))!
            if x.4 == .lu { l.fini = Calendar.current.date(byAdding: .day, value: -i * 40, to: Date()) }
            return l
        }
    }
}
