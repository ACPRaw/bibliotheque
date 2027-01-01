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
    /// Marque-page : la page en cours.
    var page: Int?
    /// Vrai : présenté par sa couverture ; faux : par la tranche ; nil : comme les autres.
    var face: Bool?
    var avancement: Double? { page.flatMap { pages > 0 ? min(1, Double($0) / Double(pages)) : nil } }

    enum CodingKeys: String, CodingKey {
        case id, isbn, titre, auteur, editeur, annee, pages, resume, categorie, statut, ajoute, fini, reliure, teinte, teinteAuto, tranche, notes, evaluation, page, face
    }
}

/// Un livre à sa place sur une étagère.
struct Place: Identifiable, Codable, Hashable {
    var id = UUID()
    var livre: UUID?
    var texte = ""
    /// x, y, largeur, hauteur, en proportion de la photo ; vide si le livre a été posé à la main.
    var cadre: [Double] = []
    /// Inclinaison : déplacement horizontal du haut vers le bas, pour toute la hauteur de la photo.
    var pente: Double?
    /// Photo d'origine, notée quand le livre a été déplacé depuis : la photo ne montre plus sa place.
    var photo: UUID?
    var rect: CGRect { cadre.count == 4 ? CGRect(x: cadre[0], y: cadre[1], width: cadre[2], height: cadre[3]) : .zero }
}

/// Une étagère d'un meuble. L'ordre du tableau va du haut vers le bas du meuble.
struct Planche: Identifiable, Codable, Hashable {
    var id = UUID()
    var nom = ""
    var photo: UUID?
    var zone: [Double] = []
    var places: [Place] = []
    var meuble: UUID?
}

/// Un meuble posé dans la pièce. Mêmes unités que les dos des livres.
struct Meuble: Identifiable, Codable, Hashable {
    var id = UUID()
    var nom: String
    var x = 0.0
    /// Hauteur du sol sous le meuble : il grandit vers le haut.
    var bas = 0.0
    var largeur = 400.0
    var couleur = Meuble.couleurs[0].1
    /// Une planche posée entre deux meubles, à une certaine hauteur du sol.
    struct Pont: Codable, Hashable { var a: UUID, b: UUID, hauteur: Double }
    var pont: Pont?
    var sol: Double { bas + (pont?.hauteur ?? 0) }

    static let couleurs: [(String, Int)] = [("Bois clair", 0xE2C9A4), ("Chêne", 0xC1935C), ("Noyer", 0x7A5236), ("Blanc", 0xF7F6F2), ("Noir", 0x2E2D2C), ("Sapin", 0x2F6B53), ("Bleu", 0x2F5573), ("Terre cuite", 0xB4583C)]
    static let etage = 206.0, planche = 12.0, cote = 12.0, haut = 12.0, socle = 12.0, marge = 6.0, joint = 2.0
    static func hauteur(_ etages: Int) -> Double { haut + Double(etages) * etage + socle }
}

/// Deux meubles accrochés : a à gauche, b à droite.
struct Lien: Codable, Hashable { var a: UUID, b: UUID }

struct Donnees: Codable {
    var liens: [Lien]?
    /// Place des meubles avant le passage en couvertures, pour la retrouver ensuite.
    var reperes: [Meuble]?
    var livres: [Livre] = []
    var planches: [Planche]?
    var meubles: [Meuble]?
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
    /// Livre à faire clignoter dans la bibliothèque.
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
        rattacher()
        if args.contains("-meubles") { Demo.meubler(self) }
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
            if s == .lu { l.page = nil }
        }
    }

    /// Pose le marque-page ; commencer un livre le met en cours.
    func marquer(_ id: UUID, page: Int, pages: Int? = nil) {
        changer(id) { l in
            if let pages, pages > 0 { l.pages = pages }
            let p = l.pages > 0 ? min(page, l.pages) : page
            l.page = p > 0 ? p : nil
            if p > 0, l.statut != .enCours { l.statut = .enCours; l.fini = nil }
        }
    }

    func supprimer(_ id: UUID) {
        d.livres.removeAll { $0.id == id }
        for i in planches.indices { d.planches![i].places.removeAll { $0.livre == id } }
        effacer(id); effacer(id, "-tranche")
        enregistrer()
    }

    // MARK: Bibliothèque : meubles et étagères

    var planches: [Planche] { d.planches ?? [] }
    var meubles: [Meuble] { d.meubles ?? [] }
    func etages(_ m: UUID) -> [Planche] { planches.filter { $0.meuble == m } }
    private var photosUtiles: Set<UUID> { Set(planches.flatMap { p in [p.photo].compactMap { $0 } + p.places.compactMap(\.photo) }) }

    /// Livres qui ne sont sur aucune étagère.
    var aRanger: [Livre] {
        let poses = Set(planches.flatMap { $0.places.compactMap(\.livre) })
        return d.livres.filter { !poses.contains($0.id) }.sorted { ($0.auteur.nomDeFamille, $0.titre.simple) < ($1.auteur.nomDeFamille, $1.titre.simple) }
    }

    /// « Meuble 1, étagère 2, 5e livre »
    func emplacement(_ id: UUID) -> String? {
        for m in meubles { for (k, p) in etages(m.id).enumerated() {
            if let i = p.places.firstIndex(where: { $0.livre == id }) { return ou(m, k, i) }
        } }
        return nil
    }
    func ou(_ m: Meuble, _ etage: Int, _ i: Int) -> String {
        if m.pont != nil, etages(m.id).count == 1 { return "\(m.nom), \(i == 0 ? "1er" : "\(i + 1)e") livre" }
        return         (meubles.count > 1 ? "\(m.nom), étagère " : "Étagère ") + "\(etage + 1), \(i == 0 ? "1er" : "\(i + 1)e") livre"
    }

    private static var faces: Bool { UserDefaults.standard.bool(forKey: "parCouverture") }
    private static var vraies: Bool { UserDefaults.standard.object(forKey: "vraiesTranches") as? Bool ?? true }
    func largeur(_ p: Place, _ livres: [UUID: Livre]) -> Double { p.livre.flatMap { livres[$0] }.map { Double($0.largeur(Self.vraies, Self.faces)) } ?? 34 }
    var parId: [UUID: Livre] { Dictionary(d.livres.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
    /// Largeur occupée par l'étagère la plus remplie, montants compris.
    func besoin(_ m: UUID, _ livres: [UUID: Livre]) -> Double {
        (etages(m).map { p in p.places.reduce(0) { $0 + largeur($1, livres) + Meuble.joint } }.max() ?? 0) + 2 * (Meuble.cote + Meuble.marge)
    }
    /// Un meuble n'est jamais plus étroit que ses livres.
    func cadre(_ m: Meuble, _ livres: [UUID: Livre]? = nil) -> CGRect {
        let h = Meuble.hauteur(etages(m.id).count), l = max(m.largeur, besoin(m.id, livres ?? parId))
        return CGRect(x: m.x, y: m.bas - h, width: l, height: h)
    }

    /// Les étagères d'avant la 4.0 n'avaient pas de meuble.
    private func rattacher() {
        let seules = planches.filter { p in !meubles.contains { $0.id == p.meuble } }
        guard !seules.isEmpty else { return }
        let m = nouveau(seules.count)
        for i in planches.indices where seules.contains(where: { $0.id == planches[i].id }) { d.planches![i].meuble = m.id }
        d.meubles = meubles + [m]; enregistrer()
    }

    /// Un meuble placé là où la vue d'ensemble reste la plus grande possible.
    private func nouveau(_ etages: Int, _ largeur: Double = 400, ecran: CGSize = CGSize(width: 390, height: 520)) -> Meuble {
        var n = meubles.count + 1
        while meubles.contains(where: { $0.nom == "Meuble \(n)" }) { n += 1 }
        while n > 1, !meubles.contains(where: { $0.nom == "Meuble \(n - 1)" }) { n -= 1 }
        var m = Meuble(nom: "Meuble \(n)", largeur: largeur)
        guard !meubles.isEmpty else { return m }
        let l = parId, tout = meubles.map { cadre($0, l) }.reduce(CGRect.null) { $0.union($1) }, h = Meuble.hauteur(etages)
        let choix = [CGRect(x: tout.maxX + 24, y: tout.maxY - h, width: largeur, height: h), CGRect(x: tout.minX, y: tout.maxY + 40, width: largeur, height: h)]
        func taille(_ r: CGRect) -> Double { let u = tout.union(r); return min(ecran.width / u.width, ecran.height / u.height) }
        let r = taille(choix[0]) >= taille(choix[1]) ? choix[0] : choix[1]
        m.x = r.minX; m.bas = r.maxY
        return m
    }

    @discardableResult
    func ajouterMeuble(etages: Int = 3, ecran: CGSize) -> UUID {
        let m = nouveau(etages, ecran: ecran)
        d.meubles = meubles + [m]
        d.planches = planches + (0..<etages).map { _ in Planche(meuble: m.id) }
        enregistrer(); return m.id
    }

    func changerMeuble(_ id: UUID, _ f: (inout Meuble) -> Void) {
        guard let i = meubles.firstIndex(where: { $0.id == id }) else { return }
        f(&d.meubles![i]); pousser(id); enregistrer()
    }

    // MARK: Meubles reliés

    var liens: [Lien] { d.liens ?? [] }

    /// Les voisinages imposés, de gauche à droite : meubles accrochés et planches entre deux meubles.
    private var joints: [(UUID, UUID)] { liens.map { ($0.a, $0.b) } + meubles.flatMap { m in m.pont.map { [($0.a, m.id), (m.id, $0.b)] } ?? [] } }

    /// Tous les meubles solidaires de celui-ci.
    func ensemble(_ id: UUID) -> Set<UUID> {
        let j = joints; var vus: Set<UUID> = [id], file = [id]
        while let x = file.popLast() { for (a, b) in j { for (p, q) in [(a, b), (b, a)] where p == x && vus.insert(q).inserted { file.append(q) } } }
        return vus
    }
    func accroches(_ a: UUID, _ b: UUID) -> Bool { liens.contains { ($0.a == a && $0.b == b) || ($0.a == b && $0.b == a) } }
    func pont(_ a: UUID, _ b: UUID) -> Meuble? { meubles.first { m in m.pont.map { ($0.a == a && $0.b == b) || ($0.a == b && $0.b == a) } ?? false } }

    /// Replace les meubles solidaires bord à bord, sans bouger celui qui sert d'ancre.
    func assembler(_ t: [Meuble], ancre: UUID, _ l: [UUID: Livre]) -> [Meuble] {
        var t = t, vus: Set<UUID> = [ancre], file = [ancre]; let j = joints
        guard !j.isEmpty else { return t }
        let rang = Dictionary(t.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        while let x = file.popLast(), let i = rang[x] {
            let c = cadre(t[i], l)
            for (a, b) in j {
                let autre = a == x ? b : b == x ? a : nil
                guard let autre, let k = rang[autre], vus.insert(autre).inserted else { continue }
                t[k].x = a == x ? c.maxX : c.minX - cadre(t[k], l).width
                t[k].bas = t[i].sol - (t[k].pont?.hauteur ?? 0)
                file.append(autre)
            }
        }
        return t
    }

    /// Accroche deux meubles bord à bord, ou pose une planche entre eux. L'autre meuble vient se placer tout seul.
    @discardableResult
    func relier(_ x: UUID, _ y: UUID, planche: Bool) -> UUID? {
        let l = parId; var a = x, b = y
        if let k = liens.first(where: { ($0.a == x && $0.b == y) || ($0.a == y && $0.b == x) }) {
            (a, b) = (k.a, k.b); d.liens = liens.filter { $0 != k }
        } else {
            let g = ensemble(x), h = ensemble(y); guard !g.contains(y) else { return nil }
            func bouts(_ e: Set<UUID>) -> [Meuble] { meubles.filter { e.contains($0.id) && $0.pont == nil }.sorted { $0.x < $1.x } }
            let p = bouts(g), q = bouts(h); guard !p.isEmpty, !q.isEmpty else { return nil }
            func milieu(_ m: [Meuble]) -> Double { m.map { cadre($0, l) }.reduce(CGRect.null) { $0.union($1) }.midX }
            (a, b) = milieu(p) <= milieu(q) ? (p.last!.id, q.first!.id) : (q.last!.id, p.first!.id)
        }
        var cree: UUID?
        if planche {
            var n = 1; while meubles.contains(where: { $0.nom == "Planche \(n)" }) { n += 1 }
            let k = max(1, min(etages(a).count, etages(b).count) / 2)
            var m = Meuble(nom: "Planche \(n)", largeur: 260)
            m.couleur = meubles.first { $0.id == x }?.couleur ?? m.couleur
            m.pont = .init(a: a, b: b, hauteur: Double(min(etages(a).count, etages(b).count) > 1 ? k : 0) * Meuble.etage)
            d.meubles = meubles + [m]; d.planches = planches + [Planche(meuble: m.id)]; cree = m.id
        } else { d.liens = liens + [Lien(a: a, b: b)] }
        pousser(x); enregistrer()
        return cree
    }

    func decrocher(_ x: UUID, _ y: UUID) {
        d.liens = liens.filter { !(($0.a == x && $0.b == y) || ($0.a == y && $0.b == x)) }
        // Un petit jour montre que les meubles sont séparés.
        let e = ensemble(x)
        if let a = meubles.first(where: { $0.id == x }), let b = meubles.first(where: { $0.id == y }), !e.contains(y) {
            let dx = a.x < b.x ? 14.0 : -14.0, f = ensemble(y)
            for i in meubles.indices where f.contains(meubles[i].id) { d.meubles![i].x += dx }
        }
        pousser(x); enregistrer()
    }

    /// L'encombrement de chaque ensemble de meubles.
    private func bloc(_ ids: Set<UUID>, _ l: [UUID: Livre]) -> CGRect { meubles.filter { ids.contains($0.id) }.map { cadre($0, l) }.reduce(CGRect.null) { $0.union($1) } }
    private func autres(_ e: Set<UUID>) -> [Set<UUID>] {
        var out: [Set<UUID>] = [], vus = e
        for m in meubles where !vus.contains(m.id) { let g = ensemble(m.id); vus.formUnion(g); out.append(g) }
        return out
    }
    private func decaler(_ e: Set<UUID>, _ dx: Double, _ dy: Double) { for i in meubles.indices where e.contains(meubles[i].id) { d.meubles![i].x += dx; d.meubles![i].bas += dy } }

    /// Pose un meuble déplacé, avec ceux qui lui sont reliés : aligné sur ses voisins s'il en est tout près, et jamais par-dessus.
    func deposer(_ id: UUID, x: Double, bas: Double) {
        guard let m = meubles.first(where: { $0.id == id }) else { return }
        let l = parId, e = ensemble(id)
        d.meubles = assembler(meubles, ancre: id, l)
        decaler(e, x - m.x, bas - m.bas)
        let depart = bloc(e, l); var c = depart
        let obstacles = autres(e).map { bloc($0, l) }
        for a in obstacles {
            if abs(c.maxY - a.maxY) < 26 { c.origin.y = a.maxY - c.height }
            if abs(c.minX - a.maxX) < 30 { c.origin.x = a.maxX + 4 } else if abs(c.maxX - a.minX) < 30 { c.origin.x = a.minX - 4 - c.width } else if abs(c.minX - a.minX) < 20 { c.origin.x = a.minX }
        }
        func libre(_ r: CGRect) -> Bool { !obstacles.contains { $0.insetBy(dx: 1, dy: 1).intersects(r) } }
        if !libre(c) {
            let essais = obstacles.flatMap { a in [CGPoint(x: a.maxX + 4, y: c.minY), CGPoint(x: a.minX - 4 - c.width, y: c.minY), CGPoint(x: a.maxX + 4, y: a.maxY - c.height), CGPoint(x: a.minX - 4 - c.width, y: a.maxY - c.height),
                                                   CGPoint(x: c.minX, y: a.maxY + 30), CGPoint(x: c.minX, y: a.minY - 30 - c.height)] }
            if let p = essais.filter({ libre(CGRect(origin: $0, size: c.size)) }).min(by: { hypot($0.x - c.minX, $0.y - c.minY) < hypot($1.x - c.minX, $1.y - c.minY) }) { c.origin = p }
        }
        decaler(e, c.minX - depart.minX, c.minY - depart.minY)
        pousser(id); enregistrer()
    }

    /// Remet les meubles reliés bord à bord, puis écarte les autres s'ils gênent.
    private func pousser(_ id: UUID) {
        let l = parId, fixe = ensemble(id); var file = [fixe], tours = 0
        d.meubles = assembler(meubles, ancre: id, l)
        while let e = file.popLast(), tours < 200 {
            tours += 1
            let c = bloc(e, l)
            for g in autres(e) where g != fixe {
                let o = bloc(g, l), q = c.intersection(o)
                guard !q.isNull, q.width > 1, q.height > 1 else { continue }
                if q.width <= q.height { decaler(g, o.midX >= c.midX ? c.maxX + 4 - o.minX : c.minX - 4 - o.maxX, 0) }
                else { decaler(g, 0, o.midY <= c.midY ? c.minY - 30 - o.maxY : c.maxY + 30 - o.minY) }
                file.append(g)
            }
        }
    }

    func ajouterEtage(_ m: UUID, enHaut: Bool = true) {
        let p = Planche(meuble: m), i = planches.firstIndex { $0.meuble == m }
        var t = planches; t.insert(p, at: enHaut ? i ?? t.count : (planches.lastIndex { $0.meuble == m }.map { $0 + 1 }) ?? t.count)
        d.planches = t; pousser(m); enregistrer()
    }

    /// Enlève l'étagère du haut si elle est vide.
    @discardableResult
    func retirerEtage(_ m: UUID) -> Bool {
        let e = etages(m); guard e.count > 1, let p = e.first, p.places.isEmpty else { return false }
        supprimerPlanche(p.id); return true
    }

    func supprimerMeuble(_ id: UUID) {
        d.planches = planches.filter { $0.meuble != id }
        // Une planche ne tient pas sans ses deux meubles.
        let ponts = Set(meubles.filter { $0.pont?.a == id || $0.pont?.b == id }.map(\.id))
        d.planches = planches.filter { !($0.meuble.map(ponts.contains) ?? false) }
        d.meubles = meubles.filter { $0.id != id && !ponts.contains($0.id) }
        d.liens = liens.filter { $0.a != id && $0.b != id }
        menage(); enregistrer()
    }

    func supprimerPlanche(_ id: UUID) {
        d.planches = planches.filter { $0.id != id }
        menage(); enregistrer()
    }

    /// Efface les photos d'étagères qui ne servent plus.
    private func menage() {
        let utiles = photosUtiles
        for f in (try? FileManager.default.contentsOfDirectory(atPath: couvertures.path)) ?? [] where f.hasSuffix("-planche.jpg") {
            if let u = UUID(uuidString: String(f.prefix(36))), !utiles.contains(u) { effacer(u, "-planche") }
        }
    }

    /// Met un livre (déjà posé ou non) à une place précise.
    func poser(_ livre: UUID?, place: Place?, sur planche: UUID, _ rang: Int) {
        var p = place ?? Place(livre: livre), t = planches, rang = rang
        for i in t.indices {
            guard let k = t[i].places.firstIndex(where: { $0.id == p.id || ($0.livre != nil && $0.livre == p.livre) }) else { continue }
            p = t[i].places.remove(at: k)
            if p.photo == nil, !p.cadre.isEmpty { p.photo = t[i].photo }
            if t[i].id == planche, k < rang { rang -= 1 }
        }
        guard let i = t.firstIndex(where: { $0.id == planche }) else { return }
        t[i].places.insert(p, at: min(max(rang, 0), t[i].places.count))
        d.planches = t
        if let m = t[i].meuble { pousser(m) }
        enregistrer()
    }

    /// Les couvertures prennent plus de place que les tranches : les meubles s'écartent, puis reviennent.
    func presenter(parCouverture: Bool) {
        guard parCouverture != Self.faces else { return }
        if parCouverture { d.reperes = meubles }
        UserDefaults.standard.set(parCouverture, forKey: "parCouverture")
        if !parCouverture {
            for r in d.reperes ?? [] { if let i = meubles.firstIndex(where: { $0.id == r.id }) { d.meubles![i].x = r.x; d.meubles![i].bas = r.bas } }
            d.reperes = nil
        }
        for m in meubles { pousser(m.id) }
        enregistrer()
    }

    /// Remet tous les livres d'un meuble dans l'ordre, en remplissant les étagères une à une.
    func trier(_ m: UUID, _ tri: Tri) {
        guard let meuble = meubles.first(where: { $0.id == m }) else { return }
        let l = parId; var t = planches; let miennes = t.indices.filter { t[$0].meuble == m }; guard !miennes.isEmpty else { return }
        let place = cadre(meuble, l).width - 2 * (Meuble.cote + Meuble.marge)
        var places: [Place] = []
        for i in miennes {
            places += t[i].places.map { p in var p = p; if p.photo == nil, !p.cadre.isEmpty { p.photo = t[i].photo }; return p }
            t[i].places = []
        }
        // Les livres non reconnus vont à la fin.
        let connus = places.filter { $0.livre.flatMap { l[$0] } != nil }.sorted { tri.avant(l[$0.livre!]!, l[$1.livre!]!) }
        var k = 0, x = 0.0
        for p in connus + places.filter({ $0.livre.flatMap { l[$0] } == nil }) {
            let w = largeur(p, l) + Meuble.joint
            if x + w > place, x > 0, k < miennes.count - 1 { k += 1; x = 0 }
            t[miennes[k]].places.append(p); x += w
        }
        d.planches = t; pousser(m); enregistrer()
    }

    /// Range plusieurs livres à la suite, étagère par étagère ; le meuble gagne des étagères s'il est plein.
    func remplir(_ m: UUID, _ ids: [UUID]) {
        guard let meuble = meubles.first(where: { $0.id == m }) else { return }
        let l = parId, place = cadre(meuble, l).width - 2 * (Meuble.cote + Meuble.marge)
        var t = planches
        for i in t.indices { t[i].places.removeAll { $0.livre.map(ids.contains) ?? false } }
        for id in ids {
            let p = Place(livre: id), w = largeur(p, l)
            func reste(_ i: Int) -> Double { place - t[i].places.reduce(0) { $0 + largeur($1, l) + Meuble.joint } }
            if let i = t.indices.first(where: { t[$0].meuble == m && reste($0) >= w }) { t[i].places.append(p) }
            else { t.insert(Planche(places: [p], meuble: m), at: (t.lastIndex { $0.meuble == m }.map { $0 + 1 }) ?? t.count) }
        }
        d.planches = t; pousser(m); enregistrer()
    }

    /// Range les étagères lues sur une photo, dans un meuble donné ou dans un nouveau.
    @discardableResult
    func ajouterPlanches(_ p: [Planche], photo: UIImage, dans cible: UUID?) -> UUID? {
        guard let f = p.first?.photo else { return nil }
        try? photo.reduite(3000).jpegData(compressionQuality: 0.75)?.write(to: chemin(f, "-planche"), options: .atomic)
        // Un livre n'est qu'à un seul endroit : le dernier rangement l'emporte.
        let ids = Set(p.flatMap { $0.places.compactMap(\.livre) }); var t = planches
        for i in t.indices { t[i].places.removeAll { $0.livre.map(ids.contains) ?? false } }
        let m: UUID
        if let cible, meubles.contains(where: { $0.id == cible }) { m = cible } else {
            let l = parId, w = p.map { q in q.places.reduce(0) { $0 + largeur($1, l) + Meuble.joint } }.max() ?? 0
            let n = nouveau(p.count, max(240, w + 2 * (Meuble.cote + Meuble.marge) + 10)); d.meubles = meubles + [n]; m = n.id
        }
        for var q in p {
            q.meuble = m
            // Les étagères vides du meuble sont remplies d'abord.
            if let i = t.firstIndex(where: { $0.meuble == m && $0.places.isEmpty }) { q.id = t[i].id; t[i] = q }
            else { t.insert(q, at: (t.lastIndex { $0.meuble == m }.map { $0 + 1 }) ?? t.count) }
        }
        d.planches = t; pousser(m); enregistrer()
        return m
    }

    func changerPlanche(_ id: UUID, _ f: (inout Planche) -> Void) {
        guard let i = planches.firstIndex(where: { $0.id == id }) else { return }
        f(&d.planches![i]); if let m = planches[i].meuble { pousser(m) }; enregistrer()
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

    func poserCouverture(_ id: UUID, _ i: UIImage?) {
        guard let l = livre(id) else { return }
        if let i { garder(l, image: i) } else { effacer(id); changer(id) { $0.teinteAuto = nil } }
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
        for f in photosUtiles { if let data = try? Data(contentsOf: chemin(f, "-planche")) { images[f.uuidString + "-planche"] = data } }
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
            for f in Set([p.photo].compactMap { $0 } + p.places.compactMap(\.photo)) {
                if let data = s.couvertures[f.uuidString + "-planche"] { try? data.write(to: chemin(f, "-planche"), options: .atomic) }
            }
            for i in p.places.indices { p.places[i].livre = p.places[i].livre.flatMap { livres[$0] } }
            // Un livre déjà rangé ici garde sa place.
            let poses = Set(planches.flatMap { $0.places.compactMap(\.livre) })
            p.places.removeAll { $0.livre.map(poses.contains) ?? $0.cadre.isEmpty }
            d.planches = planches + [p]
        }
        let venus = (s.donnees.meubles ?? []).filter { m in !meubles.contains { $0.id == m.id } }
        d.meubles = meubles + venus
        d.liens = liens + (s.donnees.liens ?? []).filter { k in !liens.contains(k) && venus.contains { $0.id == k.a || $0.id == k.b } && meubles.contains { $0.id == k.a } && meubles.contains { $0.id == k.b } }
        for i in meubles.indices { if let p = meubles[i].pont, ![p.a, p.b].allSatisfy({ x in meubles.contains { $0.id == x } }) { d.meubles![i].pont = nil } }
        for m in venus { if let x = meubles.first(where: { $0.id == m.id }) { deposer(x.id, x: x.x, bas: x.bas) } }
        rattacher()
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
    /// Deux meubles déjà garnis.
    @MainActor static func meubler(_ s: Store) {
        let l = s.d.livres.map(\.id), e = CGSize(width: 390, height: 520)
        let a = s.ajouterMeuble(etages: 2, ecran: e); s.remplir(a, Array(l.prefix(12)))
        let b = s.ajouterMeuble(etages: 3, ecran: e); s.changerMeuble(b) { $0.couleur = Meuble.couleurs[2].1; $0.largeur = 260 }; s.remplir(b, Array(l[12..<17]))
        if ProcessInfo.processInfo.arguments.contains("-relies"), let p = s.relier(a, b, planche: true) { s.remplir(p, Array(l[17..<20])) }
    }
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
    /// Une photo de couverture prise de travers.
    static var photoCouverture: UIImage {
        let t = CGSize(width: 1200, height: 1600), f = UIGraphicsImageRendererFormat(); f.scale = 1
        return UIGraphicsImageRenderer(size: t, format: f).image { c in
            UIColor(white: 0.84, alpha: 1).setFill(); c.fill(CGRect(origin: .zero, size: t))
            c.cgContext.translateBy(x: 600, y: 800); c.cgContext.rotate(by: -0.09)
            UIColor(red: 0.12, green: 0.25, blue: 0.5, alpha: 1).setFill(); c.fill(CGRect(x: -400, y: -600, width: 800, height: 1200))
            UIColor(red: 0.95, green: 0.75, blue: 0.3, alpha: 1).setFill(); c.cgContext.fillEllipse(in: CGRect(x: -180, y: 20, width: 360, height: 360))
            ("LE GRAND\nMEAULNES" as NSString).draw(at: CGPoint(x: -320, y: -500), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 110), .foregroundColor: UIColor.white])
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
