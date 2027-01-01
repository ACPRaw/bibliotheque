import SwiftUI

@main
struct BibliothequeApp: App {
    @StateObject private var store = Store()
    init() {
        let a = UINavigationBarAppearance(); a.configureWithTransparentBackground()
        for (k, t) in [("large", UIFont.TextStyle.largeTitle), ("petit", .headline)] {
            let d = UIFontDescriptor.preferredFontDescriptor(withTextStyle: t)
            let attr: [NSAttributedString.Key: Any] = [.font: UIFont(name: k == "large" ? "DMSans-Bold" : "DMSans-SemiBold", size: d.pointSize) ?? .preferredFont(forTextStyle: t), .foregroundColor: UIColor(Color.encre)]
            if k == "large" { a.largeTitleTextAttributes = attr } else { a.titleTextAttributes = attr }
        }
        UINavigationBar.appearance().largeTitleTextAttributes = a.largeTitleTextAttributes
        UINavigationBar.appearance().titleTextAttributes = a.titleTextAttributes
        UINavigationBar.appearance().scrollEdgeAppearance = a
    }
    var body: some Scene {
        WindowGroup {
            Racine().environmentObject(store).tint(.sapin).font(.dm(.body)).foregroundStyle(Color.encre)
        }
    }
}

struct Racine: View {
    @EnvironmentObject var store: Store
    @State private var scan = false
    @AppStorage("apparence") private var apparence = Apparence.auto
    @AppStorage("fond") private var fond = Ambiance.defaut
    var body: some View {
        TabView(selection: $store.onglet) {
            Accueil(scan: $scan).tabItem { Label("Accueil", systemImage: "books.vertical.fill") }.tag(0)
            EcranEtageres(scan: $scan).tabItem { Label("Étagères", systemImage: "square.stack.3d.up.fill") }.tag(1)
            Lus().tabItem { Label("Lus", systemImage: "checkmark.circle.fill") }.tag(2)
            Chercher().tabItem { Label("Rechercher", systemImage: "magnifyingglass") }.tag(3)
        }
        .onAppear { apparence.appliquer() }
        .onChange(of: apparence) { _, a in a.appliquer() }
        .onChange(of: fond) { _, _ in store.objectWillChange.send() }
        .fullScreenCover(isPresented: $scan) { EcranScan() }
        .onOpenURL { u in store.erreur = store.importerEtDire(u) }
        .alert("Bibliothèque", isPresented: .init(get: { store.erreur != nil }, set: { if !$0 { store.erreur = nil } })) { Button("OK") {} } message: { Text(store.erreur ?? "") }
    }
}

struct Fond: View {
    @AppStorage("fond") private var fond = Ambiance.defaut
    var body: some View {
        Color.brume.ignoresSafeArea()
    }
}

struct Vide: View {
    let icone: String, titre: String, texte: String
    var action: (() -> Void)?
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icone).font(.system(size: 46)).foregroundStyle(Color.sapin)
            Text(titre).font(.dm(.title2, .bold)).foregroundStyle(Color.encre)
            Text(texte).foregroundStyle(Color.encre.opacity(0.75))
            if let action { BoutonScan(action: action).padding(.top, 6) }
        }
        .multilineTextAlignment(.center).frame(maxWidth: 420).padding(28).frame(maxWidth: .infinity)
    }
}

struct BoutonScan: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label("Scanner un livre", systemImage: "barcode.viewfinder").font(.dm(.headline, .semibold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 15)
                .background(Color.nuit, in: Capsule())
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
                .foregroundStyle(lu ? Color.sapin : Color.encre.opacity(0.55)).frame(width: 44, height: 44).contentShape(Rectangle())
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
    @AppStorage("prenom") private var prenom = ""
    private var salut: String {
        let h = Calendar.current.component(.hour, from: Date())
        let s = h >= 18 || h < 5 ? "Bonsoir" : "Bonjour"
        return prenom.isEmpty ? s : "\(s) \(prenom)"
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if store.d.livres.isEmpty {
                        Vide(icone: "books.vertical", titre: "Tes étagères sont vides", texte: "Scanne le code-barres au dos d'un livre pour le ranger ici.") { scan = true }.padding(.top, 50)
                    } else {
                        Text(store.enCours.isEmpty ? "Aucun livre en cours" : "\(store.enCours.count) livre\(store.enCours.count > 1 ? "s" : "") en cours").font(.dm(.body)).foregroundStyle(Color.gris).padding(.top, -10)
                        if store.enCours.isEmpty {
                            Text("Ouvre un livre de tes étagères et choisis « En cours », il apparaîtra ici.")
                                .foregroundStyle(Color.encre.opacity(0.75)).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.carte, in: RoundedRectangle(cornerRadius: 14))
                        }
                        ForEach(store.enCours) { l in carte(l) }
                        BoutonScan { scan = true }.padding(.top, 4)
                        Text("\(store.d.livres.count) livre\(store.d.livres.count > 1 ? "s" : ""), dont \(store.lus.count) lu\(store.lus.count > 1 ? "s" : "")")
                            .font(.dm(.subheadline)).foregroundStyle(Color.encre.opacity(0.7)).frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: 640).frame(maxWidth: .infinity).padding(.horizontal, 18).padding(.bottom, 24)
            }
            .background(Fond()).navigationTitle(salut)
            .toolbar { NavigationLink { Reglages() } label: { Image(systemName: "gearshape") }.accessibilityLabel("Réglages").accessibilityIdentifier("reglages") }
            .sheet(item: $ouvert) { l in FicheLivre(id: l.id) }
        }
    }

    private func carte(_ l: Livre) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Couverture(livre: l, largeur: 100)
            VStack(alignment: .leading, spacing: 4) {
                Text(l.titre).font(.dm(.title3, .semibold)).foregroundStyle(Color.encre).lineLimit(3)
                Text(l.auteur).font(.dm(.subheadline)).foregroundStyle(Color.encre.opacity(0.75)).lineLimit(2)
                MarquePage(livre: l, compact: true).padding(.top, 4)
                Spacer(minLength: 6)
                HStack(spacing: 8) {
                    Button { withAnimation(.snappy) { store.statut(l.id, .lu) } } label: {
                        Label("Fini", systemImage: "checkmark").font(.dm(.subheadline, .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 20).frame(height: 44).background(Color.vert, in: Capsule())
                    }
                    .buttonStyle(.plain).accessibilityLabel("J'ai fini \(l.titre)").accessibilityIdentifier("fini")
                    boutonCroix(l)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        }
        .padding(16).background(Color.carte, in: RoundedRectangle(cornerRadius: 24)).shadow(color: Color.charbon.opacity(0.08), radius: 9, y: 6).contentShape(Rectangle())
        .onTapGesture { ouvert = l }
    }

    private func boutonCroix(_ l: Livre) -> some View {
            Button { croix = l } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.encre)
                    .frame(width: 44, height: 44).background(Color.brume, in: Circle())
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

// MARK: Étagères

struct EcranEtageres: View {
    @EnvironmentObject var store: Store
    @Binding var scan: Bool
    @State private var filtre: UUID?
    @State private var ouvert: Livre?
    @State private var categories = false
    @State private var vraie = false
    @AppStorage("tri") private var ordre = Tri.auteurAZ
    @AppStorage("parCouverture") private var faces = false

    private var rayons: [Rayon] {
        let tri = store.d.livres.sorted(by: ordre.avant)
        var r = store.d.categories.map { c in Rayon(id: c.id.uuidString, nom: c.nom, livres: tri.filter { $0.categorie == c.id }) }
        r.append(Rayon(id: "sans", nom: "Sans catégorie", livres: tri.filter { $0.categorie == nil }))
        return r.filter { !$0.livres.isEmpty && (filtre == nil || $0.id == filtre?.uuidString) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
            Picker("Rangement", selection: $vraie) { Text("Par catégorie").tag(false); Text("Bibliothèque").tag(true) }
                .pickerStyle(.segmented).padding(.horizontal, 14).padding(.vertical, 8)
            if vraie { Bibliotheque { ouvert = $0 } } else {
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
            }
            }
            .onChange(of: store.localiser, initial: true) { _, l in if l != nil { vraie = true } }
            .background(Fond()).navigationTitle("Étagères").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { categories = true } label: { Image(systemName: "folder.badge.plus") }.accessibilityLabel("Catégories").accessibilityIdentifier("categories") }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Ranger par", selection: .init(get: { faces }, set: { f in withAnimation { store.presenter(parCouverture: f) } })) {
                            Label("Par tranche", systemImage: "books.vertical").tag(false); Label("Par couverture", systemImage: "book.closed").tag(true)
                        }
                        if !vraie { Picker("Trier", selection: $ordre) { ForEach(Tri.allCases) { Text($0.nom).tag($0) } } }
                    } label: { Image(systemName: "line.3.horizontal.decrease") }.accessibilityLabel("Affichage et tri").accessibilityIdentifier("affichage")
                }
                ToolbarItem(placement: .topBarTrailing) { Button { scan = true } label: { Image(systemName: "barcode.viewfinder") }.accessibilityLabel("Scanner un livre") }
            }
            .sheet(item: $ouvert) { l in FicheLivre(id: l.id) }
            .sheet(isPresented: $categories) { NavigationStack { Categories(fermable: true) } }
        }
    }

    private func puce(_ nom: String, _ id: UUID?) -> some View {
        Button { withAnimation(.snappy) { filtre = id } } label: {
            Text(nom).font(.dm(.subheadline, .medium)).foregroundStyle(filtre == id ? Color.white : Color.encre)
                .padding(.horizontal, 14).frame(minHeight: 38).background(filtre == id ? Color.vert : Color.carte, in: Capsule())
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
    /// nil : par date de lecture.
    @AppStorage("triLus") private var ordre: Tri?
    private var annees: [(String, [Livre])] {
        if let ordre { return [(ordre.nom, store.lus.sorted(by: ordre.avant))] }
        return         Dictionary(grouping: store.lus) { l in l.fini.map { String(Calendar.current.component(.year, from: $0)) } ?? "Sans date" }.sorted { $0.key > $1.key }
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
                                Text("\(a.0) · \(a.1.count) livre\(a.1.count > 1 ? "s" : "")").font(.dm(.headline, .semibold)).foregroundStyle(Color.sapin).textCase(nil)
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Fond()).navigationTitle("Livres lus")
            .toolbar {
                Menu { Picker("Trier", selection: $ordre) { Text("Par date de lecture").tag(Tri?.none); ForEach(Tri.allCases) { Text($0.nom).tag(Tri?.some($0)) } } } label: { Image(systemName: "arrow.up.arrow.down") }
                    .accessibilityLabel("Trier").accessibilityIdentifier("trier")
            }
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
                        Text(livre.titre).font(.dm(.body, .semibold)).foregroundStyle(Color.encre).lineLimit(2)
                        Text(livre.auteur).font(.dm(.subheadline)).foregroundStyle(Color.encre.opacity(0.75)).lineLimit(1)
                        Text(livre.statut == .enCours ? "\(store.nomCategorie(livre.categorie)) · En cours" : store.nomCategorie(livre.categorie))
                            .font(.dm(.caption)).foregroundStyle(Color.sapin).lineLimit(1)
                        if let ou = store.emplacement(livre.id) { HStack(spacing: 4) { Image(systemName: "location.fill"); Text(ou) }.font(.dm(.caption)).foregroundStyle(Color.gris).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("ligne")
            if let e = livre.evaluation { Pastille(note: e) }
            Coche(livre: livre)
        }
        .listRowBackground(Color.carte)
    }
}
