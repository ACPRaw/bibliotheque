import SwiftUI
import PhotosUI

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
    var meuble: UUID?
    var fini: (UUID) -> Void = { _ in }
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
                    VStack { Vide(icone: "text.magnifyingglass", titre: "Aucune tranche lue", texte: "Rapproche-toi, évite les reflets et cadre une seule étagère à la fois."); boutons }.padding(18)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Fond()).foregroundStyle(Color.encre)
            .navigationTitle("Photo de la bibliothèque").navigationBarTitleDisplayMode(.inline)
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
                    Label("Une étagère par photo donne le meilleur résultat", systemImage: "1.circle.fill")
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
                } header: { Text("Étagère \(i + 1)").font(.dm(.headline, .semibold)).foregroundStyle(Color.sapin).textCase(nil) }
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
        let p = rangs.compactMap { r -> Planche? in
            let places = r.reperes.filter(\.garder).map { x -> Place in
                var id = x.livre
                if let t = x.neuf { var l = t.livre; l.categorie = categorie; store.garder(l); neufs.append(l.id); id = l.id }
                return Place(livre: id, texte: x.titre, cadre: [x.cadre.minX, x.cadre.minY, x.cadre.width, x.cadre.height], pente: x.pente)
            }
            return places.isEmpty ? nil : Planche(photo: photo, zone: [r.zone.minX, r.zone.minY, r.zone.width, r.zone.height], places: places)
        }
        if let m = store.ajouterPlanches(p, photo: image, dans: meuble) { fini(m) }
        Task { [store] in for id in neufs { await store.completer(id) } }
        fermer()
    }
}
