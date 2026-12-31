import UIKit
import Vision

/// Lit les tranches d'une photo de bibliothèque : texte, limites des livres, planches. Tout se passe sur l'appareil.
enum LecteurEtagere {
    struct Ligne { var texte: String; var confiance: Float; var cadre: CGRect }
    struct Tranche { var cadre: CGRect; var lignes: [String] }
    struct Rang { var zone: CGRect; var tranches: [Tranche] }

    static func analyser(_ image: UIImage, avance: @escaping (Double) -> Void = { _ in }) -> [Rang] {
        guard let cg = image.cgImage else { return [] }
        let lignes = lire(cg, avance)
        guard !lignes.isEmpty, let c = Contours(cg) else { return [] }
        return rangs(lignes, c).map { zone, dedans in
            let premier = decouper(zone, dedans, c)
            // Un livre sans texte entre deux autres : on le relit de près.
            let trous = trous(premier)
            var plus: [Ligne] = []
            for t in trous {
                let m = t.insetBy(dx: -0.08 * t.width, dy: 0).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                guard let b = cg.cropping(to: CGRect(x: m.minX * Double(cg.width), y: m.minY * Double(cg.height), width: m.width * Double(cg.width), height: m.height * Double(cg.height)).integral) else { continue }
                plus += lire(b) { _ in }.map { l in
                    var l = l
                    l.cadre = CGRect(x: m.minX + l.cadre.minX * m.width, y: m.minY + l.cadre.minY * m.height, width: l.cadre.width * m.width, height: l.cadre.height * m.height)
                    return l
                }.filter { t.contains(CGPoint(x: $0.cadre.midX, y: $0.cadre.midY)) }
            }
            var rang = plus.isEmpty ? premier : decouper(zone, dedans + plus, c)
            // Toujours illisible : on garde sa place, à compléter à la main.
            rang.tranches += self.trous(rang).map { Tranche(cadre: $0, lignes: []) }
            rang.tranches.sort { $0.cadre.minX < $1.cadre.minX }
            return rang
        }.filter { !$0.tranches.isEmpty }
    }

    /// Espaces vides entre deux livres, de la taille d'un livre.
    static func trous(_ r: Rang) -> [CGRect] {
        guard r.tranches.count > 1 else { return [] }
        let l = r.tranches.map(\.cadre.width).sorted(), normal = l[l.count / 2]
        return zip(r.tranches, r.tranches.dropFirst()).compactMap { a, b in
            let w = b.cadre.minX - a.cadre.maxX
            return w > 0.5 * normal ? CGRect(x: a.cadre.maxX, y: r.zone.minY, width: w, height: r.zone.height) : nil
        }
    }

    // MARK: Texte, lu dans les trois sens

    static func lire(_ cg: CGImage, _ avance: (Double) -> Void) -> [Ligne] {
        // Des bandes verticales qui se recouvrent : les petits titres restent assez grands pour être lus.
        let n = max(1, Int((Double(cg.width) / 1300).rounded(.up))), pas = 1 / Double(n), marge = n == 1 ? 0 : 0.12 * pas
        var tout: [Ligne] = [], fait = 0.0
        for k in 0..<n {
            let x0 = max(0, Double(k) * pas - marge), x1 = min(1, Double(k + 1) * pas + marge)
            guard let b = cg.cropping(to: CGRect(x: x0 * Double(cg.width), y: 0, width: (x1 - x0) * Double(cg.width), height: Double(cg.height)).integral) else { continue }
            for sens in [CGImagePropertyOrientation.right, .left, .up] {
                let r = VNRecognizeTextRequest()
                r.recognitionLevel = .accurate; r.recognitionLanguages = ["fr-FR", "en-US"]; r.usesLanguageCorrection = true; r.minimumTextHeight = 0.008
                try? VNImageRequestHandler(cgImage: b, orientation: sens).perform([r])
                for o in r.results ?? [] {
                    guard let t = o.topCandidates(1).first, t.string.filter(\.isLetter).count >= 2 || t.string.count >= 3, t.confidence >= 0.3 else { continue }
                    let q = o.boundingBox, y = 1 - q.maxY
                    let lt = sens == .up ? CGFloat(b.width) : CGFloat(b.height), ht = sens == .up ? CGFloat(b.height) : CGFloat(b.width)
                    guard q.width * lt > q.height * ht else { continue }
                    var c: CGRect = switch sens {
                    case .right: CGRect(x: y, y: 1 - q.maxX, width: q.height, height: q.width)
                    case .left: CGRect(x: 1 - y - q.height, y: q.minX, width: q.height, height: q.width)
                    default: CGRect(x: q.minX, y: y, width: q.width, height: q.height)
                    }
                    c.origin.x = x0 + c.minX * (x1 - x0); c.size.width *= x1 - x0
                    tout.append(Ligne(texte: t.string, confiance: t.confidence, cadre: c))
                }
                fait += 1; avance(fait / Double(n * 3))
            }
        }
        // Même endroit lu plusieurs fois : on garde la meilleure lecture.
        func poids(_ l: Ligne) -> Float { l.confiance * l.confiance * Float(min(l.texte.count, 40)) }
        var bons: [Ligne] = []
        for l in tout.sorted(by: { poids($0) > poids($1) }) {
            let a = l.cadre.width * l.cadre.height
            if !bons.contains(where: { let i = $0.cadre.intersection(l.cadre); return !i.isNull && i.width * i.height > 0.35 * min(a, $0.cadre.width * $0.cadre.height) }) { bons.append(l) }
        }
        return bons
    }

    // MARK: Contours

    final class Contours {
        let l: Int, h: Int
        private var dx: [UInt8], dy: [UInt8]
        init?(_ cg: CGImage) {
            l = min(1600, cg.width); h = max(2, cg.height * l / cg.width)
            var g = [UInt8](repeating: 0, count: l * h)
            guard let c = CGContext(data: &g, width: l, height: h, bitsPerComponent: 8, bytesPerRow: l, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
            c.interpolationQuality = .high; c.draw(cg, in: CGRect(x: 0, y: 0, width: l, height: h))
            dx = [UInt8](repeating: 0, count: l * h); dy = dx
            let l = l, h = h
            g.withUnsafeBufferPointer { g in
                dx.withUnsafeMutableBufferPointer { dx in dy.withUnsafeMutableBufferPointer { dy in
                    for y in 1..<(h - 1) { for x in 1..<(l - 1) {
                        let i = y * l + x
                        dx[i] = abs(Int(g[i + 1]) - Int(g[i - 1])) > 16 ? 1 : 0
                        dy[i] = abs(Int(g[i + l]) - Int(g[i - l])) > 16 ? 1 : 0
                    } }
                } }
            }
        }
        /// Pour chaque colonne : part de la hauteur occupée par un bord vertical.
        func verticaux(_ y0: Double, _ y1: Double) -> [Double] {
            let a = max(1, Int(y0 * Double(h))), b = min(h - 1, Int(y1 * Double(h))); guard b > a else { return Array(repeating: 0, count: l) }
            var s = [Double](repeating: 0, count: l)
            dx.withUnsafeBufferPointer { d in
                for x in 2..<(l - 2) {
                    var n = 0
                    for y in a..<b { let i = y * l + x; if d[i] | d[i - 1] | d[i + 1] | d[i - 2] | d[i + 2] == 1 { n += 1 } }
                    s[x] = Double(n) / Double(b - a)
                }
            }
            return s
        }
        /// Plus grand trait horizontal entre deux hauteurs : part de la largeur.
        func trait(_ y0: Double, _ y1: Double) -> Double {
            let a = max(3, Int(y0 * Double(h))), b = min(h - 4, Int(y1 * Double(h))); guard b > a else { return 0 }
            let e = max(2, h / 200)
            var m = 0
            for y in stride(from: a, to: b, by: 2) {
                var n = 0
                for x in stride(from: 0, to: l, by: 2) {
                    for k in max(0, y - e)...min(h - 1, y + e) where dy[k * l + x] == 1 { n += 1; break }
                }
                m = max(m, n)
            }
            return Double(m) / Double(l / 2)
        }
    }

    // MARK: Planches

    static func rangs(_ lignes: [Ligne], _ c: Contours) -> [(CGRect, [Ligne])] {
        let n = 300
        var couvert = [Double](repeating: 0, count: n)
        for l in lignes { for i in max(0, Int(l.cadre.minY * Double(n)))...min(n - 1, max(0, Int(l.cadre.maxY * Double(n)))) { couvert[i] += 1 } }
        let seuil = max(0.5, (couvert.max() ?? 0) * 0.12)
        var blocs: [(Double, Double)] = [], debut: Int?
        for i in 0...n {
            if i < n, couvert[i] > seuil { debut = debut ?? i } else if let d = debut { blocs.append((Double(d) / Double(n), Double(i) / Double(n))); debut = nil }
        }
        // Deux blocs ne sont deux planches que si un trait horizontal (la planche) les sépare.
        var fusion: [(Double, Double)] = []
        for b in blocs {
            if let p = fusion.last, c.trait(p.1, b.0) < 0.55 || b.1 - b.0 < 0.05 || p.1 - p.0 < 0.05 { fusion[fusion.count - 1] = (p.0, b.1) } else { fusion.append(b) }
        }
        return fusion.enumerated().compactMap { i, b in
            let marge = (b.1 - b.0) * 0.3
            let haut = max(i == 0 ? 0 : (fusion[i - 1].1 + b.0) / 2, b.0 - marge), bas = min(i == fusion.count - 1 ? 1 : (b.1 + fusion[i + 1].0) / 2, b.1 + marge)
            let dedans = lignes.filter { $0.cadre.midY >= haut && $0.cadre.midY < bas }
            return dedans.isEmpty ? nil : (CGRect(x: 0, y: haut, width: 1, height: bas - haut), dedans)
        }
    }

    // MARK: Livres d'une planche

    static func decouper(_ zone: CGRect, _ lignes: [Ligne], _ c: Contours) -> Rang {
        let y0 = lignes.map(\.cadre.minY).min()!, y1 = lignes.map(\.cadre.maxY).max()!
        let v = c.verticaux(y0 + (y1 - y0) * 0.08, y1 - (y1 - y0) * 0.08), n = Double(c.l), fort = 0.5
        func maxi(_ a: Double, _ b: Double) -> (Double, Double) {
            let i = max(0, Int(a * n)), j = min(c.l - 1, Int(b * n)); guard j > i else { return ((a + b) / 2, v[max(0, min(c.l - 1, i))]) }
            let k = (i...j).max { v[$0] < v[$1] }!
            return (Double(k) / n, v[k])
        }
        // Les lignes l'une au-dessus de l'autre appartiennent au même livre.
        var groupes: [(CGRect, [Ligne])] = []
        for l in lignes.sorted(by: { $0.cadre.minX < $1.cadre.minX }) {
            if let g = groupes.last, min(g.0.maxX, l.cadre.maxX) - l.cadre.minX > 0.35 * min(g.0.width, l.cadre.width) { groupes[groupes.count - 1] = (g.0.union(l.cadre), g.1 + [l]) }
            else { groupes.append((l.cadre, [l])) }
        }
        // Titre et auteur côte à côte : même livre si aucun bord ne les sépare.
        var livres: [(CGRect, [Ligne])] = []
        for g in groupes {
            if let p = livres.last {
                let t = 0.12 * min(p.0.width, g.0.width)
                let bord = maxi(min(p.0.maxX - t, g.0.minX), max(g.0.minX + t, p.0.maxX)).1
                if bord < fort, g.0.minX - p.0.maxX < 1.2 * max(p.0.width, g.0.width) { livres[livres.count - 1] = (p.0.union(g.0), p.1 + g.1); continue }
            }
            livres.append(g)
        }
        // Bords : le trait vertical net le plus proche de chaque côté du texte.
        var tranches: [Tranche] = []
        for (i, g) in livres.enumerated() {
            let gauche = i == 0 ? max(0, g.0.minX - 2 * g.0.width) : tranches[i - 1].cadre.maxX
            let droite = i == livres.count - 1 ? min(1, g.0.maxX + 2 * g.0.width) : maxi(g.0.maxX - 0.1 * g.0.width, livres[i + 1].0.minX + 0.1 * livres[i + 1].0.width).0
            func proche(_ de: Double, _ a: Double) -> Double? {
                let p = de < a ? 1 : -1; var k = Int(de * n)
                while k > 1, k < c.l - 2, p > 0 ? k <= Int(a * n) : k >= Int(a * n) {
                    if v[k] >= fort { var m = k; for q in 0...4 where (0..<c.l).contains(k + q * p) && v[k + q * p] > v[m] { m = k + q * p }; return Double(m) / n }
                    k += p
                }
                return nil
            }
            let x0 = proche(g.0.minX + 0.05 * g.0.width, gauche) ?? max(gauche, g.0.minX - 0.4 * g.0.width)
            let x1 = max(proche(g.0.maxX - 0.05 * g.0.width, droite) ?? min(droite, g.0.maxX + 0.4 * g.0.width), x0 + 0.004)
            // Les plus gros caractères d'abord : c'est en général le titre.
            let textes = g.1.sorted { min($0.cadre.width * n, $0.cadre.height * Double(c.h)) > min($1.cadre.width * n, $1.cadre.height * Double(c.h)) }.map(\.texte)
            tranches.append(Tranche(cadre: CGRect(x: x0, y: zone.minY, width: x1 - x0, height: zone.height), lignes: textes))
        }
        return Rang(zone: zone, tranches: tranches)
    }
}

/// Rapproche le texte lu sur une tranche d'un titre et d'un auteur, en tolérant les fautes de lecture.
enum Rapprochement {
    private static let vides: Set<String> = ["le", "la", "les", "un", "une", "des", "de", "du", "et", "en", "au", "aux", "the", "of", "and", "roman", "tome", "vol", "editions", "edition"]

    static func mots(_ s: String) -> [String] {
        let t = s.simple.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 2 || $0.first!.isNumber }
        let utiles = t.filter { !vides.contains($0) }
        return utiles.isEmpty ? t : utiles
    }

    static func proches(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let n = min(a.count, b.count); guard n >= 4, !a.allSatisfy(\.isNumber) else { return false }
        return distance(Array(a), Array(b)) <= (n >= 8 ? 2 : 1)
    }

    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        if abs(a.count - b.count) > 2 { return 9 }
        var p = Array(0...b.count)
        for i in 1...a.count {
            var q = [i]
            for j in 1...b.count { q.append(min(q[j - 1] + 1, p[j] + 1, p[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))) }
            p = q
        }
        return p[b.count]
    }

    struct Score { var titre: Double; var auteur: Bool; var couverture: Double; var total: Double { titre + (auteur ? 0.5 : 0) + 0.6 * couverture } }

    static func noter(_ titre: String, _ auteur: String, _ lu: [String]) -> Score {
        func part(_ m: [String], _ dans: [String]) -> Double {
            let t = m.reduce(0) { $0 + max($1.count, 3) }
            return t == 0 ? 0 : Double(m.filter { x in dans.contains { proches(x, $0) } }.reduce(0) { $0 + max($1.count, 3) }) / Double(t)
        }
        // Le sous-titre est rarement imprimé sur la tranche.
        let court = mots(titre.components(separatedBy: " : ").first ?? titre), noms = mots(auteur)
        let famille = auteur.components(separatedBy: ", ").map(\.nomDeFamille).filter { $0.count >= 3 }
        return Score(titre: part(court, lu), auteur: famille.contains { f in lu.contains { proches(f, $0) } }, couverture: part(lu, court + noms + mots(titre)))
    }

    static func possede(_ lignes: [String], _ livres: [Livre]) -> UUID? {
        let lu = mots(lignes.joined(separator: " "))
        var mieux: (UUID, Double)?
        for l in livres {
            let n = noter(l.titre, l.auteur, lu), long = mots(l.titre).joined().count >= 5
            let sur = n.titre >= 0.75 && (long || n.auteur), probable = n.titre >= 0.5 && n.couverture >= 0.6 && (long || n.auteur)
            if sur || probable, n.total > (mieux?.1 ?? 0) { mieux = (l.id, n.total) }
        }
        return mieux?.0
    }

    static func identifier(_ lignes: [String]) async -> Trouvaille? {
        let lu = mots(lignes.joined(separator: " "))
        let l = lignes.filter { $0.filter(\.isLetter).count >= 3 }.prefix(3)
        guard let un = l.first else { return nil }
        var essais = l.count > 1 ? ["\(un) \(l[l.startIndex + 1])", un, l[l.startIndex + 1]] : [un]
        if l.count > 2 { essais.append(l[l.startIndex + 2]) }
        for q in essais {
            let propre = mots(q).joined(separator: " "); guard propre.count >= 3 else { continue }
            async let a = Catalogue.explorerOpenLibrary(propre)
            async let b = Catalogue.explorerBnF(propre)
            async let c = Catalogue.explorerGoogle(propre)
            let r = await [a, b, c].compactMap { $0 }.joined()
            var bon: (Trouvaille, Double)?
            for t in r where !t.fiche.auteur.isEmpty {
                let n = noter(t.fiche.titre, t.fiche.auteur, lu)
                let sur = n.titre >= 0.75 && n.couverture >= 0.55, probable = n.titre >= 0.6 && n.auteur && n.couverture >= 0.45
                let total = n.total + bonus(t)
                if sur || probable, total > (bon?.1 ?? 0) { bon = (t, total) }
            }
            if let bon { return bon.0 }
        }
        return nil
    }
    private static func bonus(_ t: Trouvaille) -> Double { (t.isbn.hasPrefix("9782") ? 0.15 : 0) + (t.fiche.images.isEmpty ? 0 : 0.05) }
}
