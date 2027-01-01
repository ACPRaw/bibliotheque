import SwiftUI

enum Apparence: String, CaseIterable, Identifiable {
    case auto, clair, sombre
    var id: String { rawValue }
    var nom: String { switch self { case .auto: "Auto"; case .clair: "Clair"; case .sombre: "Sombre" } }
    /// Réglé sur la fenêtre, pour que les feuilles et les alertes suivent aussi.
    @MainActor func appliquer() {
        let s: UIUserInterfaceStyle = switch self { case .auto: .unspecified; case .clair: .light; case .sombre: .dark }
        for c in UIApplication.shared.connectedScenes { for w in (c as? UIWindowScene)?.windows ?? [] { w.overrideUserInterfaceStyle = s } }
    }
}

/// Le fond de l'appli et ce qui en découle, en clair comme en sombre.
enum Ambiance {
    enum Role { case fond, carte, piece }
    static let defaut = 0xE9EFEC
    static let choix: [(String, Int)] = [("Sauge", 0xE9EFEC), ("Blanc", 0xFFFFFF), ("Sable", 0xF3EBDD), ("Pêche", 0xFAE6DC), ("Rose", 0xF8E3EA), ("Lavande", 0xEAE6F7), ("Ciel", 0xDFECF7), ("Menthe", 0xD8F0E4), ("Citron", 0xF7F1CE), ("Gris", 0xE4E6E8)]

    static func couleur(_ r: Role, _ h: Int? = nil) -> Color {
        let h = h ?? (UserDefaults.standard.object(forKey: "fond") as? Int ?? defaut)
        return Color(UIColor { t in uicolor(r, h, sombre: t.userInterfaceStyle == .dark) })
    }

    static func uicolor(_ r: Role, _ h: Int, sombre: Bool) -> UIColor {
        var t: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
        UIColor(red: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1).getHue(&t, saturation: &s, brightness: &v, alpha: &a)
        if sombre {
            // Blanc donne un vrai noir ; les autres gardent une pointe de leur couleur.
            let neutre = s < 0.005 && v > 0.99, k = min(0.5, s * 4.5)
            let b: CGFloat = switch r { case .fond: neutre ? 0 : 0.14; case .carte: neutre ? 0.12 : 0.23; case .piece: neutre ? 0.06 : 0.18 }
            return UIColor(hue: t, saturation: neutre ? 0 : k, brightness: b, alpha: 1)
        }
        // Trop foncée ou trop vive, une couleur rendrait les textes illisibles.
        var f = UIColor(hue: t, saturation: min(s, 0.3), brightness: max(v, 0.88), alpha: 1), n = min(s, 0.3)
        while luminance(f) < 0.75, n > 0.01 { n *= 0.85; f = UIColor(hue: t, saturation: n, brightness: 0.97, alpha: 1) }
        switch r {
        case .fond: return f
        case .carte: return s < 0.02 && v > 0.97 ? UIColor(white: 0.955, alpha: 1) : .white
        case .piece: return UIColor(hue: t, saturation: min(s, 0.3) * 0.45, brightness: max(v, 0.97), alpha: 1)
        }
    }

    static func luminance(_ c: UIColor) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; c.getRed(&r, green: &g, blue: &b, alpha: &a)
        let v = [r, g, b].map { $0 <= 0.04045 ? Double($0) / 12.92 : pow((Double($0) + 0.055) / 1.055, 2.4) }
        return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
    }

    static func hex(_ c: Color) -> Int {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        func q(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return q(r) << 16 | q(g) << 8 | q(b)
    }
}

enum Tri: String, CaseIterable, Identifiable {
    case titreAZ, titreZA, auteurAZ, auteurZA
    var id: String { rawValue }
    var nom: String { switch self { case .titreAZ: "Titre, de A à Z"; case .titreZA: "Titre, de Z à A"; case .auteurAZ: "Auteur, de A à Z"; case .auteurZA: "Auteur, de Z à A" } }

    /// Sans tenir compte des accents, et « tome 2 » avant « tome 10 ».
    private static func compare(_ a: String, _ b: String) -> ComparisonResult { a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .numeric], locale: Locale(identifier: "fr_FR")) }
    func avant(_ a: Livre, _ b: Livre) -> Bool {
        let t = Self.compare(a.titre, b.titre)
        switch self {
        case .titreAZ: return t == .orderedAscending
        case .titreZA: return t == .orderedDescending
        case .auteurAZ, .auteurZA:
            let n = Self.compare(a.auteur.nomDeFamille, b.auteur.nomDeFamille)
            if n == .orderedSame { return t == .orderedAscending }
            return n == (self == .auteurAZ ? .orderedAscending : .orderedDescending)
        }
    }
}
