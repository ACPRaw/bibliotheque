import SwiftUI
import PhotosUI
import Vision
import CoreImage.CIFilterBuiltins

/// Photographier la tranche ou la couverture d'un livre, la détourer et s'en servir sur l'étagère.
struct BoutonPhoto: View {
    enum Genre { case tranche, couverture }
    var genre = Genre.tranche
    let existe: Bool
    let pris: (UIImage) -> Void
    let retirer: () -> Void
    var occupe: Binding<Bool> = .constant(false)
    private struct Brut: Identifiable { let id = UUID(); let image: UIImage }
    @State private var appareil = false
    @State private var galerie = false
    @State private var choix: PhotosPickerItem?
    @State private var attente: UIImage?
    @State private var brut: Brut?
    private let essai = ProcessInfo.processInfo.arguments.contains("-photoTest")

    var body: some View {
        Menu {
            if essai || UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button { if essai { brut = Brut(image: genre == .tranche ? Demo.photo : Demo.photoCouverture) } else { appareil = true } } label: { Label("Prendre en photo", systemImage: "camera") }
            }
            Button { galerie = true } label: { Label("Choisir dans Photos", systemImage: "photo") }
            if existe { Button(role: .destructive, action: retirer) { Label("Retirer la photo", systemImage: "trash") } }
        } label: {
            Label(genre == .tranche ? "Tranche" : "Couverture", systemImage: existe ? "checkmark.circle.fill" : "camera.viewfinder")
                .font(.dm(.subheadline, .semibold)).foregroundStyle(Color.sapin).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 46).background(Color.sapin.opacity(0.12), in: Capsule())
        }
        .accessibilityLabel((existe ? "Changer la photo de la " : "Photographier la ") + (genre == .tranche ? "tranche" : "couverture")).accessibilityIdentifier(genre == .tranche ? "tranche" : "couverture")
        .fullScreenCover(isPresented: $appareil, onDismiss: { if let a = attente { attente = nil; brut = Brut(image: a) } }) { Appareil { attente = $0 }.ignoresSafeArea() }
        .photosPicker(isPresented: $galerie, selection: $choix, matching: .images)
        .onChange(of: choix) { _, c in
            guard let c else { return }
            choix = nil
            Task { if let d = try? await c.loadTransferable(type: Data.self), let i = UIImage(data: d) { brut = Brut(image: i) } }
        }
        .fullScreenCover(item: $brut) { b in Recadrage(image: b.image.reduite(1800), genre: genre, fini: pris) }
        .onChange(of: appareil || galerie || brut != nil) { _, o in occupe.wrappedValue = o }
    }
}

struct Recadrage: View {
    let image: UIImage
    var genre = BoutonPhoto.Genre.tranche
    let fini: (UIImage) -> Void
    @Environment(\.dismiss) private var fermer
    /// Coins en proportion de l'image : haut gauche, haut droit, bas droit, bas gauche.
    @State private var coins = [CGPoint(x: 0.38, y: 0.12), CGPoint(x: 0.62, y: 0.12), CGPoint(x: 0.62, y: 0.88), CGPoint(x: 0.38, y: 0.88)]
    var body: some View {
        VStack(spacing: 14) {
            Text(genre == .tranche ? "Place les 4 coins sur la tranche" : "Place les 4 coins sur la couverture").font(.dm(.title3, .bold)).padding(.top, 14)
            GeometryReader { g in
                let k = min(g.size.width / image.size.width, g.size.height / image.size.height)
                let t = CGSize(width: image.size.width * k, height: image.size.height * k)
                ZStack {
                    Image(uiImage: image).resizable().frame(width: t.width, height: t.height)
                    Path { p in p.addLines(coins.map { CGPoint(x: $0.x * t.width, y: $0.y * t.height) }); p.closeSubpath() }
                        .stroke(Color.white, lineWidth: 5).overlay(
                            Path { p in p.addLines(coins.map { CGPoint(x: $0.x * t.width, y: $0.y * t.height) }); p.closeSubpath() }.stroke(Color.sapin, lineWidth: 2.5))
                    ForEach(0..<4, id: \.self) { i in
                        Circle().fill(Color.sapin.opacity(0.35)).stroke(.white, lineWidth: 3).frame(width: 28, height: 28).frame(width: 56, height: 56).contentShape(Circle())
                            .position(x: coins[i].x * t.width, y: coins[i].y * t.height)
                            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("photo")).onChanged { v in
                                coins[i] = CGPoint(x: min(max(v.location.x / t.width, 0), 1), y: min(max(v.location.y / t.height, 0), 1))
                            })
                            .accessibilityLabel("Coin \(i + 1)")
                    }
                }
                .frame(width: t.width, height: t.height).coordinateSpace(name: "photo")
                .position(x: g.size.width / 2, y: g.size.height / 2)
            }
            HStack(spacing: 10) {
                Button { fermer() } label: { Text("Annuler").frame(maxWidth: .infinity, minHeight: 50).background(Color.carte, in: Capsule()) }
                Button { if let r = Tranche.redresser(image, coins, genre) { fini(r) }; fermer() } label: {
                    Text("Valider").foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 50).background(Color.vert, in: Capsule())
                }
            }
            .buttonStyle(.plain).font(.dm(.headline, .semibold))
        }
        .foregroundStyle(Color.encre).padding(.horizontal, 18).padding(.bottom, 10).background(Fond())
        .task { let i = image, g = genre; if g == .couverture { coins = [CGPoint(x: 0.16, y: 0.12), CGPoint(x: 0.84, y: 0.12), CGPoint(x: 0.84, y: 0.88), CGPoint(x: 0.16, y: 0.88)] }; if let c = await Task.detached(operation: { Tranche.detecter(i, g) }).value { withAnimation { coins = c } } }
    }
}

enum Tranche {
    /// Cherche le rectangle allongé le plus grand de la photo.
    static func detecter(_ image: UIImage, _ genre: BoutonPhoto.Genre = .tranche) -> [CGPoint]? {
        guard let cg = image.cgImage else { return nil }
        let r = VNDetectRectanglesRequest()
        r.minimumAspectRatio = genre == .tranche ? 0.03 : 0.5; r.maximumAspectRatio = genre == .tranche ? 0.5 : 1; r.minimumSize = 0.05; r.quadratureTolerance = 20; r.minimumConfidence = 0.5; r.maximumObservations = 8
        try? VNImageRequestHandler(cgImage: cg).perform([r])
        guard let o = r.results?.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }),
              max(o.boundingBox.width, o.boundingBox.height) > 0.35 else { return nil }
        return [o.topLeft, o.topRight, o.bottomRight, o.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) }
    }

    /// Redresse la perspective. Un livre photographié couché est relevé, titre de bas en haut.
    static func redresser(_ image: UIImage, _ c: [CGPoint], _ genre: BoutonPhoto.Genre = .tranche) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        func p(_ q: CGPoint) -> CGPoint { CGPoint(x: q.x * w, y: (1 - q.y) * h) }
        let f = CIFilter.perspectiveCorrection()
        f.inputImage = CIImage(cgImage: cg); f.topLeft = p(c[0]); f.topRight = p(c[1]); f.bottomRight = p(c[2]); f.bottomLeft = p(c[3])
        guard var o = f.outputImage, o.extent.width > 4, o.extent.height > 4 else { return nil }
        if genre == .tranche, o.extent.width > o.extent.height { o = o.oriented(.left) }
        guard let r = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return UIImage(cgImage: r)
    }
}
