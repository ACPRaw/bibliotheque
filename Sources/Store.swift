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
}

struct Donnees: Codable {
    var livres: [Livre] = []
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
        effacer(id); effacer(id, "-tranche")
        enregistrer()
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
        let jour = Date().formatted(.iso8601.year().month().day())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Bibliotheque-\(jour).json")
        try JSONEncoder().encode(Sauvegarde(donnees: d, couvertures: images)).write(to: url, options: .atomic)
        return url
    }

    /// Ajoute les livres absents ; ne supprime rien de ce qui est déjà là.
    func importer(_ url: URL) throws -> Int {
        let acces = url.startAccessingSecurityScopedResource()
        defer { if acces { url.stopAccessingSecurityScopedResource() } }
        let s = try JSONDecoder().decode(Sauvegarde.self, from: Data(contentsOf: url))
        var ids: [UUID: UUID] = [:]
        for c in s.donnees.categories {
            if let deja = d.categories.first(where: { $0.id == c.id || $0.nom.simple == c.nom.simple }) { ids[c.id] = deja.id }
            else { d.categories.append(c); ids[c.id] = c.id }
        }
        var n = 0
        for var l in s.donnees.livres where livre(l.id) == nil && parISBN(l.isbn) == nil {
            l.categorie = l.categorie.flatMap { ids[$0] }
            for x in ["", "-tranche"] { if let data = s.couvertures[l.id.uuidString + x] { try? data.write(to: chemin(l.id, x), options: .atomic) } }
            d.livres.append(l); n += 1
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
