import SwiftUI
import Vision
import PhotosUI

struct ContentView: View {
    var body: some View {
        TabView {
            ScanView().tabItem { Label("Karten", systemImage: "camera") }
            QuizView().tabItem { Label("Lernen", systemImage: "graduationcap") }
        }
    }
}

// MARK: Scan + OCR
func parse(_ s: String, _ lang: String) -> Card? {
    for sep in [" – ", " - ", "=", ":", "\t", "–"] {
        let p = s.components(separatedBy: sep)
        if p.count >= 2 {
            let a = p[0].trimmingCharacters(in: .whitespaces)
            let b = p[1...].joined(separator: sep).trimmingCharacters(in: .whitespaces)
            if !a.isEmpty && !b.isEmpty { return Card(front: a, back: b, lang: lang) }
        }
    }
    return nil
}

func recognize(_ img: UIImage, lang: String) async -> [Card] {
    let n = UIGraphicsImageRenderer(size: img.size).image { _ in img.draw(at: .zero) }
    guard let cg = n.cgImage else { return [] }
    return await withCheckedContinuation { c in
        let r = VNRecognizeTextRequest { req, _ in
            let lines = (req.results as? [VNRecognizedTextObservation])?.compactMap { $0.topCandidates(1).first?.string } ?? []
            c.resume(returning: lines.compactMap { parse($0, lang) })
        }
        r.recognitionLevel = .accurate
        r.recognitionLanguages = [lang == "fr" ? "fr-FR" : "en-US", "de-DE"]
        DispatchQueue.global().async {
            do { try VNImageRequestHandler(cgImage: cg).perform([r]) } catch { c.resume(returning: []) }
        }
    }
}

struct Camera: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) var dismiss
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController(); p.sourceType = .camera; p.delegate = context.coordinator; return p
    }
    func updateUIViewController(_ u: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coord { Coord(self) }
    class Coord: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let p: Camera; init(_ p: Camera) { self.p = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let i = info[.originalImage] as? UIImage { p.onImage(i) }
            p.dismiss()
        }
    }
}

struct ScanView: View {
    @EnvironmentObject var store: Store
    @State var lang = "en"; @State var showCam = false; @State var pick: PhotosPickerItem?
    var body: some View {
        NavigationStack {
            List {
                Picker("Sprache", selection: $lang) { Text("Englisch").tag("en"); Text("Französisch").tag("fr") }.pickerStyle(.segmented)
                HStack {
                    Button("📷 Foto machen") { showCam = true }
                    Spacer()
                    PhotosPicker("🖼 Galerie", selection: $pick, matching: .images)
                }.buttonStyle(.borderless)
                Text("Format im Heft: „Wort – Übersetzung“ pro Zeile").font(.footnote).foregroundStyle(.secondary)
                ForEach(store.cards) { c in
                    HStack { Text(c.lang == "fr" ? "🇫🇷" : "🇬🇧"); Text(c.front); Spacer(); Text(c.back).foregroundStyle(.secondary) }
                }.onDelete { store.cards.remove(atOffsets: $0) }
            }
            .navigationTitle("Vokabeln (\(store.cards.count))")
            .sheet(isPresented: $showCam) { Camera { img in Task { store.cards += await recognize(img, lang: lang) } } }
            .onChange(of: pick) { item in
                Task { if let d = try? await item?.loadTransferable(type: Data.self), let i = UIImage(data: d) { store.cards += await recognize(i, lang: lang) } }
            }
        }
    }
}

// MARK: Quiz
struct QuizView: View {
    @EnvironmentObject var store: Store
    @State var idx: Int?; @State var mode = 0; @State var input = ""; @State var msg = ""; @State var options: [String] = []

    var card: Card? { idx.flatMap { store.cards.indices.contains($0) ? store.cards[$0] : nil } }

    func next() {
        let open = store.cards.indices.filter { store.cards[$0].correct < 3 }
        guard let i = open.randomElement() else { idx = nil; return }
        idx = i; mode = Int.random(in: 0...2); input = ""
        let c = store.cards[i]
        options = (store.cards.filter { $0.id != c.id }.map(\.back).shuffled().prefix(3) + [c.back]).shuffled()
    }
    func check(_ given: String) {
        guard let i = idx else { return }
        let c = store.cards[i]
        let want = mode == 2 ? c.front : c.back
        let ok = given.trimmingCharacters(in: .whitespaces).compare(want, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        if ok { store.cards[i].correct += 1; msg = "✅ Richtig" } else { msg = "❌ Richtig wäre: \(want)" }
        next()
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                ProgressView(value: Double(store.cards.map { min($0.correct, 3) }.reduce(0, +)), total: Double(max(store.cards.count * 3, 1)))
                if card == nil {
                    if store.done { Text("🎉 Alles 3× gelernt!").font(.title2) }
                    Button("Lernen starten") { store.resetProgress(); next() }
                        .buttonStyle(.borderedProminent).disabled(store.cards.isEmpty)
                }
                if let c = card {
                    Text(mode == 2 ? c.back : c.front).font(.largeTitle.bold())
                    Text(mode == 0 ? "Wähle die Übersetzung" : mode == 1 ? "Tippe die Übersetzung" : "Tippe das \(c.lang == "fr" ? "französische" : "englische") Wort").foregroundStyle(.secondary)
                    if mode == 0 {
                        ForEach(options, id: \.self) { o in Button(o) { check(o) }.buttonStyle(.bordered) }
                    } else {
                        TextField("Antwort", text: $input).textFieldStyle(.roundedBorder).autocorrectionDisabled().textInputAutocapitalization(.never)
                        Button("Prüfen") { check(input) }.buttonStyle(.borderedProminent)
                    }
                }
                Text(msg)
                Spacer()
            }.padding().navigationTitle("Lernen")
        }
    }
}
