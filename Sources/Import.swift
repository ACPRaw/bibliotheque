import SwiftUI
import UniformTypeIdentifiers

/// Le sélecteur de fichiers d'iOS, en mode copie : plus fiable pour une appli installée en IPA.
/// Présenté directement par la fenêtre : dans une feuille SwiftUI, il peut rester blanc.
@MainActor
final class ChoixFichier: NSObject, UIDocumentPickerDelegate {
    static let commun = ChoixFichier()
    private var choisi: ((URL) -> Void)?
    func ouvrir(_ f: @escaping (URL) -> Void) {
        choisi = f
        let c = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .plainText, .data], asCopy: true)
        c.delegate = self; c.shouldShowFileExtensions = true
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var v = scene?.keyWindow?.rootViewController
        while let p = v?.presentedViewController { v = p }
        v?.present(c, animated: true)
    }
    func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let u = urls.first else { return }
        // Laisse la fenêtre se fermer avant d'afficher le résultat.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [choisi] in choisi?(u) }
    }
}

/// Lit une sauvegarde de l'appli, ou une simple liste de livres venue d'ailleurs.
enum Import {
    enum Erreur: Error {
        case pasJSON(String), vide
        var texte: String {
            switch self {
            case .pasJSON(let d): "Ce fichier n'est pas un JSON valide ou il est incomplet. \(d)"
            case .vide: "Ce fichier est bien lisible, mais aucun livre n'a été trouvé dedans."
            }
        }
    }

    static func lire(_ brut: Data) throws -> Sauvegarde {
        let data = brut.starts(with: [0xEF, 0xBB, 0xBF]) ? brut.dropFirst(3) : brut
        if let s = try? JSONDecoder().decode(Sauvegarde.self, from: data) { return s }
        if let d = try? JSONDecoder().decode(Donnees.self, from: data), !d.livres.isEmpty { return Sauvegarde(donnees: d, couvertures: [:]) }
        let o: Any
        do { o = try JSONSerialization.jsonObject(with: Data(data), options: .fragmentsAllowed) }
        catch { throw Erreur.pasJSON((error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String ?? "") }
        var d = Donnees(); d.categories = []
        for l in liste(o) {
            func v(_ cles: String...) -> Any? { for c in cles { if let x = l[c], !(x is NSNull) { return x } }; return nil }
            func t(_ x: Any?) -> String {
                switch x {
                case let s as String: s.trimmingCharacters(in: .whitespacesAndNewlines)
                case let n as NSNumber: n.stringValue
                case let a as [Any]: a.map { t($0) }.filter { !$0.isEmpty }.joined(separator: ", ")
                case let m as [String: Any]: t(m["name"] ?? m["nom"])
                default: ""
                }
            }
            var x = Livre(titre: t(v("titre", "title", "nom", "name")), auteur: t(v("auteur", "auteurs", "author", "authors")))
            guard !x.titre.isEmpty else { continue }
            let code = t(v("isbn", "isbn13", "isbn_13", "isbn10", "ean")); x.isbn = ISBN.normaliser(code) ?? ""
            x.editeur = t(v("editeur", "publisher")); x.annee = t(v("annee", "year", "date", "publisheddate")).premier(#"\d{4}"#) ?? ""
            x.pages = Int(t(v("pages", "pagecount", "nombre de pages"))) ?? 0
            x.resume = t(v("resume", "description", "summary"))
            let n = t(v("notes", "commentaire", "comment", "review")); x.notes = n.isEmpty ? nil : n
            if let e = Double(t(v("evaluation")).replacingOccurrences(of: ",", with: ".")), (1...10).contains(e) { x.evaluation = Int(e.rounded()) }
            let s = t(v("statut", "status", "etat", "lu", "read")).simple
            if ["lu", "read", "termine", "finished", "true", "1", "oui"].contains(s) { x.statut = .lu }
            else if ["encours", "en cours", "reading", "currently-reading"].contains(s) { x.statut = .enCours }
            let c = t(v("categorie", "category", "categories", "genre"))
            if !c.isEmpty {
                if let k = d.categories.first(where: { $0.nom.simple == c.simple }) { x.categorie = k.id } else { let k = Categorie(nom: c); d.categories.append(k); x.categorie = k.id }
            }
            d.livres.append(x)
        }
        guard !d.livres.isEmpty else { throw Erreur.vide }
        return Sauvegarde(donnees: d, couvertures: [:])
    }

    /// La première liste d'objets qui ont un titre, où qu'elle soit. Clés en minuscules et sans accents.
    private static func liste(_ o: Any) -> [[String: Any]] {
        if let a = o as? [Any] {
            let m = a.compactMap { $0 as? [String: Any] }.map { Dictionary($0.map { ($0.key.simple, $0.value) }, uniquingKeysWith: { x, _ in x }) }
            let bons = m.filter { l in ["titre", "title", "nom", "name"].contains { l[$0] is String } }
            if !bons.isEmpty { return bons }
            for x in a { let r = liste(x); if !r.isEmpty { return r } }
        } else if let m = o as? [String: Any] {
            // Les livres d'abord : une liste de catégories a aussi des noms.
            for c in m.keys.sorted(by: { (rang($0), $0) < (rang($1), $1) }) where rang(c) < 9 { let r = liste(m[c]!); if !r.isEmpty { return r } }
        }
        return []
    }
    private static func rang(_ c: String) -> Int {
        let s = c.simple
        return ["livre", "book", "librar", "biblio"].contains { s.contains($0) } ? 0 : s.contains("categor") || s.contains("author") || s.contains("auteur") ? 9 : 1
    }
}

// Lecture tolérante : un champ absent prend sa valeur par défaut au lieu de faire échouer tout le fichier.
extension Livre {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        func g<T: Decodable>(_ k: CodingKeys, _ d: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: k)) ?? nil) ?? d }
        func o<T: Decodable>(_ k: CodingKeys) -> T? { (try? c.decodeIfPresent(T.self, forKey: k)) ?? nil }
        titre = try c.decode(String.self, forKey: .titre)
        id = try c.decode(UUID.self, forKey: .id)
        isbn = g(.isbn, ""); auteur = g(.auteur, ""); editeur = g(.editeur, ""); annee = g(.annee, ""); pages = g(.pages, 0); resume = g(.resume, "")
        categorie = o(.categorie); statut = g(.statut, .aLire); ajoute = g(.ajoute, Date()); fini = o(.fini); reliure = o(.reliure)
        teinte = o(.teinte); teinteAuto = o(.teinteAuto); tranche = o(.tranche); notes = o(.notes); evaluation = o(.evaluation); page = o(.page); face = o(.face)
    }
}
