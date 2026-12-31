import SwiftUI

@main
struct BibliothequeApp: App {
    @StateObject private var store = Store()
    init() {
        let a = UINavigationBarAppearance(); a.configureWithTransparentBackground()
        for (k, t) in [("large", UIFont.TextStyle.largeTitle), ("petit", .headline)] {
            let d = UIFontDescriptor.preferredFontDescriptor(withTextStyle: t).withDesign(.serif)!.withSymbolicTraits(.traitBold)!
            let attr: [NSAttributedString.Key: Any] = [.font: UIFont(descriptor: d, size: 0), .foregroundColor: UIColor(Color.papier)]
            if k == "large" { a.largeTitleTextAttributes = attr } else { a.titleTextAttributes = attr }
        }
        UINavigationBar.appearance().largeTitleTextAttributes = a.largeTitleTextAttributes
        UINavigationBar.appearance().titleTextAttributes = a.titleTextAttributes
        UINavigationBar.appearance().scrollEdgeAppearance = a
    }
    var body: some Scene {
        WindowGroup {
            Racine().environmentObject(store).preferredColorScheme(.dark).tint(.laiton)
        }
    }
}

struct Racine: View {
    @EnvironmentObject var store: Store
    @State private var scan = false
    var body: some View {
        TabView {
            Accueil(scan: $scan).tabItem { Label("Accueil", systemImage: "books.vertical.fill") }
            EcranEtageres(scan: $scan).tabItem { Label("Étagères", systemImage: "square.stack.3d.up.fill") }
            Lus().tabItem { Label("Lus", systemImage: "checkmark.circle.fill") }
            Chercher().tabItem { Label("Rechercher", systemImage: "magnifyingglass") }
        }
        .fullScreenCover(isPresented: $scan) { EcranScan() }
        .alert("Bibliothèque", isPresented: .init(get: { store.erreur != nil }, set: { if !$0 { store.erreur = nil } })) { Button("OK") {} } message: { Text(store.erreur ?? "") }
    }
}

struct Fond: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: 0x3A2417), .noyer, Color(hex: 0x1A0F08)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
    }
}

struct Vide: View {
    let icone: String, titre: String, texte: String
    var action: (() -> Void)?
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icone).font(.system(size: 46)).foregroundStyle(Color.laiton)
            Text(titre).font(.system(.title2, design: .serif).bold()).foregroundStyle(Color.papier)
            Text(texte).foregroundStyle(Color.papier.opacity(0.75))
            if let action { BoutonScan(action: action).padding(.top, 6) }
        }
        .multilineTextAlignment(.center).frame(maxWidth: 420).padding(28).frame(maxWidth: .infinity)
    }
}

struct BoutonScan: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label("Scanner un livre", systemImage: "barcode.viewfinder").font(.headline).foregroundStyle(Color(hex: 0x2B1A0C))
                .frame(maxWidth: .infinity).padding(.vertical, 15)
                .background(Color.laiton, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain).accessibilityIdentifier("scanner")
    }
}

/// La coche « lu ».
struct Coche: View {
    @EnvironmentObject var store: Store
    let livre: Livre
    var body: some View {
        let lu = livre.statut == .lu
        Button { withAnimation(.snappy) { store.statut(livre.id, lu ? .aLire : .lu) } } label: {
            Image(systemName: lu ? "checkmark.circle.fill" : "circle").font(.system(size: 27))
                .foregroundStyle(lu ? Color(hex: 0x62C296) : Color.papier.opacity(0.55)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).sensoryFeedback(.success, trigger: lu) { _, n in n }
        .accessibilityLabel(lu ? "Lu" : "Marquer comme lu").accessibilityIdentifier("coche")
    }
}

// MARK: Accueil

struct Accueil: View {
    @EnvironmentObject var store: Store
    @Binding var scan: Bool
    @State private var ouvert: Livre?
    @State private var croix: Livre?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if store.d.livres.isEmpty {
                        Vide(icone: "books.vertical", titre: "Tes étagères sont vides", texte: "Scanne le code-barres au dos d'un livre pour le ranger ici.") { scan = true }.padding(.top, 50)
                    } else {
                        Text("En cours de lecture").font(.system(.title2, design: .serif).bold()).foregroundStyle(Color.papier)
                        if store.enCours.isEmpty {
                            Text("Aucun livre en cours. Ouvre un livre de tes étagères et choisis « En cours ».")
                                .foregroundStyle(Color.papier.opacity(0.75)).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.panneau, in: RoundedRectangle(cornerRadius: 14))
                        }
                        ForEach(store.enCours) { l in carte(l) }
                        BoutonScan { scan = true }.padding(.top, 4)
                        Text("\(store.d.livres.count) livre\(store.d.livres.count > 1 ? "s" : ""), dont \(store.lus.count) lu\(store.lus.count > 1 ? "s" : "")")
                            .font(.subheadline).foregroundStyle(Color.papier.opacity(0.7)).frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: 640).frame(maxWidth: .infinity).padding(.horizontal, 18).padding(.bottom, 24)
            }
            .background(Fond()).navigationTitle("Bibliothèque")
            .toolbar { NavigationLink { Reglages() } label: { Image(systemName: "gearshape") }.accessibilityLabel("Réglages").accessibilityIdentifier("reglages") }
            .sheet(item: $ouvert) { l in FicheLivre(id: l.id) }
        }
    }

    private func carte(_ l: Livre) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Couverture(livre: l, largeur: 96)
            VStack(alignment: .leading, spacing: 4) {
                Text(l.titre).font(.system(.title3, design: .serif).bold()).foregroundStyle(Color.papier).lineLimit(3).padding(.trailing, 34)
                Text(l.auteur).font(.subheadline).foregroundStyle(Color.papier.opacity(0.75)).lineLimit(2)
                Spacer(minLength: 6)
                Button { withAnimation(.snappy) { store.statut(l.id, .lu) } } label: {
                    Label("J'ai fini ce livre", systemImage: "checkmark").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(minHeight: 40).background(Color.ruban, in: Capsule())
                }
                .buttonStyle(.plain).accessibilityIdentifier("fini")
            }
            .frame(maxWidth: .infinity, minHeight: 144, alignment: .leading)
        }
        .padding(14).background(Color.panneau, in: RoundedRectangle(cornerRadius: 16)).contentShape(Rectangle())
        .onTapGesture { ouvert = l }
        .overlay(alignment: .topTrailing) {
            Button { croix = l } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.papier)
                    .frame(width: 30, height: 30).background(.black.opacity(0.35), in: Circle()).frame(width: 46, height: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Retirer \(l.titre)").accessibilityIdentifier("croix")
            .confirmationDialog(l.titre, isPresented: .init(get: { croix?.id == l.id }, set: { if !$0 { croix = nil } }), titleVisibility: .visible) {
                Button("Je l'ai lu") { withAnimation { store.statut(l.id, .lu) } }
                Button("Retirer de l'accueil") { withAnimation { store.statut(l.id, .aLire) } }
                Button("Supprimer de la bibliothèque", role: .destructive) { withAnimation { store.supprimer(l.id) } }
                Button("Annuler", role: .cancel) {}
            }
        }
    }
}

// MARK: Étagères

struct EcranEtageres: View {
    @EnvironmentObject var store: Store
    @Binding var scan: Bool
    @State private var filtre: UUID?
    @State private var ouvert: Livre?
    @State private var categories = false

    private var rayons: [Rayon] {
        let tri = store.d.livres.sorted { ($0.auteur.nomDeFamille, $0.titre.simple) < ($1.auteur.nomDeFamille, $1.titre.simple) }
        var r = store.d.categories.map { c in Rayon(id: c.id.uuidString, nom: c.nom, livres: tri.filter { $0.categorie == c.id }) }
        r.append(Rayon(id: "sans", nom: "Sans catégorie", livres: tri.filter { $0.categorie == nil }))
        return r.filter { !$0.livres.isEmpty && (filtre == nil || $0.id == filtre?.uuidString) }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { g in
                ScrollView {
                    if store.d.livres.isEmpty {
                        Vide(icone: "books.vertical", titre: "Tes étagères sont vides", texte: "Scanne un premier livre, il viendra se ranger ici.") { scan = true }.padding(.top, 50)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                puce("Toutes", nil)
                                ForEach(store.d.categories.filter { c in store.d.livres.contains { $0.categorie == c.id } }) { puce($0.nom, $0.id) }
                            }
                            .padding(.horizontal, 14)
                        }
                        .padding(.vertical, 8)
                        if rayons.isEmpty { Vide(icone: "tray", titre: "Rayon vide", texte: "Aucun livre dans cette catégorie.") }
                        Etageres(rayons: rayons, largeur: g.size.width - 28) { ouvert = $0 }.padding(.horizontal, 14).padding(.bottom, 24)
                    }
                }
            }
            .background(Fond()).navigationTitle("Étagères")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { categories = true } label: { Image(systemName: "folder.badge.plus") }.accessibilityLabel("Catégories").accessibilityIdentifier("categories") }
                ToolbarItem(placement: .topBarTrailing) { Button { scan = true } label: { Image(systemName: "barcode.viewfinder") }.accessibilityLabel("Scanner un livre") }
            }
            .sheet(item: $ouvert) { l in FicheLivre(id: l.id) }
            .sheet(isPresented: $categories) { NavigationStack { Categories(fermable: true) } }
        }
    }

    private func puce(_ nom: String, _ id: UUID?) -> some View {
        Button { withAnimation(.snappy) { filtre = id } } label: {
            Text(nom).font(.subheadline.weight(.medium)).foregroundStyle(filtre == id ? Color(hex: 0x2B1A0C) : Color.papier)
                .padding(.horizontal, 14).frame(minHeight: 38).background(filtre == id ? Color.laiton : Color.panneau, in: Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(filtre == id ? .isSelected : [])
    }
}

extension String {
    var nomDeFamille: String { (components(separatedBy: ", ").first ?? self).split(separator: " ").last.map { String($0).simple } ?? "~" }
}

// MARK: Lus

struct Lus: View {
    @EnvironmentObject var store: Store
    @State private var ouvert: Livre?
    private var annees: [(String, [Livre])] {
        Dictionary(grouping: store.lus) { l in l.fini.map { String(Calendar.current.component(.year, from: $0)) } ?? "Sans date" }.sorted { $0.key > $1.key }
    }
    var body: some View {
        NavigationStack {
            Group {
                if store.lus.isEmpty {
                    ScrollView { Vide(icone: "checkmark.circle", titre: "Aucun livre lu pour l'instant", texte: "Coche un livre quand tu l'as terminé, il apparaîtra ici.").padding(.top, 50) }
                } else {
                    List {
                        ForEach(annees, id: \.0) { a in
                            Section { ForEach(a.1) { l in LigneLivre(livre: l) { ouvert = l } } } header: {
                                Text("\(a.0) · \(a.1.count) livre\(a.1.count > 1 ? "s" : "")").font(.system(.headline, design: .serif)).foregroundStyle(Color.laiton).textCase(nil)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Fond()).navigationTitle("Livres lus")
            .sheet(item: $ouvert) { l in FicheLivre(id: l.id) }
        }
    }
}

struct LigneLivre: View {
    @EnvironmentObject var store: Store
    let livre: Livre
    let ouvrir: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Button(action: ouvrir) {
                HStack(spacing: 12) {
                    Couverture(livre: livre, largeur: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(livre.titre).font(.system(.body, design: .serif).weight(.semibold)).foregroundStyle(Color.papier).lineLimit(2)
                        Text(livre.auteur).font(.subheadline).foregroundStyle(Color.papier.opacity(0.75)).lineLimit(1)
                        Text(livre.statut == .enCours ? "\(store.nomCategorie(livre.categorie)) · En cours" : store.nomCategorie(livre.categorie))
                            .font(.caption).foregroundStyle(Color.laiton).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("ligne")
            Coche(livre: livre)
        }
        .listRowBackground(Color.panneau)
    }
}

// MARK: Recherche

struct Chercher: View {
    @EnvironmentObject var store: Store
    @State private var texte = ""
    @State private var statut: Statut?
    @State private var ouvert: Livre?
    private var resultats: [Livre] {
        let mots = texte.simple.split(separator: " ")
        return store.d.livres.filter { l in
            guard statut == nil || l.statut == statut else { return false }
            let foin = "\(l.titre) \(l.auteur) \(l.editeur) \(l.isbn) \(l.annee) \(store.nomCategorie(l.categorie))".simple
            return mots.allSatisfy { foin.contains($0) }
        }.sorted { $0.titre.simple < $1.titre.simple }
    }
    var body: some View {
        NavigationStack {
            List {
                Picker("Statut", selection: $statut) {
                    Text("Tous").tag(Statut?.none)
                    ForEach(Statut.allCases) { Text($0.nom).tag(Statut?.some($0)) }
                }
                .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(.init(top: 4, leading: 0, bottom: 4, trailing: 0))
                if resultats.isEmpty {
                    Vide(icone: "magnifyingglass", titre: "Aucun livre trouvé", texte: store.d.livres.isEmpty ? "Ta bibliothèque est encore vide." : "Essaie un autre titre, un auteur ou une catégorie.")
                        .listRowBackground(Color.clear)
                }
                ForEach(resultats) { l in LigneLivre(livre: l) { ouvert = l } }
            }
            .scrollContentBackground(.hidden).background(Fond()).navigationTitle("Rechercher")
            .searchable(text: $texte, placement: .navigationBarDrawer(displayMode: .always), prompt: "Titre, auteur, catégorie, ISBN")
            .autocorrectionDisabled()
            .sheet(item: $ouvert) { l in FicheLivre(id: l.id) }
        }
    }
}
