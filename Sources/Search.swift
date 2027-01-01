import SwiftUI

struct Chercher: View {
    enum Etat { case vide, cherche, resultats([Trouvaille]), panne }
    @EnvironmentObject var store: Store
    @State private var texte = ""
    @State private var partout = false
    @State private var statut: Statut?
    @State private var ouvert: Livre?
    @State private var trouve: Trouvaille?
    @State private var etat = Etat.vide
    @State private var essai = 0
    @AppStorage("triRecherche") private var ordre = Tri.titreAZ

    private var resultats: [Livre] {
        let mots = texte.simple.split(separator: " ")
        return store.d.livres.filter { l in
            guard statut == nil || l.statut == statut else { return false }
            let foin = "\(l.titre) \(l.auteur) \(l.editeur) \(l.isbn) \(l.annee) \(store.nomCategorie(l.categorie))".simple
            return mots.allSatisfy { foin.contains($0) }
        }.sorted(by: ordre.avant)
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Où chercher", selection: $partout) { Text("Ma bibliothèque").tag(false); Text("Tous les livres").tag(true) }
                    .pickerStyle(.segmented).nu()
                if partout { tous } else { miens }
            }
            .scrollContentBackground(.hidden).background(Fond()).navigationTitle("Rechercher")
            .toolbar {
                if !partout {
                    Menu { Picker("Trier", selection: $ordre) { ForEach(Tri.allCases) { Text($0.nom).tag($0) } } } label: { Image(systemName: "arrow.up.arrow.down") }.accessibilityLabel("Trier").accessibilityIdentifier("trier")
                }
            }
            .searchable(text: $texte, placement: .navigationBarDrawer(displayMode: .always), prompt: partout ? "Titre, auteur ou ISBN" : "Titre, auteur, catégorie, ISBN")
            .autocorrectionDisabled()
            .sheet(item: $ouvert) { l in FicheLivre(id: l.id) }
            .sheet(item: $trouve) { t in FicheTrouvaille(trouvaille: t) }
            .task(id: "\(partout)\(texte)\(essai)") { await explorer() }
        }
    }

    @ViewBuilder private var miens: some View {
        Picker("Statut", selection: $statut) {
            Text("Tous").tag(Statut?.none)
            ForEach(Statut.allCases) { Text($0.nom).tag(Statut?.some($0)) }
        }
        .pickerStyle(.segmented).nu()
        if resultats.isEmpty {
            VStack(spacing: 0) {
                Vide(icone: "magnifyingglass", titre: "Aucun livre trouvé", texte: store.d.livres.isEmpty ? "Ta bibliothèque est encore vide." : "Il n'est pas dans ta bibliothèque.")
                if !texte.isEmpty { Button("Chercher dans tous les livres") { partout = true }.font(.dm(.headline, .semibold)).foregroundStyle(Color.sapin).buttonStyle(.borderless) }
            }.nu()
        }
        ForEach(resultats) { l in LigneLivre(livre: l) { ouvert = l } }
    }

    @ViewBuilder private var tous: some View {
        switch etat {
        case .vide:
            Vide(icone: "globe.europe.africa", titre: "Tous les livres", texte: "Cherche n'importe quel livre, même si tu ne l'as pas. Tu pourras l'ajouter à ta bibliothèque.").nu()
        case .cherche:
            HStack(spacing: 12) { ProgressView(); Text("Recherche dans les catalogues…") }.frame(maxWidth: .infinity).padding(.vertical, 40).nu()
        case .panne:
            VStack(spacing: 0) {
                Vide(icone: "wifi.slash", titre: "Pas de réponse des catalogues", texte: "Vérifie ta connexion internet.")
                Button("Réessayer") { essai += 1 }.font(.dm(.headline, .semibold)).foregroundStyle(Color.sapin).buttonStyle(.borderless)
            }.nu()
        case .resultats(let r):
            if r.isEmpty { Vide(icone: "magnifyingglass", titre: "Aucun livre trouvé", texte: "Essaie avec moins de mots, ou le nom de l'auteur.").nu() }
            ForEach(r) { t in
                Button { trouve = t } label: {
                    HStack(spacing: 12) {
                        Vignette(trouvaille: t, largeur: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.fiche.titre).font(.dm(.body, .semibold)).lineLimit(2)
                            Text(t.fiche.auteur).font(.dm(.subheadline)).foregroundStyle(Color.gris).lineLimit(1)
                            if store.possede(t.isbn, t.fiche.titre, t.fiche.auteur) != nil {
                                Label("Dans ta bibliothèque", systemImage: "checkmark").font(.dm(.caption, .semibold)).foregroundStyle(Color.sapin)
                            } else { Text([t.fiche.editeur, t.fiche.annee].filter { !$0.isEmpty }.joined(separator: " · ")).font(.dm(.caption)).foregroundStyle(Color.gris).lineLimit(1) }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.gris)
                    }
                    .foregroundStyle(Color.encre).contentShape(Rectangle())
                }
                .buttonStyle(.plain).listRowBackground(Color.carte).accessibilityIdentifier("trouvaille")
            }
        }
    }

    private func explorer() async {
        let t = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        guard partout else { return }
        guard t.count >= 3 else { etat = .vide; return }
        try? await Task.sleep(for: .milliseconds(600))
        if Task.isCancelled { return }
        etat = .cherche
        var r: [Trouvaille]?
        if let isbn = ISBN.normaliser(t) {
            switch await Catalogue.chercher(isbn) { case .trouve(let f): r = [Trouvaille(isbn: isbn, fiche: f)]; case .rien: r = []; case .panne: r = nil }
        } else { r = await Catalogue.explorer(t) }
        if Task.isCancelled { return }
        etat = r.map { .resultats($0) } ?? .panne
    }
}

private extension View {
    func nu() -> some View { listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(.init(top: 5, leading: 0, bottom: 5, trailing: 0)) }
}

struct Vignette: View {
    let trouvaille: Trouvaille
    let largeur: CGFloat
    var body: some View {
        AsyncImage(url: trouvaille.fiche.image == nil ? trouvaille.vignette : nil) { p in
            if let i = trouvaille.fiche.image { Image(uiImage: i).resizable().scaledToFill() }
            else if let i = p.image { i.resizable().scaledToFill() }
            else { CouvertureDessinee(livre: .init(titre: trouvaille.fiche.titre, auteur: trouvaille.fiche.auteur, teinte: trouvaille.fiche.titre.count % Teintes.liste.count), largeur: largeur) }
        }
        .frame(width: largeur, height: largeur * 1.5).clipShape(RoundedRectangle(cornerRadius: 5))
        .shadow(color: Color.charbon.opacity(0.2), radius: 3, y: 2).accessibilityHidden(true)
    }
}

/// Un livre trouvé dans les catalogues, pas forcément possédé.
struct FicheTrouvaille: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var fermer
    @AppStorage("derniereCategorie") private var derniere = ""
    @State var trouvaille: Trouvaille
    @State private var charge = true
    @State private var categorie: UUID?
    @State private var statut = Statut.aLire
    var body: some View {
        let f = trouvaille.fiche
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Vignette(trouvaille: trouvaille, largeur: 150).padding(.top, 8)
                    VStack(spacing: 5) {
                        Text(f.titre).font(.dm(.title2, .bold))
                        if !f.auteur.isEmpty { Text(f.auteur) }
                        let infos = [f.editeur, f.annee, f.pages > 0 ? "\(f.pages) pages" : ""].filter { !$0.isEmpty }
                        if !infos.isEmpty { Text(infos.joined(separator: " · ")).font(.dm(.subheadline)).foregroundStyle(Color.gris) }
                        if !trouvaille.isbn.isEmpty { Text("ISBN \(trouvaille.isbn)").font(.dm(.caption)).foregroundStyle(Color.gris) }
                    }
                    .multilineTextAlignment(.center)
                    if let l = store.possede(trouvaille.isbn, f.titre, f.auteur) {
                        Label("Dans ta bibliothèque, rayon \(store.nomCategorie(l.categorie))", systemImage: "checkmark.circle.fill").font(.dm(.headline, .semibold)).foregroundStyle(Color.sapin).bloc()
                    } else {
                        VStack(spacing: 14) {
                            ChoixCategorie(choix: $categorie)
                            Picker("Statut", selection: $statut) { ForEach(Statut.allCases) { Text($0.nom).tag($0) } }.pickerStyle(.segmented)
                            Button(action: ajouter) {
                                Text("Ajouter à ma bibliothèque").font(.dm(.headline, .semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Color.vert, in: Capsule())
                            }.buttonStyle(.plain).accessibilityIdentifier("ajouter")
                        }.bloc()
                    }
                    if !f.resume.isEmpty { VStack(alignment: .leading, spacing: 8) { Text("Résumé").font(.dm(.headline, .semibold)); Text(f.resume).font(.dm(.callout)) }.bloc() }
                    else if charge { ProgressView() }
                }
                .foregroundStyle(Color.encre).frame(maxWidth: 600).frame(maxWidth: .infinity).padding(18)
            }
            .background(Fond()).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Fermer") { fermer() } } }
        }
        .task {
            categorie = UUID(uuidString: derniere).flatMap { i in store.d.categories.contains { $0.id == i } ? i : nil }
            await completer()
            charge = false
        }
    }

    /// Complète la fiche (pages, résumé, couverture) à partir de l'ISBN.
    private func completer() async {
        var f = trouvaille.fiche
        if f.image == nil, let u = f.images.first, let (d, _) = try? await Catalogue.session.data(from: u), let i = UIImage(data: d), i.size.width > 60 { f.image = i }
        if !trouvaille.isbn.isEmpty, case .trouve(let g) = await Catalogue.chercher(trouvaille.isbn) {
            if f.auteur.isEmpty { f.auteur = g.auteur }
            if f.editeur.isEmpty { f.editeur = g.editeur }
            if f.annee.isEmpty { f.annee = g.annee }
            if f.resume.isEmpty { f.resume = g.resume }
            if f.pages == 0 { f.pages = g.pages }
            f.image = f.image ?? g.image
        }
        trouvaille.fiche = f
    }

    private func ajouter() {
        let f = trouvaille.fiche
        derniere = categorie?.uuidString ?? ""
        withAnimation {
            store.garder(Livre(isbn: trouvaille.isbn, titre: f.titre, auteur: f.auteur, editeur: f.editeur, annee: f.annee, pages: f.pages, resume: f.resume,
                               categorie: categorie, statut: statut, fini: statut == .lu ? Date() : nil), image: f.image)
        }
    }
}
