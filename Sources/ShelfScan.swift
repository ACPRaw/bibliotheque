import UIKit
import Vision

/// Lit les tranches d'une photo de bibliothèque : texte, limites des livres, planches. Tout se passe sur l'appareil.
/// Les mesures sont en largeurs d'image dans les deux sens, pour que les pentes soient justes.
enum LecteurEtagere {
    struct Ligne {
        var texte: String, confiance: Float
        /// Texte couché le long de la tranche (sinon il est écrit à l'horizontale).
        var debout: Bool
        var cx: Double, cy: Double, x0: Double, x1: Double, y0: Double, y1: Double
        /// Déplacement vers la droite quand on descend : l'inclinaison du livre.
        var pente: Double
        var epaisseur: Double
        var longueur: Double { debout ? y1 - y0 : x1 - x0 }
        func axe(_ y: Double) -> Double { cx + pente * (y - cy) }
    }
    /// cadre : en proportion de la photo, x au milieu de la hauteur ; pente : voir Place.
    struct Tranche { var cadre: CGRect; var pente: Double; var lignes: [String] }
    struct Rang { var zone: CGRect; var tranches: [Tranche] }
    struct Etage { var devers: Double, haut: Double, bas: Double, t0: Double, t1: Double, lignes: [Ligne] }

    static func analyser(_ image: UIImage, avance: @escaping (Double) -> Void = { _ in }) -> [Rang] {
        guard let cg = image.cgImage else { return [] }
        let tout = CGRect(x: 0, y: 0, width: 1, height: 1)
        let lignes = meilleures(lire(cg, tout) { avance($0 * 0.75) })
        guard !lignes.isEmpty, let c = Contours(cg) else { return [] }
        let etages = etages(lignes, c)
        var out: [Rang] = []
        for (i, e) in etages.enumerated() {
            var livres = decouper(e, c)
            // Un vide de la taille d'un livre : on relit ce morceau de près.
            var plus: [Ligne] = []
            for t in trous(livres, e, c, relire: true) {
                let q = t.cadre.insetBy(dx: -0.1 * t.cadre.width, dy: 0).intersection(tout)
                plus += lire(cg, q) { _ in }.filter { $0.cx > t.cadre.minX && $0.cx < t.cadre.maxX }
            }
            if !plus.isEmpty { var f = e; f.lignes = meilleures(e.lignes + plus); livres = decouper(f, c) }
            // Toujours illisible : on garde sa place, à compléter à la main.
            livres += trous(livres, e, c)
            livres.sort { $0.cadre.minX < $1.cadre.minX }
            if !livres.isEmpty { out.append(Rang(zone: livres.reduce(livres[0].cadre) { $0.union($1.cadre) }, tranches: livres)) }
            avance(0.75 + 0.25 * Double(i + 1) / Double(etages.count))
        }
        return out
    }

    // MARK: Texte, lu dans les trois sens

    static func lire(_ cg: CGImage, _ zone: CGRect, _ avance: (Double) -> Void) -> [Ligne] {
        let lw = Double(cg.width), lh = Double(cg.height), ratio = lh / lw
        // Des bandes verticales qui se recouvrent : les petits titres restent assez grands pour être lus.
        let n = max(1, Int((zone.width * lw / 1300).rounded(.up))), pas = zone.width / Double(n), marge = n == 1 ? 0 : 0.12 * pas
        var tout: [Ligne] = [], fait = 0.0
        for k in 0..<n {
            let a = max(zone.minX, zone.minX + Double(k) * pas - marge), b = min(zone.maxX, zone.minX + Double(k + 1) * pas + marge)
            let r = CGRect(x: a, y: zone.minY, width: b - a, height: zone.height)
            guard let bande = cg.cropping(to: CGRect(x: r.minX * lw, y: r.minY * lh, width: r.width * lw, height: r.height * lh).integral) else { continue }
            for sens in [CGImagePropertyOrientation.right, .left, .up] {
                let q = VNRecognizeTextRequest()
                q.recognitionLevel = .accurate; q.recognitionLanguages = ["fr-FR", "en-US"]; q.usesLanguageCorrection = true; q.minimumTextHeight = 0.008
                try? VNImageRequestHandler(cgImage: bande, orientation: sens).perform([q])
                // Du repère lu (origine en bas à gauche) vers la photo entière.
                func point(_ p: CGPoint) -> CGPoint {
                    let X = Double(p.x), Y = 1 - Double(p.y)
                    let (x, y): (Double, Double) = sens == .right ? (Y, 1 - X) : sens == .left ? (1 - Y, X) : (X, Y)
                    return CGPoint(x: r.minX + x * r.width, y: (r.minY + y * r.height) * ratio)
                }
                for o in q.results ?? [] {
                    guard let t = o.topCandidates(1).first, t.confidence >= 0.3, t.string.filter(\.isLetter).count >= 2 else { continue }
                    let c = [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft].map(point)
                    let d = CGPoint(x: (c[0].x + c[3].x) / 2, y: (c[0].y + c[3].y) / 2), f = CGPoint(x: (c[1].x + c[2].x) / 2, y: (c[1].y + c[2].y) / 2)
                    let long = hypot(f.x - d.x, f.y - d.y), ep = hypot(c[0].x - c[3].x, c[0].y - c[3].y)
                    guard long > ep * 0.9, long > 0 else { continue }
                    let xs = c.map(\.x), ys = c.map(\.y), debout = sens != .up
                    let pente = debout && abs(f.y - d.y) > 1e-6 ? (f.x - d.x) / (f.y - d.y) : 0
                    if abs(pente) > 0.5 { continue }
                    tout.append(Ligne(texte: t.string, confiance: t.confidence, debout: debout, cx: (d.x + f.x) / 2, cy: (d.y + f.y) / 2,
                                      x0: xs.min()!, x1: xs.max()!, y0: ys.min()!, y1: ys.max()!, pente: long > 3 * ep ? pente : 0, epaisseur: ep))
                }
                fait += 1; avance(fait / Double(n * 3))
            }
        }
        return tout
    }

    /// Même endroit lu plusieurs fois : on garde la meilleure lecture.
    static func meilleures(_ l: [Ligne]) -> [Ligne] {
        func poids(_ l: Ligne) -> Float { l.confiance * l.confiance * Float(min(l.texte.count, 40)) }
        var bons: [Ligne] = []
        for a in l.sorted(by: { poids($0) > poids($1) }) {
            let doublon = bons.contains { b in
                // Comparaison le long de l'axe, pour ne pas confondre deux textes penchés voisins.
                if a.debout, b.debout {
                    let y = max(min(a.y1, b.y1), min(max(a.y0, b.y0), (a.cy + b.cy) / 2))
                    return abs(a.axe(y) - b.axe(y)) < 0.5 * max(a.epaisseur, b.epaisseur) && min(a.y1, b.y1) - max(a.y0, b.y0) > 0.3 * min(a.longueur, b.longueur)
                }
                let w = min(a.x1, b.x1) - max(a.x0, b.x0), h = min(a.y1, b.y1) - max(a.y0, b.y0)
                return w > 0 && h > 0 && w * h > 0.35 * min((a.x1 - a.x0) * (a.y1 - a.y0), (b.x1 - b.x0) * (b.y1 - b.y0))
            }
            if !doublon { bons.append(a) }
        }
        return bons
    }

    // MARK: Contours

    final class Contours {
        let l: Int, h: Int
        private var rvb: [UInt8], dx: [UInt8], dy: [UInt8]
        init?(_ cg: CGImage) {
            l = min(2000, cg.width); h = max(4, cg.height * l / cg.width)
            let l = l, h = h
            var g = [UInt8](repeating: 0, count: l * h * 4)
            guard let c = CGContext(data: &g, width: l, height: h, bitsPerComponent: 8, bytesPerRow: l * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            c.interpolationQuality = .high; c.draw(cg, in: CGRect(x: 0, y: 0, width: l, height: h))
            var dx = [UInt8](repeating: 0, count: l * h), dy = dx
            g.withUnsafeBufferPointer { g in dx.withUnsafeMutableBufferPointer { dx in dy.withUnsafeMutableBufferPointer { dy in
                func ecart(_ a: Int, _ b: Int) -> Int { max(abs(Int(g[a]) - Int(g[b])), abs(Int(g[a + 1]) - Int(g[b + 1])), abs(Int(g[a + 2]) - Int(g[b + 2]))) }
                for y in 1..<(h - 1) { for x in 1..<(l - 1) {
                    let i = y * l + x
                    dx[i] = ecart((i + 1) * 4, (i - 1) * 4) > 15 ? 1 : 0
                    dy[i] = ecart((i + l) * 4, (i - l) * 4) > 15 ? 1 : 0
                } }
            } } }
            rvb = g; self.dx = dx; self.dy = dy
        }
        /// Part d'une ligne penchée, passant par x à la hauteur ym, qui suit un bord.
        func bord(_ x: Double, _ ym: Double, _ pente: Double, _ y0: Double, _ y1: Double) -> Double {
            let n = Double(l), a = max(1, Int(y0 * n)), b = min(h - 2, Int(y1 * n)); guard b - a > 8 else { return 0 }
            var s = 0
            dx.withUnsafeBufferPointer { d in
                for y in a..<b {
                    let k = Int((x + pente * (Double(y) / n - ym)) * n)
                    if k > 1, k < l - 2 { let i = y * l + k; if d[i] | d[i - 1] | d[i + 1] == 1 { s += 1 } }
                }
            }
            return Double(s) / Double(b - a)
        }
        /// Meilleur bord entre deux abscisses, à peu près selon la pente donnée.
        func meilleur(_ x0: Double, _ x1: Double, _ ym: Double, _ pente: Double, _ y0: Double, _ y1: Double) -> (x: Double, note: Double) {
            var m = ((x0 + x1) / 2, 0.0)
            let pas = 1 / Double(l)
            for x in stride(from: x0, through: max(x0, x1), by: pas) {
                for e in [0, -0.02, 0.02, -0.045, 0.045] { let b = bord(x, ym, pente + e, y0, y1); if b > m.1 { m = (x, b) } }
            }
            return (m.0, m.1)
        }
        /// Plus grand trait à peu près horizontal entre deux hauteurs : part de la largeur.
        func trait(_ w0: Double, _ w1: Double, _ devers: Double, _ x0: Double, _ x1: Double) -> Double {
            let n = Double(l), e = max(2, h / 250), a = Int(w0 * n), b = Int(w1 * n), i0 = max(0, Int(x0 * n)), i1 = min(l - 1, Int(x1 * n)); guard b > a, i1 > i0 else { return 0 }
            var m = 0.0
            for w in stride(from: a, through: b, by: 2) {
                var s = 0, t = 0
                for x in stride(from: i0, to: i1, by: 3) {
                    let y = w + Int(devers * Double(x)); if y - e < 0 || y + e >= h { continue }
                    t += 1
                    for k in (y - e)...(y + e) where dy[k * l + x] == 1 { s += 1; break }
                }
                if t > 50 { m = max(m, Double(s) / Double(t)) }
            }
            return m
        }
        /// Couleur du fond autour d'un texte : médiane, le long de ses deux côtés.
        func fond(_ t: Ligne) -> [Double] {
            var r: [[UInt8]] = [[], [], []]; let n = Double(l)
            for k in 0..<40 {
                let f = (Double(k) + 0.5) / 40
                for cote in [-0.62, 0.62] {
                    let x: Double, y: Double
                    if t.debout { y = t.y0 + f * (t.y1 - t.y0); x = t.axe(y) + cote * t.epaisseur } else { x = t.x0 + f * (t.x1 - t.x0); y = t.cy + cote * t.epaisseur }
                    let i = Int(x * n), j = Int(y * n); if i < 0 || i >= l || j < 0 || j >= h { continue }
                    for q in 0..<3 { r[q].append(rvb[(j * l + i) * 4 + q]) }
                }
            }
            return r.map { v in v.isEmpty ? 0 : Double(v.sorted()[v.count / 2]) }
        }
    }

    // MARK: Planches

    static func etages(_ lignes: [Ligne], _ c: Contours) -> [Etage] {
        let n = 240, ratio = Double(c.h) / Double(c.l)
        func histo(_ d: Double) -> (base: Double, pas: Double, h: [Double]) {
            let b = lignes.map { min($0.y0, $0.y1) - d * $0.cx }.min()!, f = lignes.map { $0.y1 - d * $0.cx }.max()!, pas = max((f - b) / Double(n), 1e-6)
            var h = [Double](repeating: 0, count: n)
            for l in lignes { let i = max(0, Int((l.y0 - d * l.cx - b) / pas)), j = min(n - 1, Int((l.y1 - d * l.cx - b) / pas)); if j >= i { for k in i...j { h[k] += 1 } } }
            return (b, pas, h)
        }
        func seuil(_ h: [Double]) -> Double { max(0.5, (h.max() ?? 0) * 0.1) }
        // Le dévers (photo prise de biais) qui sépare le mieux les rangées.
        var devers = 0.0, mieux = -1.0
        for d in stride(from: -0.3, through: 0.3, by: 0.02) {
            let q = histo(d), s = seuil(q.h), v = Double(q.h.filter { $0 <= s }.count) * q.pas - abs(d) * 0.05
            if v > mieux { mieux = v; devers = d }
        }
        let q = histo(devers), s = seuil(q.h)
        var blocs: [(Double, Double)] = [], debut: Int?
        for i in 0...n {
            if i < n, q.h[i] > s { debut = debut ?? i } else if let d = debut { blocs.append((q.base + Double(d) * q.pas, q.base + Double(i) * q.pas)); debut = nil }
        }
        let g = lignes.map(\.x0).min()!, dr = lignes.map(\.x1).max()!
        // Deux blocs ne sont deux planches que si un long trait (la planche) les sépare.
        var fusion: [(Double, Double)] = []
        for b in blocs {
            if let p = fusion.last, b.1 - b.0 < 0.03 || p.1 - p.0 < 0.03 || c.trait(p.1, b.0, devers, g, dr) < 0.5 { fusion[fusion.count - 1] = (p.0, b.1) } else { fusion.append(b) }
        }
        return fusion.enumerated().compactMap { i, b in
            let marge = (b.1 - b.0) * 0.18
            let haut = i == 0 ? b.0 - marge : max(b.0 - marge, (fusion[i - 1].1 + b.0) / 2), bas = i == fusion.count - 1 ? b.1 + marge : min(b.1 + marge, (b.1 + fusion[i + 1].0) / 2)
            let dedans = lignes.filter { let w = $0.cy - devers * $0.cx; return w >= haut && w < bas }
            return dedans.isEmpty ? nil : Etage(devers: devers, haut: max(haut, -0.3), bas: min(bas, ratio + 0.3), t0: b.0, t1: b.1, lignes: dedans)
        }
    }

    // MARK: Livres d'une planche

    /// Hauteurs où chercher les bords : le bas des livres, présent quelle que soit leur taille.
    private static func portee(_ e: Etage, _ x: Double) -> (Double, Double) {
        let h = e.t1 - e.t0; return (e.t0 + 0.38 * h + e.devers * x, e.t0 + 0.88 * h + e.devers * x)
    }

    static func decouper(_ e: Etage, _ c: Contours) -> [Tranche] {
        let l = e.lignes, fonds = l.map(c.fond), ratio = Double(c.h) / Double(c.l)
        var chef = Array(l.indices)
        func racine(_ i: Int) -> Int { var i = i; while chef[i] != i { i = chef[i] }; return i }

        func memes(_ i: Int, _ j: Int) -> Bool {
            let a = l[i], b = l[j]
            if a.debout && b.debout {
                let grand = a.longueur > b.longueur ? a : b, petit = a.longueur > b.longueur ? b : a, ep = max(a.epaisseur, b.epaisseur)
                // À la hauteur du petit, écart entre les deux axes.
                let xg = grand.axe(petit.cy), ecart = abs(xg - petit.cx)
                if ecart < 0.45 * ep { return true }
                if ecart > 0.5 * (a.epaisseur + b.epaisseur) + 0.9 * ep { return false }
                let diff = zip(fonds[i], fonds[j]).map { abs($0 - $1) }.max()!
                if diff > 55 { return false }
                // On cherche un bord entre les deux textes, pas sous leurs lettres : une ligne de base ressemble à un trait.
                let aGauche = xg < petit.cx, g = min(xg, petit.cx), d = max(xg, petit.cx), (y0, y1) = portee(e, g)
                var x0 = g + 0.5 * (aGauche ? grand : petit).epaisseur, x1 = d - 0.5 * (aGauche ? petit : grand).epaisseur
                let serre = x1 - x0 < 0.004
                // Deux textes de même taille côte à côte sont souvent deux livres serrés : on est moins exigeant sur le bord.
                let pareils = min(a.epaisseur, b.epaisseur) > 0.7 * ep
                if x1 < x0 { x0 = (x0 + x1) / 2; x1 = x0 }
                if pareils, serre { x0 -= 0.002; x1 += 0.002 }
                return c.meilleur(x0, x1, petit.cy, grand.pente, min(y0, max(a.y0, b.y0)), max(y1, min(a.y1, b.y1))).note < (pareils ? 0.5 : serre ? 0.7 : 0.55)
            }
            if a.debout != b.debout {
                let v = a.debout ? a : b, u = a.debout ? b : a, x = v.axe(u.cy)
                return x > u.x0 + 0.15 * (u.x1 - u.x0) && x < u.x1 - 0.15 * (u.x1 - u.x0)
            }
            // Mots empilés sur une tranche large.
            let w = min(a.x1, b.x1) - max(a.x0, b.x0)
            return w > 0.55 * min(a.x1 - a.x0, b.x1 - b.x0) && abs(a.cy - b.cy) < 0.7 * (e.t1 - e.t0)
        }
        for i in l.indices { for j in l.indices where j > i && racine(i) != racine(j) && memes(i, j) { chef[racine(j)] = racine(i) } }

        struct Groupe { var lignes: [Ligne]; var x: Double, pente: Double, g: Double, d: Double, ym: Double }
        var groupes = Dictionary(grouping: l.indices, by: racine).values.map { ids -> Groupe in
            let t = ids.map { l[$0] }, p = t.filter { $0.debout && $0.pente != 0 }.max { $0.longueur < $1.longueur }?.pente ?? 0
            let cx = t.map(\.cx).reduce(0, +) / Double(t.count), (y0, y1) = portee(e, cx), ym = (y0 + y1) / 2
            var g = 9.0, d = -9.0
            for q in t {
                if q.debout { let x = q.cx + p * (ym - q.cy); g = min(g, x - q.epaisseur / 2); d = max(d, x + q.epaisseur / 2) }
                else { let z = p * (ym - q.cy); g = min(g, q.x0 + z); d = max(d, q.x1 + z) }
            }
            return Groupe(lignes: t, x: (g + d) / 2, pente: p, g: g, d: d, ym: ym)
        }.sorted { $0.x < $1.x }
        // Les miettes (un bout de mot isolé, minuscule) ne font pas un livre.
        groupes = groupes.filter { g in g.lignes.map(\.texte).joined().filter(\.isLetter).count >= 3 }

        var out: [Tranche] = []
        for (i, g) in groupes.enumerated() {
            let w = max(g.d - g.g, 0.004), (y0, y1) = portee(e, g.x)
            let limG = i == 0 ? g.g - 1.2 * w : max(g.g - 1.2 * w, min(g.g, groupes[i - 1].d)), limD = i == groupes.count - 1 ? g.d + 1.2 * w : min(g.d + 1.2 * w, max(g.d, groupes[i + 1].g))
            // Le bord net le plus proche du texte, de chaque côté.
            func proche(_ de: Double, _ a: Double) -> Double? {
                let pas = 1.5 / Double(c.l), n = Int(abs(a - de) / pas); guard n > 0 else { return nil }
                for k in 0...n {
                    let x = de + (a > de ? 1 : -1) * Double(k) * pas
                    let m = c.meilleur(x, x, g.ym, g.pente, y0, y1); if m.note >= 0.55 { return x }
                }
                return nil
            }
            let a = proche(g.g, limG) ?? max(limG, g.g - 0.25 * w), b = proche(g.d, limD) ?? min(limD, g.d + 0.25 * w)
            let haut = max(0, (e.haut + e.devers * g.x) / ratio), bas = min(1, (e.bas + e.devers * g.x) / ratio)
            guard bas > haut, b > a else { continue }
            // Les plus gros caractères d'abord : c'est en général le titre.
            let textes = g.lignes.sorted { $0.epaisseur > $1.epaisseur }.map(\.texte)
            // Le milieu du cadre n'est pas tout à fait la hauteur où les bords ont été mesurés.
            let z = g.pente * ((haut + bas) / 2 * ratio - g.ym)
            out.append(Tranche(cadre: CGRect(x: a + z, y: haut, width: b - a, height: bas - haut).intersection(CGRect(x: 0, y: 0, width: 1, height: 1)), pente: g.pente * ratio, lignes: textes))
        }
        return out.filter { !$0.cadre.isNull && $0.cadre.width > 0 }
    }

    /// Vides entre deux livres, de la taille d'un livre et bordés par un vrai bord.
    static func trous(_ t: [Tranche], _ e: Etage, _ c: Contours, relire: Bool = false) -> [Tranche] {
        guard t.count > 1 else { return [] }
        let l = t.map(\.cadre.width).sorted(), normal = l[l.count / 2]
        return zip(t, t.dropFirst()).compactMap { a, b in
            let w = b.cadre.minX - a.cadre.maxX, y = a.cadre.midY * Double(c.h) / Double(c.l), (y0, y1) = portee(e, a.cadre.maxX)
            guard w > 0.6 * normal, relire || w < 3 * normal else { return nil }
            let p = a.pente * Double(c.l) / Double(c.h), t = 0.15 * w
            guard relire || c.meilleur(a.cadre.maxX - t, a.cadre.maxX + t, y, p, y0, y1).note > 0.5 || c.meilleur(b.cadre.minX - t, b.cadre.minX + t, y, p, y0, y1).note > 0.5 else { return nil }
            return Tranche(cadre: CGRect(x: a.cadre.maxX, y: a.cadre.minY, width: w, height: a.cadre.height), pente: a.pente, lignes: [])
        }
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
