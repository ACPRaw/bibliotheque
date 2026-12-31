import SwiftUI
import PhotosUI

/// Les livres rangés comme dans la vraie bibliothèque, d'après ses photos.
struct VraieEtagere: View {
    @EnvironmentObject var store: Store
    @AppStorage("vueEnPhoto") private var enPhoto = false
    @State private var texte = ""
    @State private var scan = false
    let ouvrir: (Livre) -> Void

    private var trouves: Set<UUID> {
        let places = store.planches.flatMap(\.places)
        if let l = store.localiser { return Set(places.filter { $0.livre == l }.map(\.id)) }
        let mots = texte.simple.split(separator: " "); guard texte.trimmingCharacters(in: .whitespaces).count >= 2 else { return [] }
        return Set(places.filter { p in
            let l = p.livre.flatMap(store.livre)
            let foin = l.map { "\($0.titre) \($0.auteur) \($0.isbn)" } ?? p.texte
            return mots.allSatisfy { foin.simple.contains($0) }
        }.map(\.id))
    }

    var body: some View {
        let t = trouves, cherche = store.localiser != nil || texte.trimmingCharacters(in: .whitespaces).count >= 2
        ScrollViewReader { ecran in
            ScrollView {
                if store.planches.isEmpty {
                    VStack(spacing: 0) {
                        Vide(icone: "camera.viewfinder", titre: "Ma vraie étagère", texte: "Photographie ta bibliothèque : l'appli lit les tranches, ajoute les livres et les range au même endroit que chez toi.")
                        bouton.padding(.horizontal, 28)
                    }.padding(.top, 30)
                } else {
                    LazyVStack(spacing: 26, pinnedViews: .sectionHeaders) {
                        Section {
                            ForEach(store.planches) { p in PlancheVue(planche: p, enPhoto: enPhoto, trouves: t, cherche: cherche, ouvrir: ouvrir).id(p.id) }
                            bouton
                        } header: { recherche(t, cherche) }
                    }
                    .padding(.horizontal, 14).padding(.bottom, 24)
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .onChange(of: store.localiser, initial: true) { _, l in if l != nil { texte = "" } }
            .onChange(of: t, initial: true) { _, n in
                if let p = store.planches.first(where: { $0.places.contains { n.contains($0.id) } }) { withAnimation { ecran.scrollTo(p.id, anchor: .center) } }
            }
        }
        .fullScreenCover(isPresented: $scan) { ScanEtagere() }
    }

    private var bouton: some View {
        Button { scan = true } label: {
            Label(store.planches.isEmpty ? "Photographier ma bibliothèque" : "Ajouter une photo", systemImage: "camera.fill").font(.dm(.headline, .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 15).background(Color.encre, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("photographier")
    }

    private func recherche(_ t: Set<UUID>, _ cherche: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.gris)
                    TextField("Où est mon livre ?", text: $texte).autocorrectionDisabled().submitLabel(.search).accessibilityIdentifier("ou")
                        .onChange(of: texte) { _, x in if !x.isEmpty { store.localiser = nil } }
                    if cherche { Button { texte = ""; store.localiser = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.gris).frame(width: 36, height: 44) }.accessibilityLabel("Effacer") }
                }
                .padding(.leading, 14).padding(.trailing, 4).frame(minHeight: 46).background(Color.carte, in: Capsule())
                Button { withAnimation { enPhoto.toggle() } } label: {
                    Image(systemName: enPhoto ? "books.vertical" : "photo").foregroundStyle(Color.encre).frame(width: 46, height: 46).background(Color.carte, in: Circle())
                }.accessibilityLabel(enPhoto ? "Voir les livres dessinés" : "Voir la photo").accessibilityIdentifier("vue-photo")
            }
            if cherche { Text(resume(t)).font(.dm(.subheadline, .semibold)).foregroundStyle(t.isEmpty ? Color.gris : Color.sapin).padding(.leading, 6).accessibilityIdentifier("resultat") }
        }
        .buttonStyle(.plain).padding(.vertical, 6).background(Color.brume)
    }

    private func resume(_ t: Set<UUID>) -> String {
        if t.count > 1 { return "\(t.count) livres clignotent" }
        for p in store.planches { if let i = p.places.firstIndex(where: { t.contains($0.id) }) { return (store.localiser.flatMap(store.livre).map { "\($0.titre) : " } ?? "") + "\(p.nom), \(i == 0 ? "1er" : "\(i + 1)e") livre en partant de la gauche" } }
        return "Ce livre n'est pas sur ta vraie étagère"
    }
}

struct PlancheVue: View {
    @EnvironmentObject var store: Store
    let planche: Planche
    let enPhoto: Bool
    let trouves: Set<UUID>
    let cherche: Bool
    let ouvrir: (Livre) -> Void
    @State private var renommer = false
    @State private var supprimer = false
    @State private var nom = ""
    @State private var corrige: Place?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(planche.nom).font(.dm(.headline, .semibold)).lineLimit(1)
                Spacer()
                Text("\(planche.places.count)").foregroundStyle(Color.gris)
                Menu {
                    Button { nom = planche.nom; renommer = true } label: { Label("Renommer", systemImage: "pencil") }
                    Button { store.deplacerPlanche(planche.id, -1) } label: { Label("Monter", systemImage: "arrow.up") }
                    Button { store.deplacerPlanche(planche.id, 1) } label: { Label("Descendre", systemImage: "arrow.down") }
                    Button(role: .destructive) { supprimer = true } label: { Label("Supprimer la planche", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Color.encre).frame(width: 44, height: 36) }.accessibilityLabel("Options de \(planche.nom)")
            }
            ScrollViewReader { rang in
                ScrollView(.horizontal, showsIndicators: false) {
                    if enPhoto { photo } else { dessin }
                }
                .onChange(of: trouves, initial: true) { _, t in
                    if let p = planche.places.first(where: { t.contains($0.id) }) { withAnimation { rang.scrollTo(p.id, anchor: .center) } }
                }
                .onChange(of: enPhoto) { _, _ in
                    if let p = planche.places.first(where: { trouves.contains($0.id) }) { rang.scrollTo(p.id, anchor: .center) }
                }
            }
            RoundedRectangle(cornerRadius: 3).fill(Color.bois).frame(height: 12).shadow(color: Color.encre.opacity(0.16), radius: 7, y: 7)
        }
        .foregroundStyle(Color.encre)
        .alert("Nom de la planche", isPresented: $renommer) {
            TextField("Nom", text: $nom)
            Button("Enregistrer") { let n = nom.trimmingCharacters(in: .whitespaces); if !n.isEmpty { store.changerPlanche(planche.id) { $0.nom = n } } }
            Button("Annuler", role: .cancel) {}
        }
        .confirmationDialog("Supprimer « \(planche.nom) » ?", isPresented: $supprimer, titleVisibility: .visible) {
            Button("Supprimer la planche", role: .destructive) { withAnimation { store.supprimerPlanche(planche.id) } }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Les livres restent dans ta bibliothèque.") }
        .sheet(item: $corrige) { p in
            ChoixLivre(image: store.morceau(planche.photo, p.rect), texte: p.texte) { choix in
                var id: UUID?
                switch choix {
                case .livre(let l): id = l
                case .neuf(let t): let l = t.livre; store.garder(l); id = l.id; Task { await store.completer(l.id) }
                }
                store.changerPlanche(planche.id) { q in if let i = q.places.firstIndex(where: { $0.id == p.id }) { q.places[i].livre = id } }
            }
        }
    }

    private var dessin: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(planche.places) { p in
                Button { toucher(p) } label: {
                    if let l = p.livre.flatMap(store.livre) { Dos(livre: l) } else { inconnu(p) }
                }
                .buttonStyle(.plain).modifier(Clignote(actif: trouves.contains(p.id), attenue: cherche)).id(p.id)
                .contextMenu { menu(p) }
                .accessibilityLabel(p.livre.flatMap(store.livre)?.titre ?? "Livre non reconnu").accessibilityIdentifier("place")
                .accessibilityValue(trouves.contains(p.id) ? "Trouvé" : "")
            }
        }
        .padding(.horizontal, 10).padding(.top, 18)
    }

    @ViewBuilder private func inconnu(_ p: Place) -> some View {
        let r = p.rect
        if let i = store.morceau(planche.photo, r) {
            let h: CGFloat = 150
            Image(uiImage: i).resizable().frame(width: min(max(h * i.size.width / max(i.size.height, 1), 18), 70), height: h).clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                .overlay(alignment: .top) { Text("?").font(.dmFixe(12, .bold)).foregroundStyle(Color.encre).frame(width: 18, height: 18).background(Color(hex: 0xD9C27A), in: Circle()).padding(.top, 3) }
        } else { Color.gris.frame(width: 30, height: 150) }
    }

    @ViewBuilder private var photo: some View {
        let z = planche.zone.count == 4 ? CGRect(x: planche.zone[0], y: planche.zone[1], width: planche.zone[2], height: planche.zone[3]) : CGRect(x: 0, y: 0, width: 1, height: 1)
        if let i = store.morceau(planche.photo, z) {
            let h: CGFloat = 230, w = h * i.size.width / max(i.size.height, 1)
            ZStack(alignment: .topLeading) {
                Image(uiImage: i).resizable().frame(width: w, height: h)
                if cherche { Color.black.opacity(0.45).frame(width: w, height: h) }
                ForEach(planche.places.filter { trouves.contains($0.id) }) { p in
                    let forme = Penche(place: p, zone: z)
                    Image(uiImage: i).resizable().frame(width: w, height: h).clipShape(forme).allowsHitTesting(false)
                    Lueur(forme: forme).frame(width: w, height: h)
                }
                // Zones à toucher, l'une après l'autre sans se chevaucher.
                HStack(spacing: 0) {
                    let bords = bornes(z)
                    ForEach(Array(planche.places.enumerated()), id: \.element.id) { k, p in
                        Color.clear.frame(width: max(0, bords[k].0 - (k == 0 ? 0 : bords[k - 1].1)) * w, height: h)
                        Button { toucher(p) } label: { Color.white.opacity(0.001).frame(width: max(1, (bords[k].1 - bords[k].0) * w), height: h) }
                        .buttonStyle(.plain).id(p.id)
                        .accessibilityLabel(p.livre.flatMap(store.livre)?.titre ?? "Livre non reconnu")
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    private func bornes(_ z: CGRect) -> [(Double, Double)] {
        var fin = 0.0
        return planche.places.map { p in
            let a = max(fin, (p.rect.minX - z.minX) / z.width), b = max(a, (p.rect.maxX - z.minX) / z.width)
            fin = b; return (a, b)
        }
    }

    @ViewBuilder private func menu(_ p: Place) -> some View {
        Button { corrige = p } label: { Label(p.livre == nil ? "Dire quel livre c'est" : "Ce n'est pas ce livre", systemImage: "pencil") }
        Button { bouger(p, -1) } label: { Label("Décaler à gauche", systemImage: "arrow.left") }
        Button { bouger(p, 1) } label: { Label("Décaler à droite", systemImage: "arrow.right") }
        Button(role: .destructive) { withAnimation { store.changerPlanche(planche.id) { $0.places.removeAll { $0.id == p.id } } } } label: { Label("Retirer de la planche", systemImage: "xmark") }
    }
    private func toucher(_ p: Place) { if let l = p.livre.flatMap(store.livre) { ouvrir(l) } else { corrige = p } }
    private func bouger(_ p: Place, _ pas: Int) {
        withAnimation { store.changerPlanche(planche.id) { q in if let i = q.places.firstIndex(where: { $0.id == p.id }), q.places.indices.contains(i + pas) { q.places.swapAt(i, i + pas) } } }
    }
}

/// Le contour d'un livre sur la photo, incliné comme lui.
struct Penche: Shape {
    let place: Place, zone: CGRect
    func path(in r: CGRect) -> Path {
        let c = place.rect, d = (place.pente ?? 0) * c.height / 2
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: (x - zone.minX) / zone.width * r.width, y: (y - zone.minY) / zone.height * r.height) }
        return Path { q in q.addLines([p(c.minX - d, c.minY), p(c.maxX - d, c.minY), p(c.maxX + d, c.maxY), p(c.minX + d, c.maxY)]); q.closeSubpath() }
    }
}

struct Lueur: View {
    @Environment(\.accessibilityReduceMotion) private var calme
    let forme: Penche
    private let couleur = Color(hex: 0xFF8A00)
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: calme)) { t in
            let f = calme ? 1 : 0.5 + 0.5 * sin(t.date.timeIntervalSinceReferenceDate * 7)
            forme.fill(couleur.opacity(0.35 * f)).overlay(forme.stroke(couleur, lineWidth: 5).opacity(0.25 + 0.75 * f))
        }.allowsHitTesting(false)
    }
}

/// Fait clignoter le livre cherché et efface un peu les autres.
struct Clignote: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var calme
    let actif: Bool, attenue: Bool
    private let couleur = Color(hex: 0xFF8A00)
    func body(content: Content) -> some View {
        content
            .opacity(attenue && !actif ? 0.28 : 1)
            .overlay {
                if actif {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: calme)) { t in
                        let f = calme ? 1 : 0.5 + 0.5 * sin(t.date.timeIntervalSinceReferenceDate * 7)
                        RoundedRectangle(cornerRadius: 5).fill(couleur.opacity(0.4 * f))
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(couleur, lineWidth: 4).opacity(0.25 + 0.75 * f))
                            .shadow(color: couleur.opacity(f), radius: 9)
                    }
                    .padding(-3).allowsHitTesting(false)
                }
            }
            .zIndex(actif ? 1 : 0)
    }
}

extension Trouvaille {
    var livre: Livre { Livre(isbn: isbn, titre: fiche.titre, auteur: fiche.auteur, editeur: fiche.editeur, annee: fiche.annee, pages: fiche.pages, resume: fiche.resume) }
}

/// Choisir à la main le livre d'une tranche, dans la bibliothèque ou dans les catalogues.
struct ChoixLivre: View {
    enum Choix { case livre(UUID), neuf(Trouvaille) }
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var fermer
    let image: UIImage?
    let texte: String
    let choisi: (Choix) -> Void
    @State private var q = ""
    @State private var dehors: [Trouvaille] = []
    @State private var charge = false
    var body: some View {
        NavigationStack {
            List {
                if let image { Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 220).listRowBackground(Color.clear) }
                let mots = q.simple.split(separator: " ")
                let miens = store.d.livres.filter { l in !mots.isEmpty && mots.allSatisfy { "\(l.titre) \(l.auteur)".simple.contains($0) } }.prefix(8)
                if !miens.isEmpty {
                    Section("Dans ma bibliothèque") { ForEach(miens) { l in ligne(l.titre, l.auteur) { choisi(.livre(l.id)); fermer() } } }
                }
                Section("Tous les livres") {
                    if charge { ProgressView().frame(maxWidth: .infinity) }
                    ForEach(dehors.prefix(15)) { t in ligne(t.fiche.titre, [t.fiche.auteur, t.fiche.annee].filter { !$0.isEmpty }.joined(separator: " · ")) {
                        if let l = store.possede(t.isbn, t.fiche.titre, t.fiche.auteur) { choisi(.livre(l.id)) } else { choisi(.neuf(t)) }
                        fermer()
                    } }
                    if !charge && dehors.isEmpty { Text("Tape le titre ou l'auteur.").foregroundStyle(Color.gris).listRowBackground(Color.carte) }
                }
            }
            .scrollContentBackground(.hidden).background(Fond()).navigationTitle("Quel est ce livre ?").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Titre, auteur")
            .autocorrectionDisabled()
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Annuler") { fermer() } } }
            .task { q = texte.trimmingCharacters(in: .whitespaces) }
            .task(id: q) {
                guard q.count >= 3 else { dehors = []; return }
                try? await Task.sleep(for: .milliseconds(600)); if Task.isCancelled { return }
                charge = true; let r = await Catalogue.explorer(q) ?? []
                if !Task.isCancelled { dehors = r; charge = false }
            }
        }
    }
    private func ligne(_ t: String, _ a: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { VStack(alignment: .leading) { Text(t).font(.dm(.body, .semibold)).foregroundStyle(Color.encre); Text(a).font(.dm(.subheadline)).foregroundStyle(Color.gris) } }.listRowBackground(Color.carte)
    }
}

/// Photo, lecture, vérification, rangement.
struct ScanEtagere: View {
    struct Repere: Identifiable { let id = UUID(); var cadre: CGRect; var texte: String; var titre: String; var livre: UUID?; var neuf: Trouvaille?; var garder = true; var pente = 0.0 }
    struct Rang: Identifiable { let id = UUID(); var zone: CGRect; var reperes: [Repere] }
    enum Etape { case accueil, lecture(Double), identification(Int, Int), resultat, rien }
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var fermer
    @State private var etape = Etape.accueil
    @State private var image: UIImage?
    @State private var rangs: [Rang] = []
    @State private var appareil = false
    @State private var galerie = false
    @State private var choix: PhotosPickerItem?
    @State private var corrige: Repere?
    @State private var categorie: UUID?
    @State private var travail: Task<Void, Never>?
    private let essai = ProcessInfo.processInfo.arguments.contains("-photoTest")

    var body: some View {
        NavigationStack {
            Group {
                switch etape {
                case .accueil: accueil
                case .lecture(let p): attente("Lecture des tranches…", p)
                case .identification(let i, let n): attente("Recherche des livres : \(i) sur \(n)", Double(i) / Double(max(n, 1)))
                case .resultat: resultat
                case .rien:
                    VStack { Vide(icone: "text.magnifyingglass", titre: "Aucune tranche lue", texte: "Rapproche-toi, évite les reflets et cadre une seule planche à la fois."); boutons }.padding(18)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Fond()).foregroundStyle(Color.encre)
            .navigationTitle("Ma vraie étagère").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Annuler") { travail?.cancel(); fermer() } } }
        }
        .fullScreenCover(isPresented: $appareil, onDismiss: { if let i = image { analyser(i) } }) { Appareil { image = $0 }.ignoresSafeArea() }
        .photosPicker(isPresented: $galerie, selection: $choix, matching: .images)
        .onChange(of: choix) { _, c in
            guard let c else { return }; choix = nil
            Task { if let d = try? await c.loadTransferable(type: Data.self), let i = UIImage(data: d) { analyser(i) } }
        }
        .sheet(item: $corrige) { r in
            ChoixLivre(image: morceau(r.cadre), texte: r.titre) { c in
                modifier(r.id) { x in
                    x.garder = true
                    switch c { case .livre(let l): x.livre = l; x.neuf = nil; case .neuf(let t): x.neuf = t; x.livre = nil }
                }
            }
        }
    }

    private var accueil: some View {
        ScrollView {
            VStack(spacing: 20) {
                Vide(icone: "camera.viewfinder", titre: "Photographie ta bibliothèque", texte: "L'appli lit les titres sur les tranches et retrouve l'ordre des livres.")
                VStack(alignment: .leading, spacing: 12) {
                    Label("Une planche par photo donne le meilleur résultat", systemImage: "1.circle.fill")
                    Label("Place-toi bien en face, assez près pour lire les titres", systemImage: "2.circle.fill")
                    Label("Allume la lumière et évite les reflets", systemImage: "3.circle.fill")
                }.bloc()
                boutons
            }.frame(maxWidth: 560).frame(maxWidth: .infinity).padding(18)
        }
    }

    private var boutons: some View {
        VStack(spacing: 10) {
            if essai || UIImagePickerController.isSourceTypeAvailable(.camera) {
                plein("Prendre la photo", "camera.fill") { if essai { analyser(Demo.photoEtagere) } else { image = nil; appareil = true } }
            }
            Button { galerie = true } label: { Text("Choisir dans Photos").font(.dm(.headline, .semibold)).frame(maxWidth: .infinity, minHeight: 50).background(Color.carte, in: Capsule()) }.buttonStyle(.plain)
        }
    }

    private func plein(_ t: String, _ i: String, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Label(t, systemImage: i).font(.dm(.headline, .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 52).background(Color.sapin, in: Capsule()) }.buttonStyle(.plain)
    }

    private func attente(_ t: String, _ p: Double) -> some View {
        VStack(spacing: 18) {
            if let image { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 320).clipShape(RoundedRectangle(cornerRadius: 18)) }
            Text(t).font(.dm(.headline, .semibold))
            ProgressView(value: p).tint(.sapin).frame(maxWidth: 280)
            Text("Garde l'application ouverte.").font(.dm(.subheadline)).foregroundStyle(Color.gris)
        }.padding(24)
    }

    private var tous: [Repere] { rangs.flatMap(\.reperes) }

    private var resultat: some View {
        let neufs = tous.filter { $0.garder && $0.neuf != nil }.count, inconnus = tous.filter { $0.livre == nil && $0.neuf == nil }.count
        return List {
            Section {
                Text("\(tous.count) livre\(tous.count > 1 ? "s" : "") sur la photo : \(tous.count - neufs - inconnus - tous.filter { !$0.garder && $0.neuf != nil }.count) déjà dans ta bibliothèque, \(neufs) à ajouter, \(inconnus) non reconnu\(inconnus > 1 ? "s" : "").")
                if neufs > 0 { ChoixCategorie(choix: $categorie) }
            } footer: { Text("Touche un livre pour le corriger. Décoche ceux que tu ne veux pas ranger.").font(.dm(.caption)).foregroundStyle(Color.gris) }
            .listRowBackground(Color.carte)
            ForEach(Array(rangs.enumerated()), id: \.element.id) { i, r in
                Section {
                    ForEach(r.reperes) { x in ligne(x) }
                        .onMove { de, vers in rangs[i].reperes.move(fromOffsets: de, toOffset: vers) }
                } header: { Text("Planche \(store.planches.count + i + 1)").font(.dm(.headline, .semibold)).foregroundStyle(Color.sapin).textCase(nil) }
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) { plein("Ranger ces livres", "books.vertical.fill", ranger).accessibilityIdentifier("ranger").padding(.horizontal, 18).padding(.bottom, 8) }
    }

    private func ligne(_ x: Repere) -> some View {
        let l = x.livre.flatMap(store.livre)
        return HStack(spacing: 12) {
            Button { corrige = x } label: {
                HStack(spacing: 12) {
                    if let m = morceau(x.cadre) { Image(uiImage: m).resizable().scaledToFit().frame(width: 34, height: 92).clipShape(RoundedRectangle(cornerRadius: 4)) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l?.titre ?? x.neuf?.fiche.titre ?? (x.titre.isEmpty ? "Texte illisible" : x.titre)).font(.dm(.body, .semibold)).lineLimit(2)
                        Text(l?.auteur ?? x.neuf?.fiche.auteur ?? "").font(.dm(.subheadline)).foregroundStyle(Color.gris).lineLimit(1)
                        Text(l != nil ? "Déjà dans ta bibliothèque" : x.neuf != nil ? "Nouveau" : "Non reconnu, touche pour choisir").font(.dm(.caption, .semibold))
                            .foregroundStyle(l != nil ? Color.sapin : x.neuf != nil ? Color(hex: 0x2F5573) : Color(hex: 0xA0452B))
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("repere")
            Button { modifier(x.id) { $0.garder.toggle() } } label: {
                Image(systemName: x.garder ? "checkmark.circle.fill" : "circle").font(.system(size: 25)).foregroundStyle(x.garder ? Color.sapin : Color.gris).frame(width: 44, height: 44)
            }.buttonStyle(.plain).accessibilityLabel(x.garder ? "Rangé" : "Ignoré")
        }
        .opacity(x.garder ? 1 : 0.5).listRowBackground(Color.carte)
    }

    private func modifier(_ id: UUID, _ f: (inout Repere) -> Void) {
        for i in rangs.indices { if let j = rangs[i].reperes.firstIndex(where: { $0.id == id }) { f(&rangs[i].reperes[j]) } }
    }

    private func morceau(_ r: CGRect) -> UIImage? {
        guard let cg = image?.cgImage else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        return cg.cropping(to: CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h).integral).map { UIImage(cgImage: $0) }
    }

    private func analyser(_ brute: UIImage) {
        let i = brute.reduite(5000)
        image = i; etape = .lecture(0)
        UIApplication.shared.isIdleTimerDisabled = true
        travail = Task {
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            let lus = await Task.detached(priority: .userInitiated) {
                LecteurEtagere.analyser(i) { p in Task { @MainActor in if case .lecture = etape { etape = .lecture(p) } } }
            }.value
            if Task.isCancelled { return }
            var pris = Set<UUID>()
            var r = lus.map { g in
                Rang(zone: g.zone, reperes: g.tranches.map { t in
                    let id = Rapprochement.possede(t.lignes, store.d.livres.filter { !pris.contains($0.id) })
                    if let id { pris.insert(id) }
                    return Repere(cadre: t.cadre, texte: t.lignes.joined(separator: " "), titre: t.lignes.first ?? "", livre: id, pente: t.pente)
                })
            }
            guard !r.isEmpty else { etape = .rien; return }
            // Les autres : on interroge les catalogues, trois livres à la fois.
            let reste = zip(r.indices, r).flatMap { a, g in g.reperes.indices.filter { g.reperes[$0].livre == nil && !g.reperes[$0].texte.isEmpty }.map { (a, $0) } }
            var fait = 0; etape = .identification(0, reste.count)
            let lignes = lus.map { $0.tranches.map(\.lignes) }
            await withTaskGroup(of: (Int, Int, Trouvaille?).self) { groupe in
                var suivant = reste.makeIterator()
                func lancer() { if let (a, b) = suivant.next() { let l = lignes[a][b]; groupe.addTask { (a, b, await Rapprochement.identifier(l)) } } }
                for _ in 0..<3 { lancer() }
                for await (a, b, t) in groupe {
                    if let t {
                        if let l = store.possede(t.isbn, t.fiche.titre, t.fiche.auteur), !pris.contains(l.id) { r[a].reperes[b].livre = l.id; pris.insert(l.id) }
                        else { r[a].reperes[b].neuf = t }
                    }
                    fait += 1; etape = .identification(fait, reste.count)
                    if Task.isCancelled { groupe.cancelAll() } else { lancer() }
                }
            }
            if Task.isCancelled { return }
            rangs = r; etape = .resultat
        }
    }

    private func ranger() {
        guard let image else { return }
        let photo = UUID(); var neufs: [UUID] = []
        let debut = store.planches.count
        let p = rangs.enumerated().compactMap { i, r -> Planche? in
            let places = r.reperes.filter(\.garder).map { x -> Place in
                var id = x.livre
                if let t = x.neuf { var l = t.livre; l.categorie = categorie; store.garder(l); neufs.append(l.id); id = l.id }
                return Place(livre: id, texte: x.titre, cadre: [x.cadre.minX, x.cadre.minY, x.cadre.width, x.cadre.height], pente: x.pente)
            }
            return places.isEmpty ? nil : Planche(nom: "Planche \(debut + i + 1)", photo: photo, zone: [r.zone.minX, r.zone.minY, r.zone.width, r.zone.height], places: places)
        }
        store.ajouterPlanches(p, photo: image)
        Task { [store] in for id in neufs { await store.completer(id) } }
        fermer()
    }
}
