import SwiftUI

extension Color {
    init(hex: UInt) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    private static func duo(_ clair: UInt, _ sombre: UInt) -> Color { Color(UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? sombre : clair)) }) }
    /// Le fond et les cartes suivent la couleur choisie dans les réglages.
    static var brume: Color { Ambiance.couleur(.fond) }
    static var carte: Color { Ambiance.couleur(.carte) }
    static var piece: Color { Ambiance.couleur(.piece) }
    static let encre = duo(0x22332C, 0xE8EDEA)
    static let gris = duo(0x4F6058, 0xAAB6B0)
    /// Textes, icônes et boutons sans fond.
    static let sapin = duo(0x2F6B53, 0x7FCBA8)
    static let rouille = duo(0xA0452B, 0xF09A80)
    static let azur = duo(0x2F5573, 0x9CC4E4)
    /// Fonds pleins portant du texte blanc, et texte posé sur une couleur claire.
    static let vert = duo(0x2F6B53, 0x2E7459)
    static let nuit = duo(0x22332C, 0x41574D)
    static let charbon = Color(hex: 0x22332C)
    static let ruban = Color(hex: 0x2F6B53)
    static let bois = Color(hex: 0xE2C9A4)
}

extension Font {
    static func dm(_ s: Font.TextStyle, _ w: Font.Weight = .regular) -> Font {
        let t: CGFloat = switch s { case .title2: 22; case .title3: 20; case .callout: 16; case .subheadline: 15; case .caption: 13; default: 17 }
        return .custom(nom(w), size: t, relativeTo: s)
    }
    static func dmFixe(_ t: CGFloat, _ w: Font.Weight = .semibold) -> Font { .custom(nom(w), fixedSize: t) }
    private static func nom(_ w: Font.Weight) -> String { switch w { case .bold: "DMSans-Bold"; case .semibold: "DMSans-SemiBold"; case .medium: "DMSans-Medium"; default: "DMSans-Regular" } }
}

enum Teintes {
    static let liste: [(String, UInt)] = [
        ("Sapin", 0x2F6B53), ("Pêche", 0xF0B8A0), ("Blanc", 0xFFFFFF), ("Sauge", 0x8FB3A3), ("Nuit", 0x22332C), ("Miel", 0xD9C27A),
        ("Ciel", 0xC6D8E3), ("Terre cuite", 0xB4583C), ("Bleu", 0x2F5573), ("Prune", 0x6B3F56)]
    static func valeurs(_ l: Livre) -> [Double] {
        if let t = l.teinte, liste.indices.contains(t) { return rvb(liste[t].1) }
        if let a = l.teinteAuto, a.count == 3 { return a }
        return rvb(liste[l.hasard % liste.count].1)
    }
    static func de(_ l: Livre) -> Color { let v = valeurs(l); return Color(red: v[0], green: v[1], blue: v[2]) }
    /// Fond clair au sens du contraste WCAG : le texte y sera foncé.
    static func claire(_ l: Livre) -> Bool {
        claire(valeurs(l))
    }
    static func claire(_ v: [Double]) -> Bool {
        let c = v.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2] > 0.2
    }
    static func texte(_ l: Livre) -> Color { claire(l) ? .charbon : .white }
    private static func rvb(_ h: UInt) -> [Double] { [h >> 16 & 255, h >> 8 & 255, h & 255].map { Double($0) / 255 } }
}

extension Livre {
    /// Nombre stable d'un lancement à l'autre, pour varier tailles et couleurs.
    var hasard: Int { let u = id.uuid; return Int(u.15) * 7 + Int(u.14) * 3 + Int(u.13) }
    var hauteur: CGFloat { 150 + CGFloat(hasard % 7) * 5 }
    /// Présenté de face (par sa couverture) ou par la tranche.
    func deFace(_ faces: Bool) -> Bool { face ?? faces }
    func largeur(_ vraies: Bool, _ faces: Bool) -> CGFloat {
        if deFace(faces) { return (hauteur / 1.5).rounded() }
        if vraies, let t = tranche { return min(max(hauteur * t, 13), 95) }
        return 31 + CGFloat(min(pages == 0 ? 250 : pages, 900)) / 900 * 25
    }
}

/// Le dos d'un livre : la photo de la vraie tranche, sinon une reliure dessinée. En France, le titre se lit de bas en haut.
struct Dos: View {
    @EnvironmentObject var store: Store
    @AppStorage("reliure") private var generale = Reliure.texte
    @AppStorage("vraiesTranches") private var vraies = true
    @AppStorage("parCouverture") private var faces = false
    let livre: Livre
    var body: some View {
        let style = livre.reliure ?? generale, w = livre.largeur(vraies, faces), h = livre.hauteur
        ZStack {
            if livre.deFace(faces) {
                if let i = store.image(livre.id) { Image(uiImage: i).resizable().scaledToFill().frame(width: w, height: h) } else { CouvertureDessinee(livre: livre, largeur: w).frame(width: w, height: h) }
            } else if vraies, let photo = store.tranche(livre) {
                Image(uiImage: photo).resizable().frame(width: w, height: h)
            } else {
                fond(style, w, h)
                titre(style, w, h)
            }
            if livre.statut == .lu {
                Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 13, height: 19)
                    .background(Color.ruban, in: UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3))
                    .overlay(UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3).stroke(.white, lineWidth: 1))
                    .padding(.trailing, livre.deFace(faces) ? 7 : 0).frame(width: w, height: h, alignment: livre.deFace(faces) ? .topTrailing : .top)
            }
            if livre.page != nil, livre.statut == .enCours {
                Image(systemName: "bookmark.fill").font(.system(size: 15)).foregroundStyle(Color(hex: 0xB4583C)).shadow(color: .white, radius: 0.8)
                    .offset(y: -2).padding(.trailing, livre.deFace(faces) ? 7 : 0).frame(width: w, height: h, alignment: livre.deFace(faces) ? .topTrailing : .top)
            }
        }
        .frame(width: w, height: h)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
        .shadow(color: Color.charbon.opacity(0.14), radius: 2, x: 1)
        .contentShape(Rectangle())
    }

    private func titre(_ s: Reliure, _ w: CGFloat, _ h: CGFloat) -> some View {
        let marge: CGFloat = s == .cuir ? 27 : (s == .toile ? 20 : 9)
        return VStack(spacing: 0) {
            Text(livre.titre).font(.dmFixe(12.5)).lineLimit(w > 46 ? 2 : 1)
            if !livre.auteur.isEmpty { Text(livre.auteur).font(.dmFixe(9.5, .regular)).lineLimit(1) }
        }
        .minimumScaleFactor(0.72).multilineTextAlignment(.center)
        .foregroundStyle(s == .couverture && store.image(livre.id) != nil ? .white : (s == .cuir || s == .toile ? dorure : Teintes.texte(livre)))
        .frame(width: h - marge * 2, height: w - 4)
        .rotationEffect(.degrees(-90))
        .frame(width: w, height: h)
    }

    private var dorure: Color { Teintes.claire(livre) ? .charbon : Color(hex: 0xF6DDA6) }

    @ViewBuilder private func fond(_ s: Reliure, _ w: CGFloat, _ h: CGFloat) -> some View {
        ZStack {
            if s == .couverture, let i = store.image(livre.id) {
                Image(uiImage: i).resizable().scaledToFill().frame(width: w, height: h, alignment: .leading).clipped()
                Color.black.opacity(0.42)
            } else { Teintes.de(livre) }
            if s == .toile {
                Canvas { c, t in
                    for x in stride(from: 0.0, to: t.width, by: 2) { c.fill(Path(CGRect(x: x, y: 0, width: 0.6, height: t.height)), with: .color(.white.opacity(0.14))) }
                    for y in stride(from: 0.0, to: t.height, by: 2) { c.fill(Path(CGRect(x: 0, y: y, width: t.width, height: 0.6)), with: .color(.black.opacity(0.1))) }
                }
                VStack { filet; Spacer(); filet }.padding(.vertical, 12)
            }
            if s == .cuir {
                VStack(spacing: 0) { nerf.padding(.top, 9); nerf.padding(.top, 9); Spacer(); nerf.padding(.bottom, 9); nerf.padding(.bottom, 9) }
            }
            if s == .cuir || s == .toile {
                LinearGradient(stops: [.init(color: .black.opacity(0.28), location: 0), .init(color: .white.opacity(0.16), location: 0.3),
                                       .init(color: .clear, location: 0.65), .init(color: .black.opacity(0.28), location: 1)], startPoint: .leading, endPoint: .trailing)
            }
        }
    }
    private var filet: some View { VStack(spacing: 2) { dorure.frame(height: 1.4); dorure.frame(height: 0.6) }.opacity(0.85) }
    private var nerf: some View {
        VStack(spacing: 0) { dorure.opacity(0.85).frame(height: 0.8); Color.white.opacity(0.25).frame(height: 1.5); Color.black.opacity(0.25).frame(height: 1.7); dorure.opacity(0.85).frame(height: 0.8) }
    }
}

/// Évaluation de 1 (rouge) à 10 (vert).
enum Evaluation {
    static func rvb(_ n: Int) -> [Double] {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(hue: CGFloat(n - 1) / 9 * 0.37, saturation: 0.78, brightness: 0.86 - CGFloat(n - 1) / 9 * 0.26, alpha: 1).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [Double(r), Double(g), Double(b)]
    }
    static func fond(_ n: Int) -> Color { let c = rvb(n); return Color(red: c[0], green: c[1], blue: c[2]) }
    static func texte(_ n: Int) -> Color { Teintes.claire(rvb(n)) ? .charbon : .white }
}

struct Pastille: View {
    let note: Int
    var body: some View {
        Text("\(note)/10").font(.dm(.caption, .bold)).foregroundStyle(Evaluation.texte(note)).padding(.horizontal, 8).padding(.vertical, 3)
            .background(Evaluation.fond(note), in: Capsule()).accessibilityLabel("Évaluation \(note) sur 10")
    }
}

struct Rayon: Identifiable { let id: String; let nom: String; let livres: [Livre] }

/// Un rayon par catégorie, puis autant de planches en bois clair qu'il en faut.
struct Etageres: View {
    @AppStorage("vraiesTranches") private var vraies = true
    @AppStorage("parCouverture") private var faces = false
    let rayons: [Rayon]
    let largeur: CGFloat
    let ouvrir: (Livre) -> Void
    var body: some View {
        LazyVStack(spacing: 26) {
            ForEach(rayons) { r in
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(r.nom).font(.dm(.headline, .semibold)).lineLimit(1)
                        Spacer()
                        Text("\(r.livres.count)").font(.dm(.body)).foregroundStyle(Color.gris)
                            .accessibilityLabel(r.livres.count == 1 ? "1 livre" : "\(r.livres.count) livres")
                    }
                    .foregroundStyle(Color.encre)
                    let lignes = decouper(r.livres, largeur - 16)
                    ForEach(lignes.indices, id: \.self) { i in ligne(lignes[i]) }
                }
            }
        }
    }

    private func ligne(_ livres: [Livre]) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(livres) { l in
                    Button { ouvrir(l) } label: { Dos(livre: l) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(l.titre), \(l.auteur), \(l.statut.nom)").accessibilityIdentifier("dos")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.top, 14)
            RoundedRectangle(cornerRadius: 3).fill(Color.bois).frame(height: 12).shadow(color: Color.charbon.opacity(0.16), radius: 7, y: 7)
        }
    }

    private func decouper(_ livres: [Livre], _ place: CGFloat) -> [[Livre]] {
        var out: [[Livre]] = [], x: CGFloat = 0
        for l in livres {
            let w = l.largeur(vraies, faces)
            if out.isEmpty || x + w > place { out.append([]); x = 0 }
            out[out.count - 1].append(l); x += w + 2
        }
        return out
    }
}

struct Couverture: View {
    @EnvironmentObject var store: Store
    let livre: Livre
    let largeur: CGFloat
    var body: some View {
        Group {
            if let i = store.image(livre.id) { Image(uiImage: i).resizable().scaledToFill() } else { CouvertureDessinee(livre: livre, largeur: largeur) }
        }
        .frame(width: largeur, height: largeur * 1.5).clipShape(RoundedRectangle(cornerRadius: 6))
        .shadow(color: Color.charbon.opacity(0.2), radius: largeur * 0.06, y: largeur * 0.05)
        .accessibilityHidden(true)
    }
}

struct CouvertureDessinee: View {
    let livre: Livre
    let largeur: CGFloat
    var body: some View {
        VStack(alignment: .leading) {
            Text(livre.titre).font(.dmFixe(largeur * 0.145, .bold)).lineLimit(5)
            Spacer(minLength: 0)
            Text(livre.auteur).font(.dmFixe(max(8, largeur * 0.09), .regular)).lineLimit(2)
        }
        .minimumScaleFactor(0.6).foregroundStyle(Teintes.texte(livre)).padding(largeur * 0.1)
        .frame(width: largeur, height: largeur * 1.5, alignment: .leading).background(Teintes.de(livre))
    }
}
