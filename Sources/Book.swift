import SwiftUI
import PhotosUI

struct FicheLivre: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var fermer
    let id: UUID
    @State private var modifier = false
    @State private var supprimer = false
    var body: some View {
        NavigationStack {
            ScrollView {
                if let l = store.livre(id) {
                    VStack(spacing: 22) {
                        Couverture(livre: l, largeur: 150).padding(.top, 8)
                        VStack(spacing: 5) {
                            Text(l.titre).font(.dm(.title2, .bold)).foregroundStyle(Color.encre)
                            if !l.auteur.isEmpty { Text(l.auteur).foregroundStyle(Color.encre.opacity(0.85)) }
                            let infos = [l.editeur, l.annee, l.pages > 0 ? "\(l.pages) pages" : ""].filter { !$0.isEmpty }
                            if !infos.isEmpty { Text(infos.joined(separator: " · ")).font(.dm(.subheadline)).foregroundStyle(Color.encre.opacity(0.65)) }
                        }
                        .multilineTextAlignment(.center)
                        VStack(alignment: .leading, spacing: 12) {
                            Picker("Statut", selection: .init(get: { l.statut }, set: { s in withAnimation { store.statut(id, s) } })) {
                                ForEach(Statut.allCases) { Text($0.nom).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            HStack {
                                Text(l.statut == .lu ? "Lu\(l.fini.map { " le " + $0.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "fr_FR"))) } ?? "")" : "J'ai lu ce livre")
                                Spacer(); Coche(livre: l)
                            }
                            Divider()
                            ChoixCategorie(choix: .init(get: { l.categorie }, set: { c in store.changer(id) { $0.categorie = c } }))
                        }
                        .bloc()
                        if l.statut != .lu { MarquePage(livre: l).bloc() }
                        Avis(livre: l)
                        if let ou = store.emplacement(id) {
                            Button { fermer(); store.localiser = id; store.onglet = 1 } label: {
                                HStack { Label(ou, systemImage: "location.fill"); Spacer(); Text("Voir").font(.dm(.body, .semibold)).foregroundStyle(Color.sapin) }.contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("localiser").bloc()
                        }
                        apparence(l)
                        if !l.resume.isEmpty {
                            VStack(alignment: .leading, spacing: 8) { Text("Résumé").font(.dm(.headline, .semibold)); Text(l.resume).font(.dm(.callout)).opacity(0.85) }.bloc()
                        }
                        Button(role: .destructive) { supprimer = true } label: { Label("Supprimer de la bibliothèque", systemImage: "trash").frame(minHeight: 44) }
                            .confirmationDialog("Supprimer « \(l.titre) » ?", isPresented: $supprimer, titleVisibility: .visible) {
                                Button("Supprimer", role: .destructive) { fermer(); store.supprimer(id) }
                                Button("Annuler", role: .cancel) {}
                            }
                    }
                    .foregroundStyle(Color.encre).frame(maxWidth: 600).frame(maxWidth: .infinity).padding(18)
                }
            }
            .background(Fond()).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Modifier") { modifier = true } }
                ToolbarItem(placement: .topBarTrailing) { Button("Fermer") { fermer() } }
            }
            .sheet(isPresented: $modifier) { if let l = store.livre(id) { Formulaire(livre: l) } }
        }
    }

    private func apparence(_ l: Livre) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sur l'étagère").font(.dm(.headline, .semibold))
            Text("Photographie la couverture et la tranche, puis choisis comment ranger le livre.").font(.dm(.subheadline)).foregroundStyle(Color.gris)
            HStack(spacing: 10) {
                BoutonPhoto(genre: .couverture, existe: store.image(id) != nil, pris: { store.poserCouverture(id, $0) }, retirer: { store.poserCouverture(id, nil) })
                BoutonPhoto(genre: .tranche, existe: l.tranche != nil, pris: { store.poserTranche(id, $0) }, retirer: { store.poserTranche(id, nil) })
            }
            Picker("Rangé par", selection: .init(get: { l.face }, set: { f in withAnimation { store.changer(id) { $0.face = f } } })) {
                Text("Auto").tag(Bool?.none); Text("Couverture").tag(Bool?.some(true)); Text("Tranche").tag(Bool?.some(false))
            }.pickerStyle(.segmented).accessibilityIdentifier("range-par")
            Divider()
            HStack(alignment: .center, spacing: 18) {
                Dos(livre: l)
                VStack(alignment: .leading, spacing: 12) {
                    Menu {
                        Picker("Reliure", selection: .init(get: { l.reliure }, set: { r in store.changer(id) { $0.reliure = r } })) {
                            Text("Comme les autres").tag(Reliure?.none)
                            ForEach(Reliure.allCases) { Text($0.nom).tag(Reliure?.some($0)) }
                        }
                    } label: { HStack(spacing: 6) { Text(l.reliure?.nom ?? "Reliure : comme les autres").multilineTextAlignment(.leading); Image(systemName: "chevron.up.chevron.down").font(.dm(.caption)) }.frame(minHeight: 40) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 6)], spacing: 6) {
                        pastille(l, nil, "Automatique")
                        ForEach(Teintes.liste.indices, id: \.self) { pastille(l, $0, Teintes.liste[$0].0) }
                    }
                }
            }
        }
        .bloc()
    }

    private func pastille(_ l: Livre, _ i: Int?, _ nom: String) -> some View {
        Button { store.changer(id) { $0.teinte = i } } label: {
            ZStack {
                if let i { Circle().fill(Color(hex: Teintes.liste[i].1)) } else { Circle().fill(Color.brume); Image(systemName: "wand.and.stars").foregroundStyle(Color.encre).font(.dm(.caption)) }
                Circle().stroke(l.teinte == i ? Color.encre : Color.encre.opacity(0.2), lineWidth: l.teinte == i ? 3 : 1)
            }
            .frame(width: 32, height: 32).frame(width: 36, height: 40)
        }
        .buttonStyle(.plain).accessibilityLabel("Couleur \(nom)")
    }
}

/// La page en cours, à toucher pour la changer.
struct MarquePage: View {
    @EnvironmentObject var store: Store
    let livre: Livre
    var compact = false
    @State private var saisie = false
    @State private var page = ""
    @State private var pages = ""
    private let couleur = Color(hex: 0xB4583C)
    var body: some View {
        Button { page = livre.page.map(String.init) ?? ""; pages = livre.pages > 0 ? String(livre.pages) : ""; saisie = true } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Image(systemName: livre.page == nil ? "bookmark" : "bookmark.fill").foregroundStyle(couleur)
                    Text(texte).font(.dm(compact ? .subheadline : .body, .semibold)).foregroundStyle(Color.encre).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if !compact { Text(livre.page == nil ? "Poser" : "Changer").font(.dm(.body, .semibold)).foregroundStyle(Color.sapin) }
                }
                if let a = livre.avancement {
                    Capsule().fill(Color.encre.opacity(0.12)).frame(height: 6)
                        .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(couleur).frame(width: max(6, g.size.width * a)) } }
                }
            }
            .frame(minHeight: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("marque-page").accessibilityLabel("Marque-page, \(texte)")
        .alert("Où en es-tu ?", isPresented: $saisie) {
            TextField("Page en cours", text: $page).keyboardType(.numberPad)
            TextField("Nombre de pages du livre", text: $pages).keyboardType(.numberPad)
            Button("Enregistrer") { withAnimation { store.marquer(livre.id, page: Int(page) ?? 0, pages: Int(pages)) } }
            if livre.page != nil { Button("Enlever le marque-page", role: .destructive) { withAnimation { store.marquer(livre.id, page: 0) } } }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Page en cours, puis nombre total de pages.") }
    }
    private var texte: String {
        guard let p = livre.page else { return compact ? "Poser un marque-page" : "Pas de marque-page" }
        return livre.pages > 0 ? "Page \(p) sur \(livre.pages)" : "Page \(p)"
    }
}

/// Évaluation colorée et notes personnelles.
struct Avis: View {
    @EnvironmentObject var store: Store
    let livre: Livre
    @State private var notes = ""
    @FocusState private var saisie: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Mon avis").font(.dm(.headline, .semibold)); Spacer()
                if let e = livre.evaluation { Pastille(note: e) }
            }
            HStack(spacing: 3) {
                ForEach(1...10, id: \.self) { n in
                    let plein = n <= (livre.evaluation ?? 0)
                    Button { withAnimation(.snappy) { store.changer(livre.id) { $0.evaluation = $0.evaluation == n ? nil : n } } } label: {
                        Text("\(n)").font(.dmFixe(13, .bold)).foregroundStyle(plein ? Evaluation.texte(n) : Color.encre)
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .background(Evaluation.fond(n).opacity(plein ? 1 : 0.22), in: RoundedRectangle(cornerRadius: 9)).frame(height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("\(n) sur 10").accessibilityIdentifier("eval-\(n)")
                    .accessibilityAddTraits(livre.evaluation == n ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: livre.evaluation)
            TextField("Mes notes sur ce livre…", text: $notes, axis: .vertical).lineLimit(3...12).focused($saisie).accessibilityIdentifier("notes")
                .padding(12).background(Color.brume, in: RoundedRectangle(cornerRadius: 14))
            if saisie { Button("Enregistrer les notes") { saisie = false }.font(.dm(.subheadline, .semibold)).foregroundStyle(Color.sapin).frame(maxWidth: .infinity, minHeight: 40) }
        }
        .bloc()
        .onAppear { notes = livre.notes ?? "" }
        .onChange(of: saisie) { _, s in if !s { garder() } }
        .onDisappear(perform: garder)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in garder() }
    }
    private func garder() {
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if n != (livre.notes ?? "") { store.changer(livre.id) { $0.notes = n.isEmpty ? nil : n } }
    }
}

extension View {
    func bloc() -> some View { frame(maxWidth: .infinity, alignment: .leading).padding(16).background(Color.carte, in: RoundedRectangle(cornerRadius: 22)) }
}

struct ChoixCategorie: View {
    @EnvironmentObject var store: Store
    @Binding var choix: UUID?
    @State private var nouvelle = false
    @State private var nom = ""
    var body: some View {
        HStack {
            Text("Catégorie")
            Spacer()
            Menu {
                Picker("Catégorie", selection: $choix) {
                    Text("Sans catégorie").tag(UUID?.none)
                    ForEach(store.d.categories) { Text($0.nom).tag(UUID?.some($0.id)) }
                }
                Button { nom = ""; nouvelle = true } label: { Label("Nouvelle catégorie", systemImage: "plus") }
            } label: { HStack(spacing: 6) { Text(store.nomCategorie(choix)).lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(.dm(.caption)) }.frame(minHeight: 40) }
            .accessibilityIdentifier("choix-categorie")
        }
        .alert("Nouvelle catégorie", isPresented: $nouvelle) {
            TextField("Nom", text: $nom)
            Button("Ajouter") { if let i = store.ajouterCategorie(nom) { choix = i } }
            Button("Annuler", role: .cancel) {}
        }
    }
}

/// Ajout à la main ou correction d'une fiche.
struct Formulaire: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var fermer
    @State var livre: Livre
    @State private var image: UIImage?
    var apres: () -> Void = {}
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titre", text: $livre.titre, axis: .vertical).accessibilityIdentifier("titre")
                    TextField("Auteur", text: $livre.auteur).accessibilityIdentifier("auteur")
                    TextField("Éditeur", text: $livre.editeur)
                    TextField("Année", text: $livre.annee).keyboardType(.numberPad)
                    LabeledContent("Pages") { TextField("0", value: $livre.pages, format: .number.grouping(.never)).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                    TextField("ISBN", text: $livre.isbn).keyboardType(.numbersAndPunctuation)
                }
                Section { ChoixCategorie(choix: $livre.categorie) }
                Section("Couverture") {
                    if let i = image ?? store.image(livre.id) { Image(uiImage: i).resizable().scaledToFit().frame(height: 150).frame(maxWidth: .infinity) }
                    BoutonPhoto(genre: .couverture, existe: image != nil, pris: { image = $0 }, retirer: { image = nil })
                }
                Section("Résumé") { TextField("Résumé", text: $livre.resume, axis: .vertical).lineLimit(3...10) }
            }
            .scrollContentBackground(.hidden).background(Fond())
            .navigationTitle(store.livre(livre.id) == nil ? "Nouveau livre" : "Modifier").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { fermer() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        if let n = ISBN.normaliser(livre.isbn) { livre.isbn = n }
                        livre.titre = livre.titre.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.garder(livre, image: image); fermer(); apres()
                    }
                    .disabled(livre.titre.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct Appareil: UIViewControllerRepresentable {
    let pris: (UIImage) -> Void
    @Environment(\.dismiss) private var fermer
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController(); c.sourceType = .camera; c.delegate = context.coordinator; return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Delegue { Delegue(self) }
    final class Delegue: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let vue: Appareil
        init(_ v: Appareil) { vue = v }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let i = info[.originalImage] as? UIImage { vue.pris(i) }
            vue.fermer()
        }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { vue.fermer() }
    }
}
