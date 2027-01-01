import SwiftUI

/// Tout ce qui est dessiné : meubles, étagères et livres, avec leurs positions.
struct Piece: Equatable {
    struct Element: Equatable, Identifiable {
        var meuble: Meuble
        var etages: [Planche]
        var cadre: CGRect
        /// Position des livres dans la pièce, étagère par étagère.
        var livres: [[CGRect]]
        var id: UUID { meuble.id }
    }
    var elements: [Element]
    var livres: [UUID: Livre]
    /// Où deux meubles accrochés se touchent.
    var joints: [CGRect]
    var tout: CGRect { elements.map(\.cadre).reduce(CGRect.null) { $0.union($1) } }

    @MainActor init(_ store: Store, brouillon: Meuble?) {
        let parId = store.parId
        livres = parId
        var t = store.meubles
        if let b = brouillon, let i = t.firstIndex(where: { $0.id == b.id }) { t[i] = b; t = store.assembler(t, ancre: b.id, parId) }
        let cadres = Dictionary(t.map { ($0.id, store.cadre($0, parId)) }, uniquingKeysWith: { a, _ in a })
        joints = store.liens.compactMap { k in
            guard let a = cadres[k.a], let b = cadres[k.b] else { return nil }
            let y = max(a.minY, b.minY); return CGRect(x: a.maxX, y: y, width: 0, height: min(a.maxY, b.maxY) - y)
        }
        elements = t.map { m in
            let e = store.etages(m.id), c = store.cadre(m, parId)
            let r = e.enumerated().map { i, p -> [CGRect] in
                var x = c.minX + Meuble.cote + Meuble.marge
                let sol = c.minY + Meuble.haut + Double(i + 1) * Meuble.etage - Meuble.planche
                return p.places.map { q in
                    let w = store.largeur(q, parId), h = q.livre.flatMap { parId[$0] }.map { Double($0.hauteur) } ?? 158
                    defer { x += w + Meuble.joint }
                    return CGRect(x: x, y: sol - h, width: w, height: h)
                }
            }
            return Element(meuble: m, etages: e, cadre: c, livres: r)
        }
    }

    /// Le livre sous un point, avec un peu de tolérance au-dessus des petits livres.
    func livre(_ p: CGPoint) -> (Int, Int, Int)? {
        for (a, e) in elements.enumerated() where e.cadre.contains(p) {
            for (b, r) in e.livres.enumerated() { for (c, q) in r.enumerated() where q.insetBy(dx: -Meuble.joint / 2, dy: -6).contains(p) { return (a, b, c) } }
        }
        return nil
    }

    struct Cible: Equatable { var planche: UUID, rang: Int, trait: CGRect }
    /// Où un livre lâché ici irait se ranger.
    func cible(_ p: CGPoint) -> Cible? {
        guard let e = elements.first(where: { $0.cadre.contains(p) }) ?? elements.first(where: { $0.cadre.insetBy(dx: -24, dy: -40).contains(p) }), !e.etages.isEmpty else { return nil }
        let i = min(max(Int((p.y - e.cadre.minY - Meuble.haut) / Meuble.etage), 0), e.etages.count - 1), r = e.livres[i]
        let k = r.firstIndex { $0.midX > p.x } ?? r.count
        let x = k < r.count ? r[k].minX - Meuble.joint / 2 : (r.last.map { $0.maxX + Meuble.joint / 2 } ?? e.cadre.minX + Meuble.cote + Meuble.marge)
        let sol = e.cadre.minY + Meuble.haut + Double(i + 1) * Meuble.etage - Meuble.planche
        return Cible(planche: e.etages[i].id, rang: k, trait: CGRect(x: x, y: sol - 185, width: 0, height: 185))
    }
}

private func teinte(_ h: Int, _ vers: Double = 0) -> Color {
    // vers > 0 : plus clair ; vers < 0 : plus foncé.
    func c(_ s: Int) -> Double { let v = Double(h >> s & 255) / 255; return vers >= 0 ? v + (1 - v) * vers : v * (1 + vers) }
    return Color(red: c(16), green: c(8), blue: c(0))
}

/// Le contenu de la pièce, redessiné seulement quand il change (pas à chaque mouvement de zoom).
private struct Monde: View, Equatable {
    let piece: Piece
    let trouves: Set<UUID>
    let cherche: Bool
    let enMain: UUID?
    let store: Store
    let ouvrir: (Place, UUID) -> Void
    static func == (a: Monde, b: Monde) -> Bool { a.piece == b.piece && a.trouves == b.trouves && a.cherche == b.cherche && a.enMain == b.enMain }

    var body: some View {
        let o = piece.tout.origin
        ZStack(alignment: .topLeading) {
            ForEach(piece.elements) { e in
                meuble(e).offset(x: e.cadre.minX - o.x, y: e.cadre.minY - o.y)
                ForEach(Array(e.etages.enumerated()), id: \.element.id) { i, p in
                    ForEach(Array(p.places.enumerated()), id: \.element.id) { k, q in
                        let r = e.livres[i][k], l = q.livre.flatMap { piece.livres[$0] }
                        Group { if let l { Dos(livre: l) } else { Inconnu(place: q, photo: q.photo ?? p.photo, taille: r.size) } }
                            .opacity(enMain == q.id ? 0.15 : cherche && !trouves.contains(q.id) ? 0.28 : 1)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(l?.titre ?? "Livre non reconnu").accessibilityIdentifier("place")
                            .accessibilityValue(store.ou(e.meuble, i, k)).accessibilityAddTraits(.isButton)
                            .accessibilityAction { ouvrir(q, p.id) }
                            .offset(x: r.minX - o.x, y: r.minY - o.y)
                    }
                }
            }
            ForEach(Array(piece.joints.enumerated()), id: \.offset) { _, j in
                ForEach([0.14, 0.82], id: \.self) { f in Ferrure().offset(x: j.minX - o.x - 21, y: j.minY - o.y + j.height * f) }
            }
        }
        .frame(width: max(1, piece.tout.width), height: max(1, piece.tout.height), alignment: .topLeading)
    }

    private func meuble(_ e: Piece.Element) -> some View {
        let c = e.meuble.couleur, w = e.cadre.width, h = e.cadre.height, clair = Teintes.claire([16, 8, 0].map { Double(c >> $0 & 255) / 255 })
        let pont = e.meuble.pont != nil
        return Canvas { g, _ in
            if pont {
                // Une planche seule, tenue à chaque bout par une équerre.
                for i in 0..<e.etages.count {
                    let y = Meuble.haut + Double(i + 1) * Meuble.etage - Meuble.planche
                    g.fill(Path(CGRect(x: 0, y: y, width: w, height: Meuble.planche)), with: .color(teinte(c)))
                    g.fill(Path(CGRect(x: 0, y: y, width: w, height: 2)), with: .color(teinte(c, 0.35)))
                    g.fill(Path(CGRect(x: 0, y: y + Meuble.planche - 2, width: w, height: 2)), with: .color(.black.opacity(0.18)))
                    for (x, s) in [(0.0, 1.0), (w, -1.0)] {
                        let haut = y - 34
                        g.fill(Path(CGRect(x: min(x, x + 5 * s), y: haut, width: 5, height: 34)), with: .color(Ferrure.acier))
                        g.fill(Path(CGRect(x: min(x, x + 34 * s), y: y - 4, width: 34, height: 4)), with: .color(Ferrure.acier))
                    }
                }
                return
            }
            g.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(teinte(c, -0.1)))
            for i in 0..<e.etages.count {
                let y = Meuble.haut + Double(i) * Meuble.etage
                let fond = CGRect(x: Meuble.cote, y: y, width: w - 2 * Meuble.cote, height: Meuble.etage - Meuble.planche)
                g.fill(Path(fond), with: .color(teinte(c, clair ? -0.13 : -0.28)))
                g.fill(Path(CGRect(x: fond.minX, y: y, width: fond.width, height: 16)), with: .linearGradient(Gradient(colors: [.black.opacity(0.16), .clear]), startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + 16)))
                let p = CGRect(x: Meuble.cote, y: y + Meuble.etage - Meuble.planche, width: fond.width, height: Meuble.planche)
                g.fill(Path(p), with: .color(teinte(c)))
                g.fill(Path(CGRect(x: p.minX, y: p.minY, width: p.width, height: 2)), with: .color(teinte(c, 0.35)))
            }
            for x in [0, w - Meuble.cote] { g.fill(Path(CGRect(x: x, y: 0, width: Meuble.cote, height: h)), with: .color(teinte(c, 0.06))) }
            g.fill(Path(CGRect(x: 0, y: 0, width: w, height: Meuble.haut)), with: .color(teinte(c, 0.14)))
            g.fill(Path(CGRect(x: 0, y: Meuble.haut - 1.5, width: w, height: 1.5)), with: .color(.black.opacity(0.14)))
        }
        .frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: pont ? 0 : 4)).shadow(color: Color.charbon.opacity(0.22), radius: 12, y: 9)
        .accessibilityElement().accessibilityLabel(pont ? "\(e.meuble.nom), entre deux meubles" : "\(e.meuble.nom), \(e.etages.count) étagères").accessibilityIdentifier(pont ? "pont" : "meuble")
    }
}

/// Le connecteur en métal entre deux meubles accrochés.
private struct Ferrure: View {
    static let acier = Color(hex: 0x6B7780)
    var body: some View {
        RoundedRectangle(cornerRadius: 4).fill(Self.acier).frame(width: 42, height: 16)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(.black.opacity(0.25), lineWidth: 1))
            .overlay(HStack(spacing: 16) { ForEach(0..<2, id: \.self) { _ in Circle().fill(Color(hex: 0xD5DBDF)).frame(width: 8, height: 8).overlay(Rectangle().fill(Self.acier).frame(width: 6, height: 1.4).rotationEffect(.degrees(35))) } })
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1).accessibilityElement().accessibilityLabel("Connecteur").accessibilityIdentifier("ferrure")
    }
}

/// Une tranche photographiée que l'appli n'a pas reconnue.
private struct Inconnu: View {
    @EnvironmentObject var store: Store
    let place: Place, photo: UUID?, taille: CGSize
    var body: some View {
        Group {
            if let photo, !place.cadre.isEmpty, let i = store.morceau(photo, place.rect) { Image(uiImage: i).resizable().scaledToFill() } else { Color.gris }
        }
        .frame(width: taille.width, height: taille.height).clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
        .overlay(alignment: .top) { Text("?").font(.dmFixe(12, .bold)).foregroundStyle(Color.charbon).frame(width: 18, height: 18).background(Color(hex: 0xD9C27A), in: Circle()).padding(.top, 3) }
    }
}

/// La bibliothèque entière : on la voit d'un coup, on zoome, on tire les meubles et on glisse les livres.
struct Bibliotheque: View {
    enum Action: Equatable { case rien, vue, droite(Double), gauche(Double), haut, meuble(CGSize), livre }
    struct Prise: Equatable { var livre: UUID?, place: Place?, planche: UUID? }
    struct Inconnue: Identifiable { var place: Place, planche: UUID; var id: UUID { place.id } }

    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var calme
    @AppStorage("plateau") private var plateau = true
    @AppStorage("parCouverture") private var faces = false
    let ouvrir: (Livre) -> Void

    @State private var texte = ""
    @State private var s = 0.6
    @State private var o = CGPoint.zero
    /// Vrai tant que l'on n'a pas zoomé : la vue d'ensemble suit les changements.
    @State private var auto = true
    @State private var ecran = CGRect.zero
    @State private var choisi: UUID?
    @State private var action = Action.rien
    @State private var brouillon: Meuble?
    @State private var doigt = CGPoint.zero
    @State private var prise: Prise?
    @State private var bouge = false
    @State private var photo: UUID?
    @State private var scan = false
    @State private var remplir: Meuble?
    @State private var relier: Meuble?
    @State private var corrige: Inconnue?
    @State private var menu: Inconnue?
    @State private var renommer = false
    @State private var nom = ""
    @State private var supprimer = false
    @State private var tri: Tri?
    @State private var voirPhoto: Inconnue?

    private func monde(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - o.x) / s, y: (p.y - o.y) / s) }
    private func aEcran(_ r: CGRect) -> CGRect { CGRect(x: r.minX * s + o.x, y: r.minY * s + o.y, width: r.width * s, height: r.height * s) }

    private func trouves(_ piece: Piece) -> Set<UUID> {
        let places = piece.elements.flatMap { $0.etages.flatMap(\.places) }
        if let l = store.localiser { return Set(places.filter { $0.livre == l }.map(\.id)) }
        let mots = texte.simple.split(separator: " "); guard texte.trimmingCharacters(in: .whitespaces).count >= 2 else { return [] }
        return Set(places.filter { p in
            let foin = (p.livre.flatMap { piece.livres[$0] }.map { "\($0.titre) \($0.auteur) \($0.isbn)" } ?? p.texte).simple
            return mots.allSatisfy { foin.contains($0) }
        }.map(\.id))
    }

    var body: some View {
        let piece = Piece(store, brouillon: brouillon), t = trouves(piece), cherche = store.localiser != nil || texte.trimmingCharacters(in: .whitespaces).count >= 2
        Group {
            if store.meubles.isEmpty { vide } else {
                VStack(spacing: 0) {
                    entete(piece, t, cherche)
                    toile(piece, t, cherche)
                    if let m = piece.elements.first(where: { $0.id == choisi }) { panneau(m) }
                    else if !cherche, !store.aRanger.isEmpty { reserve }
                }
                .overlay(alignment: .topLeading) { fantome(piece) }
                .coordinateSpace(name: "biblio")
            }
        }
        .onChange(of: store.localiser, initial: true) { _, l in if l != nil { texte = ""; choisi = nil; auto = true; ajuster() } }
        .fullScreenCover(isPresented: $scan) { ScanEtagere(meuble: choisi) { m in choisi = nil; _ = m; auto = true } }
        .sheet(item: $remplir) { m in Remplir(meuble: m) }
        .sheet(item: $relier) { m in Relier(meuble: m) { p in auto = true; if let p { choisi = p } } }
        .sheet(item: $corrige) { q in
            ChoixLivre(image: morceau(q), texte: q.place.texte) { c in
                var id: UUID
                switch c {
                case .livre(let l): id = l
                case .neuf(let t): let l = t.livre; store.garder(l); id = l.id; Task { await store.completer(l.id) }
                }
                // Le livre choisi quitte l'endroit où il était.
                for p in store.planches where p.places.contains(where: { $0.livre == id && $0.id != q.place.id }) { store.changerPlanche(p.id) { $0.places.removeAll { $0.livre == id && $0.id != q.place.id } } }
                store.changerPlanche(q.planche) { p in if let i = p.places.firstIndex(where: { $0.id == q.place.id }) { p.places[i].livre = id } }
            }
        }
        .sheet(item: $voirPhoto) { q in PhotoEtagere(place: q.place, photo: store.planches.first { $0.id == q.planche }?.photo) }
        .confirmationDialog(menu?.place.livre.flatMap(store.livre)?.titre ?? "Livre non reconnu", isPresented: .init(get: { menu != nil }, set: { if !$0 { menu = nil } }), titleVisibility: .visible, presenting: menu) { q in
            if let l = q.place.livre.flatMap(store.livre) { Button("Ouvrir la fiche") { ouvrir(l) } }
            Button(q.place.livre == nil ? "Dire quel livre c'est" : "Ce n'est pas ce livre") { corrige = q }
            if surPhoto(q) { Button("Voir sur la photo") { voirPhoto = q } }
            Button("Enlever de l'étagère", role: .destructive) { withAnimation { store.changerPlanche(q.planche) { $0.places.removeAll { $0.id == q.place.id } } } }
            Button("Annuler", role: .cancel) {}
        } message: { _ in Text("Pour le déplacer, garde le doigt dessus puis glisse-le.") }
        .confirmationDialog("Trier ce meuble ?", isPresented: .init(get: { tri != nil }, set: { if !$0 { tri = nil } }), titleVisibility: .visible, presenting: tri) { t in
            Button(t.nom) { if let c = choisi { withAnimation(calme ? nil : .snappy) { store.trier(c, t) } } }
            Button("Annuler", role: .cancel) {}
        } message: { _ in Text("L'ordre actuel de ses livres sera remplacé.") }
        .alert("Nom du meuble", isPresented: $renommer) {
            TextField("Nom", text: $nom)
            Button("Enregistrer") { let n = nom.trimmingCharacters(in: .whitespaces); if !n.isEmpty, let c = choisi { store.changerMeuble(c) { $0.nom = n } } }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog(store.meubles.first { $0.id == choisi }?.pont == nil ? "Supprimer ce meuble ?" : "Supprimer cette planche ?", isPresented: $supprimer, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { if let c = choisi { choisi = nil; store.supprimerMeuble(c); auto = true; ajuster() } }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Ses livres restent dans ta bibliothèque et redeviennent « à ranger ».") }
    }

    // MARK: Premier meuble

    private var vide: some View {
        ScrollView {
            VStack(spacing: 10) {
                Vide(icone: "books.vertical", titre: "Construis ta bibliothèque", texte: "Pose un meuble, allonge-le avec le doigt et range tes livres dedans. Ou photographie ta vraie bibliothèque : l'appli la recopie.")
                gros("Ajouter un meuble", "plus", Color.sapin, .white, ajouter).accessibilityIdentifier("premier-meuble")
                gros("Photographier ma bibliothèque", "camera.fill", Color.carte, .encre) { scan = true }.accessibilityIdentifier("photographier")
            }
            .frame(maxWidth: 480).padding(.horizontal, 24).padding(.top, 24).frame(maxWidth: .infinity)
        }
    }
    private func gros(_ t: String, _ i: String, _ fond: Color, _ encre: Color, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Label(t, systemImage: i).font(.dm(.headline, .semibold)).foregroundStyle(encre).frame(maxWidth: .infinity, minHeight: 52).background(fond, in: Capsule()) }.buttonStyle(.plain)
    }
    private func ajouter() {
        let id = store.ajouterMeuble(ecran: ecran.width > 0 ? ecran.size : CGSize(width: 390, height: 520))
        texte = ""; store.localiser = nil
        withAnimation(calme ? nil : .snappy) { choisi = id; auto = true; ajuster() }
    }

    // MARK: Barre du haut

    private func entete(_ piece: Piece, _ t: Set<UUID>, _ cherche: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.gris)
                    TextField("Où est mon livre ?", text: $texte).autocorrectionDisabled().submitLabel(.search).accessibilityIdentifier("ou")
                        .onChange(of: texte) { _, x in if !x.isEmpty { store.localiser = nil; choisi = nil } }
                    if cherche { Button { texte = ""; store.localiser = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.gris).frame(width: 36, height: 44) }.accessibilityLabel("Effacer") }
                }
                .padding(.leading, 14).padding(.trailing, 4).frame(minHeight: 46).background(Color.carte, in: Capsule())
                Menu {
                    Button(action: ajouter) { Label("Ajouter un meuble", systemImage: "plus.rectangle.portrait") }
                    Button { choisi = nil; scan = true } label: { Label("Photographier ma bibliothèque", systemImage: "camera") }
                } label: { Image(systemName: "plus").font(.system(size: 19, weight: .semibold)).foregroundStyle(.white).frame(width: 46, height: 46).background(Color.vert, in: Circle()) }
                .accessibilityLabel("Ajouter").accessibilityIdentifier("ajouter-meuble")
            }
            if cherche {
                HStack {
                    Text(resume(piece, t)).font(.dm(.subheadline, .semibold)).foregroundStyle(t.isEmpty ? Color.gris : Color.sapin).accessibilityIdentifier("resultat")
                    Spacer(minLength: 4)
                    if t.count == 1, let q = trouve(piece, t), surPhoto(q) {
                        Button { voirPhoto = q } label: { Label("Photo", systemImage: "photo").font(.dm(.subheadline, .semibold)).foregroundStyle(Color.encre).padding(.horizontal, 12).frame(minHeight: 36).background(Color.carte, in: Capsule()) }.accessibilityIdentifier("vue-photo")
                    }
                }.padding(.horizontal, 6)
            }
        }
        .buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 6)
    }

    private func trouve(_ piece: Piece, _ t: Set<UUID>) -> Inconnue? {
        for e in piece.elements { for p in e.etages { if let q = p.places.first(where: { t.contains($0.id) }) { return Inconnue(place: q, planche: p.id) } } }
        return nil
    }
    private func resume(_ piece: Piece, _ t: Set<UUID>) -> String {
        if t.count > 1 { return "\(t.count) livres clignotent" }
        for e in piece.elements { for (k, p) in e.etages.enumerated() { if let i = p.places.firstIndex(where: { t.contains($0.id) }) {
            return (store.localiser.flatMap(store.livre).map { "\($0.titre) : " } ?? "") + store.ou(e.meuble, k, i)
        } } }
        return "Ce livre n'est pas encore rangé ici"
    }
    private func surPhoto(_ q: Inconnue) -> Bool { q.place.photo == nil && !q.place.cadre.isEmpty && store.planches.first { $0.id == q.planche }?.photo != nil }
    private func morceau(_ q: Inconnue) -> UIImage? {
        guard !q.place.cadre.isEmpty, let f = q.place.photo ?? store.planches.first(where: { $0.id == q.planche })?.photo else { return nil }
        return store.morceau(f, q.place.rect)
    }

    // MARK: La pièce

    private func toile(_ piece: Piece, _ t: Set<UUID>, _ cherche: Bool) -> some View {
        let tout = piece.tout
        return GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Monde(piece: piece, trouves: t, cherche: cherche, enMain: bouge ? prise?.place?.id : nil, store: store) { q, p in toucher(Inconnue(place: q, planche: p)) }
                    .equatable()
                    .scaleEffect(s, anchor: .topLeading).offset(x: tout.minX * s + o.x, y: tout.minY * s + o.y)
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                Surface { gerer($0, piece) }.accessibilityHidden(true)
                ForEach(cadresTrouves(piece, t)) { c in Halo(r: aEcran(c.r)) }
                if let e = piece.elements.first(where: { $0.id == choisi }) { poignees(e); if action == .rien { maillons(e, piece) } }
                if bouge, let c = piece.cible(monde(pointe)) {
                    let r = aEcran(c.trait)
                    Capsule().fill(Color(hex: 0xFF8A00)).frame(width: 5, height: max(20, r.height)).offset(x: r.minX - 2.5, y: r.minY).allowsHitTesting(false)
                }
                if !auto {
                    Button { withAnimation(calme ? nil : .snappy) { auto = true; ajuster() } } label: {
                        Label("Tout voir", systemImage: "arrow.down.right.and.arrow.up.left").font(.dm(.subheadline, .semibold)).foregroundStyle(Color.encre).padding(.horizontal, 14).frame(minHeight: 42).background(Color.carte, in: Capsule()).shadow(color: Color.charbon.opacity(0.18), radius: 6, y: 3)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("tout-voir").padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading).clipped()
            .onChange(of: g.frame(in: .named("biblio")), initial: true) { _, r in ecran = r; ajuster() }
        }
        .background(Color.piece)
        .onChange(of: tout) { _, _ in if action == .rien { withAnimation(calme ? nil : .snappy) { ajuster() } } }
        .task(id: action != .rien) { await defiler() }
        .sensoryFeedback(.impact(weight: .medium), trigger: bouge) { _, n in n }
        .sensoryFeedback(.selection, trigger: brouillon.map { Int($0.largeur / 40) })
    }

    private struct Trouve: Identifiable { var id: UUID, r: CGRect }
    private func cadresTrouves(_ piece: Piece, _ t: Set<UUID>) -> [Trouve] {
        piece.elements.flatMap { e in e.etages.enumerated().flatMap { i, p in p.places.enumerated().compactMap { k, q in t.contains(q.id) ? Trouve(id: q.id, r: e.livres[i][k]) : nil } } }
    }

    /// Fait tenir toute la bibliothèque à l'écran.
    private func ajuster() {
        guard auto, ecran.width > 20, ecran.height > 20 else { return }
        let t = Piece(store, brouillon: nil).tout; guard !t.isNull else { return }
        let m = choisi == nil ? 16.0 : 30.0
        s = min((ecran.width - 2 * m) / t.width, (ecran.height - 2 * m) / t.height, 0.8)
        o = CGPoint(x: (ecran.width - t.width * s) / 2 - t.minX * s, y: (ecran.height - t.height * s) / 2 - t.minY * s)
    }

    private func zoomer(_ k: Double, _ p: CGPoint) {
        let n = min(max(s * k, 0.05), 2.2), w = monde(p)
        s = n; o = CGPoint(x: p.x - w.x * n, y: p.y - w.y * n); auto = false
    }

    // MARK: Poignées

    private func poignees(_ e: Piece.Element) -> some View {
        let r = aEcran(e.cadre)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5).stroke(Color.sapin, lineWidth: 2.5).frame(width: r.width + 6, height: r.height + 6).offset(x: r.minX - 3, y: r.minY - 3)
            poignee("chevron.compact.right", 22, 60, "poignee-droite", "Allonger à droite").offset(x: r.maxX - 8, y: r.midY - 30).accessibilityAdjustableAction { d in allonger(e, d) }
            poignee("chevron.compact.left", 22, 60, "poignee-gauche", "Allonger à gauche").offset(x: r.minX - 14, y: r.midY - 30).accessibilityAdjustableAction { d in allonger(e, d) }
            poignee("chevron.compact.up", 60, 22, "poignee-haut", "Ajouter des étagères").offset(x: r.midX - 30, y: r.minY - 14).accessibilityAdjustableAction { d in if d == .increment { store.ajouterEtage(e.id) } else { store.retirerEtage(e.id) } }
            if let b = brouillon, action != .rien {
                if case .meuble = action {} else {
                    Text("Environ \(max(1, Int((max(b.largeur, e.cadre.width) - 36) / 40))) livres par étagère").font(.dm(.subheadline, .semibold)).foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 7).background(Color.nuit, in: Capsule())
                        .fixedSize().position(x: ecran.width / 2, y: 24)
                }
            }
        }
        .allowsHitTesting(false)
    }
    private func poignee(_ i: String, _ w: Double, _ h: Double, _ id: String, _ nom: String) -> some View {
        Capsule().fill(Color.vert).frame(width: w, height: h).overlay(Image(systemName: i).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)).overlay(Capsule().stroke(.white, lineWidth: 2))
            .accessibilityElement().accessibilityIdentifier(id).accessibilityLabel(nom)
    }
    private func allonger(_ e: Piece.Element, _ d: AccessibilityAdjustmentDirection) { store.changerMeuble(e.id) { $0.largeur = max(140, e.cadre.width + (d == .increment ? 40 : -40)) } }

    /// Entre le meuble choisi et un voisin tout proche : accrocher ou décrocher d'un toucher.
    private func maillons(_ e: Piece.Element, _ piece: Piece) -> some View {
        let v = e.meuble.pont != nil ? [] : piece.elements.filter { q in
            guard q.id != e.id, q.meuble.pont == nil, min(q.cadre.maxY, e.cadre.maxY) - max(q.cadre.minY, e.cadre.minY) > 60 else { return false }
            return abs(q.cadre.minX - e.cadre.maxX) < 40 || abs(e.cadre.minX - q.cadre.maxX) < 40
        }
        return ForEach(v) { q in
            let lie = store.accroches(e.id, q.id), a = e.cadre.midX < q.cadre.midX ? (e, q) : (q, e)
            let p = aEcran(CGRect(x: (a.0.cadre.maxX + a.1.cadre.minX) / 2, y: min(e.cadre.maxY, q.cadre.maxY), width: 0, height: 0))
            Button { withAnimation(calme ? nil : .snappy) { if lie { store.decrocher(e.id, q.id) } else { store.relier(e.id, q.id, planche: false) } } } label: {
                Image(systemName: "link").font(.system(size: 17, weight: .bold)).foregroundStyle(lie ? .white : Color.encre).frame(width: 44, height: 44)
                    .background(lie ? Color(hex: 0xB4583C) : Color.carte, in: Circle()).shadow(color: Color.charbon.opacity(0.3), radius: 5, y: 2)
            }
            .buttonStyle(.plain).accessibilityLabel(lie ? "Décrocher de \(q.meuble.nom)" : "Accrocher à \(q.meuble.nom)").accessibilityIdentifier("maillon")
            .position(x: p.minX, y: min(p.minY - 4, ecran.height - 26))
        }
    }

    // MARK: Gestes

    /// Le livre tenu est dessiné au-dessus du doigt : c'est son milieu qui vise l'étagère.
    private var pointe: CGPoint { CGPoint(x: doigt.x, y: doigt.y - 34) }

    private func gerer(_ g: Surface.Geste, _ piece: Piece) {
        switch g {
        case .touche(let p): touche(p, piece)
        case .debut(let p, let n):
            doigt = p
            guard n == 1, let e = piece.elements.first(where: { $0.id == choisi }) else { action = .vue; return }
            let r = aEcran(e.cadre), m = e.meuble
            brouillon = m; brouillon!.largeur = e.cadre.width
            if abs(p.y - r.minY) < 30, abs(p.x - r.midX) < 60 { action = .haut; brouillon = nil }
            else if abs(p.x - r.maxX) < 34, p.y > r.minY - 20, p.y < r.maxY + 20 { action = .droite(p.x - r.maxX) }
            else if abs(p.x - r.minX) < 34, p.y > r.minY - 20, p.y < r.maxY + 20 { action = .gauche(p.x - r.minX) }
            else if r.contains(p) { action = .meuble(CGSize(width: p.x - r.minX, height: p.y - r.maxY)) }
            else { action = .vue; brouillon = nil }
        case .bouge(let p, let d, let n):
            if action == .vue || n > 1 { if action == .vue { o.x += d.width; o.y += d.height; auto = false } } else { doigt = p; suivre() }
        case .fin: finir()
        case .pince(let k, let c): if action == .rien || action == .vue { zoomer(k, c) }
        case .tenu(let p):
            guard let (a, b, c) = piece.livre(monde(p)) else { return }
            let e = piece.elements[a], q = e.etages[b].places[c]
            saisir(Prise(livre: q.livre, place: q, planche: e.etages[b].id), p)
        case .glisse(let p): glisser(p)
        case .lache: lacher()
        }
    }

    private func saisir(_ p: Prise, _ ou: CGPoint) { choisi = nil; prise = p; doigt = ou; depart = ou; bouge = p.place == nil; action = .livre }
    @State private var depart = CGPoint.zero
    private func glisser(_ p: CGPoint) {
        guard prise != nil else { return }
        doigt = p
        if !bouge, hypot(p.x - depart.x, p.y - depart.y) > 9 { bouge = true }
    }
    private func lacher() {
        defer { prise = nil; bouge = false; action = .rien }
        guard let p = prise else { return }
        guard bouge else { if let q = p.place, let n = p.planche { menu = Inconnue(place: q, planche: n) }; return }
        guard CGRect(origin: .zero, size: ecran.size).insetBy(dx: 0, dy: -30).contains(pointe), let c = Piece(store, brouillon: nil).cible(monde(pointe)) else { return }
        withAnimation(calme ? nil : .snappy) { store.poser(p.livre, place: p.place, sur: c.planche, c.rang) }
    }

    /// Applique la position du doigt au geste en cours.
    private func suivre() {
        guard let c = choisi, let m = store.meubles.first(where: { $0.id == c }) else { return }
        let p = monde(doigt), mini = max(140, store.besoin(c, store.parId))
        switch action {
        case .droite(let d): brouillon?.largeur = max(mini, p.x - d / s - m.x)
        case .gauche(let d):
            let droite = m.x + max(m.largeur, mini), x = min(p.x - d / s, droite - mini)
            brouillon?.x = x; brouillon?.largeur = droite - x
        case .meuble(let d):
            if let q = m.pont {
                // Une planche ne glisse que de haut en bas, et s'aligne sur les étagères des meubles.
                let l = store.parId, h = store.meubles.filter { $0.id == q.a || $0.id == q.b }.map { store.cadre($0, l).height }.max() ?? 0
                var n = min(max(m.sol - (p.y - d.height / s), 0), max(0, h - 30)); let cran = (n / Meuble.etage).rounded() * Meuble.etage
                if abs(n - cran) < 26 { n = cran }
                brouillon?.pont?.hauteur = n; brouillon?.bas = m.sol - n
            } else { brouillon?.x = p.x - d.width / s; brouillon?.bas = p.y - d.height / s }
        case .haut:
            let n = min(max(Int(((m.bas - p.y - Meuble.haut - Meuble.socle) / Meuble.etage).rounded()), 1), 12), e = store.etages(c).count
            if n > e { withAnimation(calme ? nil : .snappy) { store.ajouterEtage(c) } } else if n < e { withAnimation(calme ? nil : .snappy) { _ = store.retirerEtage(c) } }
        default: break
        }
    }

    private func finir() {
        if let b = brouillon, let c = choisi {
            withAnimation(calme ? nil : .snappy) {
                if case .meuble = action, b.pont == nil { store.deposer(c, x: b.x, bas: b.bas) } else { store.changerMeuble(c) { $0.x = b.x; $0.largeur = b.largeur; $0.bas = b.bas; $0.pont = b.pont } }
                brouillon = nil
            }
        }
        let large = action != .vue
        brouillon = nil; action = .rien
        if large { withAnimation(calme ? nil : .snappy) { ajuster() } }
    }

    /// Près du bord de l'écran, la vue avance toute seule : on peut allonger un meuble autant qu'on veut.
    private func defiler() async {
        while !Task.isCancelled, action != .rien {
            try? await Task.sleep(for: .milliseconds(16))
            if action == .vue || action == .rien || (action == .livre && (!bouge || auto)) { continue }
            func pousse(_ v: Double, _ max: Double) -> Double { v < 40 ? 7 : v > max - 40 ? -7 : 0 }
            var dx = pousse(doigt.x, ecran.width), dy = pousse(doigt.y, ecran.height)
            switch action { case .droite: dx = min(dx, 0); dy = 0; case .gauche: dx = max(dx, 0); dy = 0; case .haut: dx = 0; dy = max(dy, 0) * 0.4; default: break }
            if dx != 0 || dy != 0 { o.x += dx; o.y += dy; suivre() }
        }
    }

    private func touche(_ p: CGPoint, _ piece: Piece) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let w = monde(p)
        if choisi == nil, let (a, b, c) = piece.livre(w) {
            // Trop petit pour viser juste : on s'approche d'abord.
            if s < 0.3 { withAnimation(calme ? nil : .snappy) { zoomer(0.75 / s, p) }; return }
            let e = piece.elements[a]; toucher(Inconnue(place: e.etages[b].places[c], planche: e.etages[b].id)); return
        }
        let m = (piece.elements.first { $0.cadre.contains(w) } ?? piece.elements.first { $0.cadre.insetBy(dx: -8, dy: -8).contains(w) })?.id
        withAnimation(calme ? nil : .snappy) { choisi = m == choisi ? nil : m; if m != nil { texte = ""; store.localiser = nil } }
    }
    private func toucher(_ q: Inconnue) { if let l = q.place.livre.flatMap(store.livre) { ouvrir(l) } else { corrige = q } }

    // MARK: Livre tenu

    @ViewBuilder private func fantome(_ piece: Piece) -> some View {
        if bouge, let p = prise {
            let k = min(max(s, 0.55), 1)
            Group { if let l = p.livre.flatMap({ piece.livres[$0] }) { Dos(livre: l) } else if let q = p.place { Inconnu(place: q, photo: q.photo ?? store.planches.first { $0.id == p.planche }?.photo, taille: CGSize(width: 34, height: 158)) } }
                .scaleEffect(k).rotationEffect(.degrees(3)).shadow(color: .black.opacity(0.35), radius: 10, y: 8)
                .position(x: pointe.x + ecran.minX, y: pointe.y + ecran.minY).allowsHitTesting(false)
        }
    }

    // MARK: Livres à ranger

    private var reserve: some View {
        let l = store.aRanger
        return VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(calme ? nil : .snappy) { plateau.toggle() } } label: {
                HStack(spacing: 6) {
                    Text("À ranger").font(.dm(.headline, .semibold)); Text("\(l.count)").foregroundStyle(Color.gris)
                    Spacer()
                    Image(systemName: plateau ? "chevron.down" : "chevron.up").foregroundStyle(Color.gris)
                }.frame(minHeight: 40).contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 18).accessibilityIdentifier("a-ranger")
            if plateau {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .bottom, spacing: 4) {
                        ForEach(l) { x in
                            let v = UserDefaults.standard.object(forKey: "vraiesTranches") as? Bool ?? true, w = max(24, x.largeur(v, faces) * 0.52)
                            Dos(livre: x).scaleEffect(0.52, anchor: .bottom).frame(width: w, height: 96, alignment: .bottom)
                                .overlay(Saisie(touche: { ouvrir(x) }, tenu: { saisir(Prise(livre: x.id), local($0)) }, glisse: { glisser(local($0)) }, lache: lacher))
                                .accessibilityElement(children: .ignore).accessibilityLabel("\(x.titre), à ranger").accessibilityIdentifier("attente").accessibilityAddTraits(.isButton).accessibilityAction { ouvrir(x) }
                        }
                    }.padding(.horizontal, 18)
                }.frame(height: 98)
                Text("Garde le doigt sur un livre, puis glisse-le sur une étagère.").font(.dm(.caption)).foregroundStyle(Color.gris).padding(.horizontal, 18)
            }
        }
        .foregroundStyle(Color.encre).padding(.vertical, 6).background(Color.brume)
        .background(GeometryReader { g in Color.clear.onChange(of: g.frame(in: .global).minY - g.frame(in: .named("biblio")).minY, initial: true) { _, y in decalage = y } })
    }
    /// Décalage entre la fenêtre et cet écran.
    @State private var decalage = 0.0
    private func local(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - ecran.minX, y: p.y - decalage - ecran.minY) }

    // MARK: Réglages du meuble choisi

    private func panneau(_ e: Piece.Element) -> some View {
        let n = e.etages.reduce(0) { $0 + $1.places.count }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { nom = e.meuble.nom; renommer = true } label: { HStack(spacing: 7) { Text(e.meuble.nom).font(.dm(.headline, .semibold)).lineLimit(1); Image(systemName: "pencil").foregroundStyle(Color.sapin) }.frame(minHeight: 40) }.accessibilityIdentifier("nom-meuble")
                Text("\(n) livre\(n > 1 ? "s" : "")").font(.dm(.subheadline)).foregroundStyle(Color.gris)
                Spacer()
                Menu { ForEach(Tri.allCases) { t in Button(t.nom) { tri = t } } } label: { Image(systemName: "arrow.up.arrow.down").foregroundStyle(Color.sapin).frame(width: 44, height: 40) }
                    .disabled(n < 2).opacity(n < 2 ? 0.4 : 1).accessibilityLabel("Trier les livres").accessibilityIdentifier("trier-meuble")
                Button { supprimer = true } label: { Image(systemName: "trash").foregroundStyle(Color.rouille).frame(width: 44, height: 40) }.accessibilityLabel(e.meuble.pont == nil ? "Supprimer le meuble" : "Supprimer la planche")
                Button { withAnimation(calme ? nil : .snappy) { choisi = nil; ajuster() } } label: { Text("OK").font(.dm(.headline, .semibold)).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 40).background(Color.vert, in: Capsule()) }.accessibilityIdentifier("meuble-ok")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Meuble.couleurs, id: \.1) { c in
                        Button { store.changerMeuble(e.id) { $0.couleur = c.1 } } label: {
                            Circle().fill(teinte(c.1)).overlay(Circle().stroke(e.meuble.couleur == c.1 ? Color.encre : Color.encre.opacity(0.2), lineWidth: e.meuble.couleur == c.1 ? 3 : 1)).frame(width: 34, height: 34).frame(width: 40, height: 44)
                        }.accessibilityLabel("Couleur \(c.0)").accessibilityAddTraits(e.meuble.couleur == c.1 ? .isSelected : [])
                    }
                    ColorPicker("Autre couleur", selection: .init(get: { teinte(e.meuble.couleur) }, set: { c in
                        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
                        func q(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
                        store.changerMeuble(e.id) { $0.couleur = q(r) << 16 | q(g) << 8 | q(b) }
                    }), supportsOpacity: false).labelsHidden().frame(width: 44, height: 44)
                }.padding(.horizontal, 16)
            }.padding(.horizontal, -16)
            HStack(spacing: 8) {
                outil("Étagère", "plus") { store.ajouterEtage(e.id) }
                outil("Étagère", "minus", actif: e.etages.count > 1 && e.etages.first?.places.isEmpty == true) { store.retirerEtage(e.id) }
                outil("Remplir", "books.vertical") { remplir = e.meuble }
                outil("Photo", "camera") { scan = true }
                if e.meuble.pont == nil { outil("Relier", "link", actif: store.meubles.filter { $0.pont == nil }.count > 1) { relier = e.meuble } }
            }
            Text(e.meuble.pont == nil ? "Tire sur les bords pour l'allonger, sur le haut pour ajouter des étagères, au milieu pour le déplacer." : "Glisse la planche vers le haut ou le bas. Tire sur les bords pour écarter les deux meubles.").font(.dm(.caption)).foregroundStyle(Color.gris)
        }
        .buttonStyle(.plain).foregroundStyle(Color.encre).padding(.horizontal, 16).padding(.vertical, 10).background(Color.carte)
    }
    private func outil(_ t: String, _ i: String, actif: Bool = true, _ f: @escaping () -> Void) -> some View {
        Button { withAnimation(calme ? nil : .snappy) { f() } } label: {
            VStack(spacing: 4) { Image(systemName: i).font(.system(size: 17, weight: .semibold)).frame(height: 20); Text(t).font(.dm(.caption, .semibold)).lineLimit(1).minimumScaleFactor(0.8) }
                .frame(maxWidth: .infinity, minHeight: 54).background(Color.brume, in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
        }.disabled(!actif).opacity(actif ? 1 : 0.4).accessibilityLabel(i == "plus" ? "Ajouter une étagère" : i == "minus" ? "Enlever l'étagère du haut" : t)
    }
}

/// Le clignotement, dessiné à la taille de l'écran pour rester visible même vu de loin.
private struct Halo: View {
    @Environment(\.accessibilityReduceMotion) private var calme
    let r: CGRect
    private let couleur = Color(hex: 0xFF8A00)
    var body: some View {
        let w = max(r.width, 10) + 8, h = max(r.height, 20) + 8
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calme)) { t in
            let f = calme ? 1 : 0.5 + 0.5 * sin(t.date.timeIntervalSinceReferenceDate * 7)
            RoundedRectangle(cornerRadius: 5).fill(couleur.opacity(0.4 * f))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(couleur, lineWidth: 4).opacity(0.25 + 0.75 * f))
                .shadow(color: couleur.opacity(f), radius: 10)
        }
        .frame(width: w, height: h).offset(x: r.midX - w / 2, y: r.midY - h / 2).allowsHitTesting(false)
        .accessibilityElement().accessibilityLabel("Livre trouvé").accessibilityIdentifier("clignote")
    }
}

/// Choisir plusieurs livres à ranger d'un coup dans un meuble.
private struct Remplir: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var fermer
    let meuble: Meuble
    @State private var coches: Set<UUID> = []
    @State private var categorie: UUID?
    @State private var q = ""
    var body: some View {
        let tous = store.aRanger, mots = q.simple.split(separator: " ")
        let l = tous.filter { x in (categorie == nil || x.categorie == categorie) && mots.allSatisfy { "\(x.titre) \(x.auteur)".simple.contains($0) } }
        NavigationStack {
            List {
                if tous.isEmpty { Vide(icone: "checkmark.circle", titre: "Tout est rangé", texte: "Aucun livre en attente.").listRowBackground(Color.clear) } else {
                    Section {
                        Picker("Catégorie", selection: $categorie) { Text("Toutes").tag(UUID?.none); ForEach(store.d.categories) { Text($0.nom).tag(UUID?.some($0.id)) } }
                        Button(l.allSatisfy { coches.contains($0.id) } ? "Tout décocher" : "Tout cocher (\(l.count))") {
                            if l.allSatisfy({ coches.contains($0.id) }) { coches.subtract(l.map(\.id)) } else { coches.formUnion(l.map(\.id)) }
                        }.accessibilityIdentifier("tout-cocher")
                    }.listRowBackground(Color.carte)
                    ForEach(l) { x in
                        Button { if !coches.insert(x.id).inserted { coches.remove(x.id) } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: coches.contains(x.id) ? "checkmark.circle.fill" : "circle").font(.system(size: 24)).foregroundStyle(coches.contains(x.id) ? Color.sapin : Color.gris)
                                VStack(alignment: .leading) { Text(x.titre).font(.dm(.body, .semibold)).lineLimit(2); Text(x.auteur).font(.dm(.subheadline)).foregroundStyle(Color.gris).lineLimit(1) }
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).listRowBackground(Color.carte).accessibilityAddTraits(coches.contains(x.id) ? .isSelected : [])
                    }
                }
            }
            .foregroundStyle(Color.encre).scrollContentBackground(.hidden).background(Fond()).navigationTitle("Remplir \(meuble.nom)").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $q, prompt: "Titre, auteur").autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
                ToolbarItem(placement: .confirmationAction) { Button("Ranger (\(coches.count))") { store.remplir(meuble.id, tous.map(\.id).filter(coches.contains)); fermer() }.disabled(coches.isEmpty).accessibilityIdentifier("ranger-choix") }
            }
        }
    }
}

/// Accrocher un meuble à un autre, ou poser une planche entre les deux.
private struct Relier: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var fermer
    let meuble: Meuble
    /// Reçoit la planche créée, s'il y en a une.
    let fini: (UUID?) -> Void
    var body: some View {
        NavigationStack {
            List {
                ForEach(store.meubles.filter { $0.id != meuble.id && $0.pont == nil }) { m in
                    Section {
                        if let p = store.pont(meuble.id, m.id) {
                            ligne("Modifier la planche", "slider.horizontal.3", "\(p.nom) les relie déjà.") { fini(p.id) }
                            ligne("Retirer la planche", "minus.circle", "Ses livres redeviennent « à ranger ».") { store.supprimerMeuble(p.id); fini(nil) }
                        } else if store.accroches(meuble.id, m.id) {
                            ligne("Décrocher", "link", "Ils se déplaceront à nouveau séparément.") { store.decrocher(meuble.id, m.id); fini(nil) }
                            ligne("Poser une planche entre les deux", "rectangle.split.3x1", "Les meubles s'écartent pour lui faire de la place.") { fini(store.relier(meuble.id, m.id, planche: true)) }
                        } else if store.ensemble(meuble.id).contains(m.id) {
                            Text("Déjà relié, par un autre meuble.").foregroundStyle(Color.gris)
                        } else {
                            ligne("Accrocher", "link", "Bord à bord, ils se déplacent d'un seul bloc.") { store.relier(meuble.id, m.id, planche: false); fini(nil) }
                            ligne("Poser une planche entre les deux", "rectangle.split.3x1", "Une étagère de plus, tenue par les deux meubles.") { fini(store.relier(meuble.id, m.id, planche: true)) }
                        }
                    } header: { Text("Avec \(m.nom)").font(.dm(.headline, .semibold)).foregroundStyle(Color.sapin).textCase(nil) }
                    .listRowBackground(Color.carte)
                }
            }
            .foregroundStyle(Color.encre).scrollContentBackground(.hidden).background(Fond()).navigationTitle("Relier \(meuble.nom)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer") { fermer() } } }
        }
        .presentationDetents([.medium, .large])
    }
    private func ligne(_ t: String, _ i: String, _ d: String, _ f: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { f() }; fermer() } label: {
            HStack(spacing: 14) {
                Image(systemName: i).font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.sapin).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) { Text(t).font(.dm(.body, .semibold)); Text(d).font(.dm(.subheadline)).foregroundStyle(Color.gris) }
                Spacer(minLength: 0)
            }.padding(.vertical, 4).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// L'étagère telle que photographiée, avec le livre qui clignote.
private struct PhotoEtagere: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var fermer
    let place: Place, photo: UUID?
    var body: some View {
        let z = CGRect(x: 0, y: max(0, place.rect.minY - 0.02), width: 1, height: min(1, place.rect.height + 0.04))
        NavigationStack {
            GeometryReader { g in
                if let photo, let i = store.morceau(photo, z.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))) {
                    let h = min(g.size.height - 20, 460), w = h * i.size.width / max(i.size.height, 1), zone = z.intersection(CGRect(x: 0, y: 0, width: 1, height: 1)), forme = Penche(place: place, zone: zone)
                    ScrollViewReader { v in
                        ScrollView(.horizontal) {
                            ZStack(alignment: .topLeading) {
                                Image(uiImage: i).resizable().frame(width: w, height: h)
                                Color.black.opacity(0.45).frame(width: w, height: h)
                                Image(uiImage: i).resizable().frame(width: w, height: h).clipShape(forme)
                                Lueur(forme: forme).frame(width: w, height: h)
                                HStack(spacing: 0) { Color.clear.frame(width: max(0, place.rect.midX * w - 5), height: 1); Color.clear.frame(width: 10, height: 1).id("livre") }
                            }
                        }
                        .frame(maxHeight: .infinity).onAppear { v.scrollTo("livre", anchor: .center) }
                    }
                }
            }
            .background(Fond()).navigationTitle(place.livre.flatMap(store.livre)?.titre ?? "Photo").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer") { fermer() } } }
        }
    }
}

// MARK: Gestes UIKit

/// Un seul endroit reçoit tous les gestes de la pièce : glisser, pincer, toucher, tenir.
private struct Surface: UIViewRepresentable {
    enum Geste { case touche(CGPoint), debut(CGPoint, Int), bouge(CGPoint, CGSize, Int), fin, pince(Double, CGPoint), tenu(CGPoint), glisse(CGPoint), lache }
    let geste: (Geste) -> Void

    func makeUIView(context: Context) -> UIView {
        let v = UIView(), c = context.coordinator
        v.isMultipleTouchEnabled = true
        let pan = UIPanGestureRecognizer(target: c, action: #selector(Relais.pan)); pan.maximumNumberOfTouches = 2
        let pince = UIPinchGestureRecognizer(target: c, action: #selector(Relais.pince))
        let tap = UITapGestureRecognizer(target: c, action: #selector(Relais.tap))
        let tenu = UILongPressGestureRecognizer(target: c, action: #selector(Relais.tenu)); tenu.minimumPressDuration = 0.3
        for g in [pan, pince, tap, tenu] { g.delegate = c; v.addGestureRecognizer(g) }
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { context.coordinator.geste = geste }
    func makeCoordinator() -> Relais { Relais(geste) }

    final class Relais: NSObject, UIGestureRecognizerDelegate {
        var geste: (Geste) -> Void
        init(_ g: @escaping (Geste) -> Void) { geste = g }
        @objc func pan(_ g: UIPanGestureRecognizer) {
            let p = g.location(in: g.view), t = g.translation(in: g.view)
            switch g.state {
            case .began: geste(.debut(CGPoint(x: p.x - t.x, y: p.y - t.y), g.numberOfTouches)); geste(.bouge(p, CGSize(width: t.x, height: t.y), g.numberOfTouches)); g.setTranslation(.zero, in: g.view)
            case .changed: geste(.bouge(p, CGSize(width: t.x, height: t.y), g.numberOfTouches)); g.setTranslation(.zero, in: g.view)
            case .ended, .cancelled, .failed: geste(.fin)
            default: break
            }
        }
        @objc func pince(_ g: UIPinchGestureRecognizer) { if g.state == .began || g.state == .changed { geste(.pince(g.scale, g.location(in: g.view))); g.scale = 1 } }
        @objc func tap(_ g: UITapGestureRecognizer) { geste(.touche(g.location(in: g.view))) }
        @objc func tenu(_ g: UILongPressGestureRecognizer) {
            let p = g.location(in: g.view)
            switch g.state { case .began: geste(.tenu(p)); case .changed: geste(.glisse(p)); case .ended, .cancelled, .failed: geste(.lache); default: break }
        }
        func gestureRecognizer(_ a: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
            (a is UIPanGestureRecognizer && b is UIPinchGestureRecognizer) || (a is UIPinchGestureRecognizer && b is UIPanGestureRecognizer)
        }
    }
}

/// Saisit un livre de la réserve sans gêner son défilement. Positions données dans la fenêtre.
private struct Saisie: UIViewRepresentable {
    let touche: () -> Void, tenu: (CGPoint) -> Void, glisse: (CGPoint) -> Void, lache: () -> Void
    func makeUIView(context: Context) -> UIView {
        let v = UIView(), c = context.coordinator
        v.addGestureRecognizer(UITapGestureRecognizer(target: c, action: #selector(Relais.tap)))
        let l = UILongPressGestureRecognizer(target: c, action: #selector(Relais.long)); l.minimumPressDuration = 0.22; v.addGestureRecognizer(l)
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { context.coordinator.s = self }
    func makeCoordinator() -> Relais { Relais(self) }
    final class Relais: NSObject {
        var s: Saisie
        init(_ s: Saisie) { self.s = s }
        @objc func tap() { s.touche() }
        @objc func long(_ g: UILongPressGestureRecognizer) {
            let p = g.location(in: nil)
            switch g.state { case .began: s.tenu(p); case .changed: s.glisse(p); case .ended, .cancelled, .failed: s.lache(); default: break }
        }
    }
}
