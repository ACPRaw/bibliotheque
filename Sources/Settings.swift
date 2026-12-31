import SwiftUI

struct Reglages: View {
    @EnvironmentObject var store: Store
    @AppStorage("reliure") private var reliure = Reliure.texte
    @AppStorage("vraiesTranches") private var vraies = true
    @AppStorage("prenom") private var prenom = ""
    @State private var sauvegarde: URL?
    @State private var importer = false
    @State private var message: String?
    private let exemple: [Livre] = Array(Demo.livres([]).prefix(6))
    var body: some View {
        List {
            Section {
                HStack(alignment: .bottom, spacing: 1.5) { ForEach(exemple) { Dos(livre: neutre($0)) } }
                    .frame(maxWidth: .infinity).padding(.top, 14).listRowBackground(Color(hex: 0xD6E1DB)).listRowInsets(.init())
                    .accessibilityHidden(true)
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
                    Button { importer = true } label: { Label("Restaurer une sauvegarde", systemImage: "arrow.counterclockwise") }
                }.listRowBackground(Color.carte)
            } header: { titre("Sauvegarde") } footer: {
                Text("Tes livres restent sur cet appareil. Garde une sauvegarde dans Fichiers : supprimer l'application efface la bibliothèque.").font(.dm(.caption)).foregroundStyle(Color.gris)
            }
        }
        .scrollContentBackground(.hidden).background(Fond()).navigationTitle("Réglages").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importer, allowedContentTypes: [.json]) { r in
            do { let n = try store.importer(r.get()); message = n == 0 ? "Tous ces livres étaient déjà là." : "\(n) livre\(n > 1 ? "s ajoutés" : " ajouté")." }
            catch { message = "Ce fichier n'est pas une sauvegarde de la bibliothèque." }
        }
        .alert("Sauvegarde", isPresented: .init(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} } message: { Text(message ?? "") }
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
