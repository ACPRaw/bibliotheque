import SwiftUI

extension Color {
    init(hex: UInt) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static let noyer = Color(hex: 0x23150D)
    static let niche = Color(hex: 0x170D07)
    static let planche = Color(hex: 0x6B4226)
    static let plancheClaire = Color(hex: 0x8F5E38)
    static let panneau = Color(hex: 0x38241A)
    static let laiton = Color(hex: 0xE0B362)
    static let papier = Color(hex: 0xF3E7D0)
    static let ruban = Color(hex: 0x2F7D5B)
}

enum Teintes {
    static let liste: [(String, UInt)] = [
        ("Bordeaux", 0x5E1A22), ("Vert bouteille", 0x1D4234), ("Bleu nuit", 0x1E2F52), ("Havane", 0x6A3F1E), ("Prune", 0x472544),
        ("Pétrole", 0x17474F), ("Olive", 0x4A4A1E), ("Brique", 0x82341F), ("Ardoise", 0x39434D), ("Noir", 0x1F1B1A)]
    static func de(_ l: Livre) -> Color {
        if let t = l.teinte, liste.indices.contains(t) { return Color(hex: liste[t].1) }
        if let a = l.teinteAuto, a.count == 3 { return Color(red: a[0], green: a[1], blue: a[2]) }
        return Color(hex: liste[l.hasard % liste.count].1)
    }
}

extension Livre {
    /// Nombre stable d'un lancement à l'autre, pour varier tailles et couleurs.
    var hasard: Int { let u = id.uuid; return Int(u.15) * 7 + Int(u.14) * 3 + Int(u.13) }
    var largeur: CGFloat { 31 + CGFloat(min(pages == 0 ? 250 : pages, 900)) / 900 * 25 }
    var hauteur: CGFloat { 158 + CGFloat(hasard % 7) * 5 }
}

/// Le dos d'un livre. En France, le titre se lit de bas en haut.
struct Dos: View {
    @EnvironmentObject var store: Store
    @AppStorage("reliure") private var generale = Reliure.cuir
    let livre: Livre
    var body: some View {
        let style = livre.reliure ?? generale, w = livre.largeur, h = livre.hauteur
        let marge: CGFloat = style == .cuir ? 27 : (style == .toile ? 20 : 9)
        ZStack {
            fond(style, w, h)
            VStack(spacing: 1) {
                Text(livre.titre).font(.system(size: 12.5, weight: .semibold, design: .serif)).lineLimit(w > 46 ? 2 : 1)
                if !livre.auteur.isEmpty { Text(livre.auteur).font(.system(size: 9, design: .serif)).lineLimit(1).opacity(0.85) }
            }
            .minimumScaleFactor(0.72).multilineTextAlignment(.center)
            .foregroundStyle(style == .cuir || style == .toile ? Color(hex: 0xF0CC86) : .white)
            .shadow(color: .black.opacity(0.55), radius: 0.5, y: 0.5)
            .frame(width: h - marge * 2, height: w - 5)
            .rotationEffect(.degrees(-90))
            .frame(width: w, height: h)
            if livre.statut == .lu {
                Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 14, height: 20, alignment: .center)
                    .background(Color.ruban, in: UnevenRoundedRectangle(bottomLeadingRadius: 3, bottomTrailingRadius: 3))
                    .frame(height: h, alignment: .top)
            }
        }
        .frame(width: w, height: h)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: 3))
        .shadow(color: .black.opacity(0.5), radius: 2, x: 1.5)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func fond(_ s: Reliure, _ w: CGFloat, _ h: CGFloat) -> some View {
        let teinte = Teintes.de(livre)
        ZStack {
            if s == .couverture, let i = store.image(livre.id) {
                Image(uiImage: i).resizable().scaledToFill().frame(width: w, height: h, alignment: .leading).clipped()
                Color.black.opacity(0.42)
            } else { teinte }
            if s == .toile {
                Canvas { c, t in
                    for x in stride(from: 0.0, to: t.width, by: 2) { c.fill(Path(CGRect(x: x, y: 0, width: 0.6, height: t.height)), with: .color(.white.opacity(0.09))) }
                    for y in stride(from: 0.0, to: t.height, by: 2) { c.fill(Path(CGRect(x: 0, y: y, width: t.width, height: 0.6)), with: .color(.black.opacity(0.16))) }
                }
                VStack { filet; Spacer(); filet }.padding(.vertical, 12)
            }
            if s == .cuir {
                VStack(spacing: 0) {
                    nerf.padding(.top, 9); nerf.padding(.top, 9); Spacer(); nerf.padding(.bottom, 9); nerf.padding(.bottom, 9)
                }
            }
            if s != .texte {
                // Arrondi du dos : bords dans l'ombre, reflet au tiers.
                LinearGradient(stops: [.init(color: .black.opacity(0.5), location: 0), .init(color: .white.opacity(0.16), location: 0.3),
                                       .init(color: .clear, location: 0.6), .init(color: .black.opacity(0.5), location: 1)], startPoint: .leading, endPoint: .trailing)
            }
        }
    }
    private var filet: some View { VStack(spacing: 2) { Color.laiton.frame(height: 1.4); Color.laiton.frame(height: 0.6) }.opacity(0.85) }
    private var nerf: some View {
        VStack(spacing: 0) { Color.laiton.opacity(0.85).frame(height: 0.8); Color.white.opacity(0.2).frame(height: 1.5); Color.black.opacity(0.35).frame(height: 1.7); Color.laiton.opacity(0.85).frame(height: 0.8) }
    }
}

struct Rayon: Identifiable { let id: String; let nom: String; let livres: [Livre] }

/// Des étagères : une plaque de laiton par rayon, puis autant de planches qu'il en faut.
struct Etageres: View {
    let rayons: [Rayon]
    let largeur: CGFloat
    let ouvrir: (Livre) -> Void
    var body: some View {
        LazyVStack(spacing: 22) {
            ForEach(rayons) { r in
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text(r.nom).font(.system(.headline, design: .serif)).foregroundStyle(Color(hex: 0x2B1A0C)).lineLimit(1)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(LinearGradient(colors: [Color(hex: 0xF0CF8C), Color(hex: 0xC2934A)], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 4))
                        Spacer()
                        Text(r.livres.count == 1 ? "1 livre" : "\(r.livres.count) livres").font(.subheadline).foregroundStyle(Color.papier.opacity(0.75))
                    }
                    .padding(.bottom, 10)
                    let lignes = decouper(r.livres, largeur - 20)
                    ForEach(lignes.indices, id: \.self) { i in ligne(lignes[i]) }
                }
            }
        }
    }

    private func ligne(_ livres: [Livre]) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(livres) { l in
                    Button { ouvrir(l) } label: { Dos(livre: l) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(l.titre), \(l.auteur), \(l.statut.nom)").accessibilityIdentifier("dos")
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.top, 16)
            .background(LinearGradient(colors: [.black, .niche, Color(hex: 0x2A190F)], startPoint: .top, endPoint: .bottom))
            LinearGradient(colors: [.plancheClaire, .planche, Color(hex: 0x40250F)], startPoint: .top, endPoint: .bottom).frame(height: 13)
                .shadow(color: .black.opacity(0.6), radius: 5, y: 4)
        }
        .overlay(alignment: .leading) { Color.planche.frame(width: 5) }
        .overlay(alignment: .trailing) { Color.planche.frame(width: 5) }
    }

    private func decouper(_ livres: [Livre], _ place: CGFloat) -> [[Livre]] {
        var out: [[Livre]] = [], x: CGFloat = 0
        for l in livres {
            if out.isEmpty || x + l.largeur > place { out.append([]); x = 0 }
            out[out.count - 1].append(l); x += l.largeur + 1.5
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
            if let i = store.image(livre.id) {
                Image(uiImage: i).resizable().scaledToFill()
            } else {
                ZStack {
                    Teintes.de(livre)
                    RoundedRectangle(cornerRadius: 2).stroke(Color.laiton.opacity(0.8), lineWidth: 1).padding(largeur * 0.07)
                    VStack(spacing: largeur * 0.05) {
                        Text(livre.titre).font(.system(size: largeur * 0.12, weight: .semibold, design: .serif)).lineLimit(5)
                        Text(livre.auteur).font(.system(size: largeur * 0.08, design: .serif)).lineLimit(2).opacity(0.85)
                    }
                    .minimumScaleFactor(0.6).multilineTextAlignment(.center).foregroundStyle(Color(hex: 0xF0CC86)).padding(largeur * 0.13)
                }
            }
        }
        .frame(width: largeur, height: largeur * 1.5).clipShape(RoundedRectangle(cornerRadius: 4))
        .shadow(color: .black.opacity(0.5), radius: 6, x: 2, y: 4)
        .accessibilityHidden(true)
    }
}
