import SwiftUI

struct Reglages: View {
    @EnvironmentObject var store: Store
    @AppStorage("reliure") private var reliure = Reliure.texte
    @AppStorage("vraiesTranches") private var vraies = true
    @AppStorage("prenom") private var prenom = ""
    @AppStorage("apparence") private var apparence = Apparence.auto
    @AppStorage("fond") private var fond = Ambiance.defaut
    @AppStorage("parCouverture") private var faces = false
    @State private var sauvegarde: URL?
    @State private var message: String?
    private let exemple: [Livre] = Array(Demo.livres([]).prefix(6))
    var body: some View {
        List {
            Section {
                Picker("Mode", selection: $apparence) { ForEach(Apparence.allCases) { Text($0.nom).tag($0) } }.pickerStyle(.segmented).accessibilityIdentifier("apparence")
                VStack(alignment: .leading, spacing: 10) {
                    Text("Couleur de fond")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 8)], spacing: 8) {
                        ForEach(Ambiance.choix, id: \.1) { c in
                            Button { fond = c.1 } label: {
                                Circle().fill(Ambiance.couleur(.fond, c.1)).overlay(Circle().stroke(fond == c.1 ? Color.encre : Color.encre.opacity(0.25), lineWidth: fond == c.1 ? 3 : 1)).frame(width: 38, height: 38).frame(width: 46, height: 46)
                            }.buttonStyle(.plain).accessibilityLabel("Fond \(c.0)").accessibilityAddTraits(fond == c.1 ? .isSelected : [])
                        }
                        ColorPicker("Autre couleur de fond", selection: .init(get: { Color(hex: UInt(fond)) }, set: { fond = Ambiance.hex($0) }), supportsOpacity: false).labelsHidden().frame(width: 46, height: 46)
                    }
                }.padding(.vertical, 4)
            } header: { titre("Apparence") } footer: {
                Text("« Auto » suit le mode clair ou sombre de l'iPhone. La couleur choisie est adoucie pour que les textes restent lisibles.").font(.dm(.caption)).foregroundStyle(Color.gris)
            }.listRowBackground(Color.carte)
            Section {
                HStack(alignment: .bottom, spacing: 1.5) { ForEach(exemple.prefix(faces ? 3 : 6)) { Dos(livre: neutre($0)) } }
                    .frame(maxWidth: .infinity).padding(.top, 14).listRowBackground(Color.piece).listRowInsets(.init())
                    .accessibilityHidden(true)
                Picker("Ranger les livres", selection: .init(get: { faces }, set: { store.presenter(parCouverture: $0) })) { Text("Par tranche").tag(false); Text("Par couverture").tag(true) }.pickerStyle(.segmented).listRowBackground(Color.carte)
                Picker("Reliure des livres", selection: $reliure) { ForEach(Reliure.allCases) { Text($0.nom).tag($0) } }
                    .pickerStyle(.inline).labelsHidden().listRowBackground(Color.carte)
                Toggle("Afficher les vraies tranches", isOn: $vraies).listRowBackground(Color.carte)
            } header: { titre("Reliure des livres") } footer: {
                Text("Une tranche photographiée remplace la reliure du livre. « Couverture » habille le dos avec l'image du livre. Tu peux aussi choisir une reliure et une couleur différentes sur la fiche de chaque livre.").font(.dm(.caption)).foregroundStyle(Color.gris)
            }
            Section { TextField("Ton prénom", text: $prenom).textContentType(.givenName).accessibilityIdentifier("prenom").listRowBackground(Color.carte) } header: { titre("Prénom affiché à l'accueil") }
            Section { NavigationLink("Gérer les catégories") { Categories() }.listRowBackground(Color.carte) } header: { titre("Rangement") }
            Section {
                Group {
                    if let sauvegarde { ShareLink(item: sauvegarde) { Label("Envoyer la sauvegarde", systemImage: "square.and.arrow.up") } }
                    else { Button { do { sauvegarde = try store.exporter() } catch { message = "Sauvegarde impossible : \(error.localizedDescription)" } } label: { Label("Préparer une sauvegarde", systemImage: "externaldrive") } }
                    Button { ChoixFichier.commun.ouvrir { message = store.importerEtDire($0) } } label: { Label("Importer un fichier JSON", systemImage: "arrow.counterclockwise") }
                }.listRowBackground(Color.carte)
            } header: { titre("Sauvegarde") } footer: {
                Text("Si l'import coince, ouvre l'appli Fichiers, garde le doigt sur ton fichier, touche Partager puis Bibliothèque. Tes livres restent sur cet appareil. Garde une sauvegarde dans Fichiers : supprimer l'application efface la bibliothèque.").font(.dm(.caption)).foregroundStyle(Color.gris)
            }
        }
        .scrollContentBackground(.hidden).background(Fond()).navigationTitle("Réglages").navigationBarTitleDisplayMode(.inline)
        .alert("Import et sauvegarde", isPresented: .init(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} } message: { Text(message ?? "") }
    }
    private func neutre(_ l: Livre) -> Livre { var x = l; x.statut = .aLire; return x }
    private func titre(_ t: String) -> some View { Text(t).font(.dm(.headline, .semibold)).foregroundStyle(Color.sapin).textCase(nil) }
}

struct Categories: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var fermer
    var fermable = false
    @State private var nouvelle = ""
    @State private var renomme: Categorie?
    @State private var nom = ""
    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Nouvelle catégorie", text: $nouvelle).onSubmit(ajouter).accessibilityIdentifier("nouvelle-categorie")
                    Button("Ajouter", action: ajouter).buttonStyle(.borderless).disabled(nouvelle.trimmingCharacters(in: .whitespaces).isEmpty)
                }.listRowBackground(Color.carte)
            }
            Section {
                ForEach(store.d.categories) { c in
                    Button { nom = c.nom; renomme = c } label: {
                        HStack { Text(c.nom).foregroundStyle(Color.encre); Spacer(); Text("\(store.d.livres.filter { $0.categorie == c.id }.count)").foregroundStyle(Color.encre.opacity(0.6)) }
                    }.listRowBackground(Color.carte)
                }
                .onDelete { s in s.map { store.d.categories[$0].id }.forEach(store.supprimerCategorie) }
                .onMove(perform: store.deplacerCategories)
            } footer: { Text("Touche une catégorie pour la renommer. Si tu en supprimes une, ses livres passent dans « Sans catégorie ».").font(.dm(.caption)).foregroundStyle(Color.gris) }
        }
        .scrollContentBackground(.hidden).background(Fond()).navigationTitle("Catégories").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if fermable { ToolbarItem(placement: .topBarLeading) { Button("Fermer") { fermer() } } }
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
        }
        .environment(\.locale, Locale(identifier: "fr_FR"))
        .alert("Renommer", isPresented: .init(get: { renomme != nil }, set: { if !$0 { renomme = nil } }), presenting: renomme) { c in
            TextField("Nom", text: $nom)
            Button("Enregistrer") { store.renommer(c.id, nom) }
            Button("Annuler", role: .cancel) {}
        }
    }
    private func ajouter() { store.ajouterCategorie(nouvelle); nouvelle = "" }
}
