import SwiftUI
import AVFoundation

struct EcranScan: View {
    enum Etape {
        case attente, recherche(String), trouve(Livre, UIImage?), deja(Livre), absent(String, panne: Bool)
        var enAttente: Bool { if case .attente = self { true } else { false } }
    }
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var fermer
    @AppStorage("derniereCategorie") private var derniere = ""
    @State private var etape = Etape.attente
    @State private var lampe = false
    @State private var acces = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var saisie = false
    @State private var code = ""
    @State private var formulaire: Livre?
    @State private var categorie: UUID?
    @State private var statut = Statut.aLire
    @State private var ajoutes = 0
    @State private var tranche: UIImage?
    @State private var couverture: UIImage?
    @State private var occupe = false
    private let camera = AVCaptureDevice.default(for: .video)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if camera != nil, acces == .authorized {
                Camera(actif: etape.enAttente && !saisie && formulaire == nil, pause: occupe || formulaire != nil, lampe: lampe) { recu($0) }.ignoresSafeArea()
                if etape.enAttente { RoundedRectangle(cornerRadius: 16).stroke(Color.sapin, lineWidth: 3).frame(width: 280, height: 150).accessibilityHidden(true) }
            }
            VStack(spacing: 0) {
                HStack {
                    rond("xmark", "Fermer") { fermer() }
                    Spacer()
                    if ajoutes > 0 { Text("\(ajoutes) ajouté\(ajoutes > 1 ? "s" : "")").font(.dm(.headline, .semibold)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 8).background(Color.ruban, in: Capsule()) }
                    Spacer()
                    if camera?.hasTorch == true { rond(lampe ? "flashlight.on.fill" : "flashlight.off.fill", "Lampe") { lampe.toggle() } } else { Color.clear.frame(width: 46, height: 46) }
                }
                .padding(.horizontal, 16).padding(.top, 8)
                Spacer()
                panneau.frame(maxWidth: 560)
            }
        }
        .task {
            categorie = UUID(uuidString: derniere).flatMap { i in store.d.categories.contains { $0.id == i } ? i : nil }
            if acces == .notDetermined { _ = await AVCaptureDevice.requestAccess(for: .video); acces = AVCaptureDevice.authorizationStatus(for: .video) }
        }
        .alert("Numéro ISBN", isPresented: $saisie) {
            TextField("978…", text: $code).keyboardType(.numbersAndPunctuation)
            Button("Chercher") { if ISBN.normaliser(code) != nil { recu(code) } else { etape = .absent(code, panne: false) } }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Il est imprimé au dos du livre, près du code-barres.") }
        .sheet(item: $formulaire) { l in Formulaire(livre: l) { ajoutes += 1; etape = .attente } }
    }

    @ViewBuilder private var panneau: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch etape {
            case .attente:
                Text(consigne).font(.dm(.headline, .semibold)).frame(maxWidth: .infinity).multilineTextAlignment(.center)
                if acces == .denied { bouton("Ouvrir les réglages de l'iPhone", plein: true) { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) } }
                HStack(spacing: 10) {
                    bouton("Taper l'ISBN") { code = ""; saisie = true }
                    bouton("Ajouter à la main") { formulaire = Livre(categorie: categorie) }
                }
            case .recherche(let i):
                HStack(spacing: 12) { ProgressView(); Text("Recherche du livre \(i)…") }.frame(maxWidth: .infinity, minHeight: 60)
            case .trouve(let l, let img):
                entete(l, couverture ?? img)
                HStack(spacing: 10) {
                    BoutonPhoto(genre: .couverture, existe: couverture != nil, pris: { couverture = $0 }, retirer: { couverture = nil }, occupe: $occupe)
                    BoutonPhoto(genre: .tranche, existe: tranche != nil, pris: { tranche = $0 }, retirer: { tranche = nil }, occupe: $occupe)
                }
                ChoixCategorie(choix: $categorie)
                Picker("Statut", selection: $statut) { ForEach(Statut.allCases) { Text($0.nom).tag($0) } }.pickerStyle(.segmented)
                HStack(spacing: 10) {
                    bouton("Annuler") { etape = .attente }
                    bouton("Ajouter", plein: true) { ajouter(l, img) }
                }
            case .deja(let l):
                entete(l, store.image(l.id))
                Text("Ce livre est déjà dans ta bibliothèque, rayon \(store.nomCategorie(l.categorie)).").foregroundStyle(Color.encre.opacity(0.8))
                bouton("Scanner un autre livre", plein: true) { etape = .attente }
            case .absent(let i, let panne):
                Text(panne ? "Pas de réponse des catalogues" : "Livre introuvable").font(.dm(.title3, .bold))
                Text(panne ? "Vérifie ta connexion internet, puis réessaie." : (ISBN.normaliser(i) == nil ? "Le numéro \(i) n'est pas un ISBN valide." : "Aucun catalogue ne connaît le numéro \(i). Tu peux remplir la fiche toi-même.")).foregroundStyle(Color.encre.opacity(0.8))
                HStack(spacing: 10) {
                    bouton("Remplir la fiche", plein: !panne) { formulaire = Livre(isbn: i, categorie: categorie) }
                    if panne { bouton("Réessayer", plein: true) { recu(i) } } else { bouton("Scanner") { etape = .attente } }
                }
            }
        }
        .foregroundStyle(Color.encre).padding(18).background(Color.brume, in: RoundedRectangle(cornerRadius: 22)).padding(12)
    }

    private var consigne: String {
        if camera == nil { return "Pas d'appareil photo ici. Tape l'ISBN du livre." }
        if acces == .denied || acces == .restricted { return "L'accès à l'appareil photo est refusé." }
        return "Vise le code-barres au dos du livre"
    }

    private func entete(_ l: Livre, _ img: UIImage?) -> some View {
        HStack(alignment: .top, spacing: 14) {
            if let img { Image(uiImage: img).resizable().scaledToFill().frame(width: 74, height: 111).clipShape(RoundedRectangle(cornerRadius: 4)) } else { Couverture(livre: l, largeur: 74) }
            VStack(alignment: .leading, spacing: 4) {
                Text(l.titre).font(.dm(.title3, .bold)).lineLimit(3).accessibilityIdentifier("trouve")
                Text(l.auteur).foregroundStyle(Color.encre.opacity(0.8)).lineLimit(2)
                Text([l.editeur, l.annee].filter { !$0.isEmpty }.joined(separator: " · ")).font(.dm(.caption)).foregroundStyle(Color.encre.opacity(0.65))
            }
            Spacer(minLength: 0)
        }
    }

    private func bouton(_ t: String, plein: Bool = false, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(t).font(.dm(.subheadline, .semibold)).foregroundStyle(plein ? Color.white : Color.encre)
                .frame(maxWidth: .infinity, minHeight: 48).background(plein ? Color.vert : Color.carte, in: Capsule())
        }.buttonStyle(.plain)
    }

    private func rond(_ i: String, _ nom: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Image(systemName: i).font(.dm(.headline, .semibold)).foregroundStyle(.white).frame(width: 46, height: 46).background(.black.opacity(0.55), in: Circle()) }
            .buttonStyle(.plain).accessibilityLabel(nom)
    }

    private func recu(_ brut: String) {
        // Un produit autre qu'un livre (code qui ne commence pas par 978 ou 979) est ignoré.
        guard let isbn = ISBN.normaliser(brut) else { return }
        if case .recherche = etape { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if let l = store.parISBN(isbn) { etape = .deja(l); return }
        etape = .recherche(isbn); statut = .aLire; tranche = nil; couverture = nil
        Task {
            switch await Catalogue.chercher(isbn) {
            case .trouve(let f):
                etape = .trouve(Livre(isbn: isbn, titre: f.titre, auteur: f.auteur, editeur: f.editeur, annee: f.annee, pages: f.pages, resume: f.resume), f.image)
            case .rien: etape = .absent(isbn, panne: false)
            case .panne: etape = .absent(isbn, panne: true)
            }
        }
    }

    private func ajouter(_ livre: Livre, _ img: UIImage?) {
        var l = livre
        l.categorie = categorie; l.statut = statut; l.fini = statut == .lu ? Date() : nil
        derniere = categorie?.uuidString ?? ""
        store.garder(l, image: couverture ?? img, tranche: tranche)
        ajoutes += 1; etape = .attente
    }
}

struct Camera: UIViewRepresentable {
    let actif: Bool, pause: Bool, lampe: Bool
    let recu: (String) -> Void

    final class Vue: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var apercu: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let c = apercu.connection, let o = window?.windowScene?.interfaceOrientation else { return }
            let a: CGFloat = switch o { case .landscapeRight: 0; case .landscapeLeft: 180; case .portraitUpsideDown: 270; default: 90 }
            if c.isVideoRotationAngleSupported(a) { c.videoRotationAngle = a }
        }
    }

    final class Lecteur: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let session = AVCaptureSession()
        let file = DispatchQueue(label: "camera")
        var appareil: AVCaptureDevice?
        var actif = true
        var recu: (String) -> Void = { _ in }
        func demarrer() {
            file.async { [self] in
                // L'objectif multiple fait la mise au point de près sur les iPhone Pro.
                guard let d = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back) ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back) ?? AVCaptureDevice.default(for: .video),
                      let e = try? AVCaptureDeviceInput(device: d) else { return }
                let s = AVCaptureMetadataOutput()
                session.beginConfiguration()
                if session.canAddInput(e) { session.addInput(e) }
                if session.canAddOutput(s) {
                    session.addOutput(s)
                    s.setMetadataObjectsDelegate(self, queue: .main)
                    s.metadataObjectTypes = [.ean13].filter { s.availableMetadataObjectTypes.contains($0) }
                }
                session.commitConfiguration()
                if (try? d.lockForConfiguration()) != nil {
                    if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
                    if let z = d.virtualDeviceSwitchOverVideoZoomFactors.first { d.videoZoomFactor = CGFloat(truncating: z) }
                    d.unlockForConfiguration()
                }
                appareil = d
                session.startRunning()
            }
        }
        /// Libère l'appareil photo pendant qu'on photographie une tranche ou une couverture.
        func pause(_ oui: Bool) {
            file.async { [self] in
                guard appareil != nil else { return }
                if oui, session.isRunning { session.stopRunning() } else if !oui, !session.isRunning { session.startRunning() }
            }
        }
        func arreter() { file.async { [session] in session.stopRunning() } }
        func lampe(_ on: Bool) {
            file.async { [self] in
                guard let d = appareil, d.hasTorch, d.isTorchActive != on, (try? d.lockForConfiguration()) != nil else { return }
                d.torchMode = on ? .on : .off; d.unlockForConfiguration()
            }
        }
        func metadataOutput(_ o: AVCaptureMetadataOutput, didOutput m: [AVMetadataObject], from c: AVCaptureConnection) {
            guard actif, let s = m.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first(where: { ISBN.normaliser($0) != nil }) else { return }
            actif = false
            recu(s)
        }
    }

    func makeCoordinator() -> Lecteur { Lecteur() }
    func makeUIView(context: Context) -> Vue {
        let v = Vue()
        v.apercu.session = context.coordinator.session; v.apercu.videoGravity = .resizeAspectFill
        context.coordinator.demarrer()
        return v
    }
    func updateUIView(_ v: Vue, context: Context) {
        context.coordinator.recu = recu; context.coordinator.actif = actif; context.coordinator.pause(pause); context.coordinator.lampe(lampe)
    }
    static func dismantleUIView(_ v: Vue, coordinator: Lecteur) { coordinator.arreter() }
}
