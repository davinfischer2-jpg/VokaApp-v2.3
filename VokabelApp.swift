import SwiftUI

@main struct VokabelApp: App {
    @StateObject var store = Store()
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(store) }
    }
}

struct Card: Identifiable, Codable {
    var id = UUID(); var front: String; var back: String; var lang: String; var correct = 0
}

@MainActor final class Store: ObservableObject {
    @Published var cards: [Card] = [] { didSet { if let d = try? JSONEncoder().encode(cards) { UserDefaults.standard.set(d, forKey: "cards") } } }
    init() { if let d = UserDefaults.standard.data(forKey: "cards"), let c = try? JSONDecoder().decode([Card].self, from: d) { cards = c } }
    var done: Bool { !cards.isEmpty && cards.allSatisfy { $0.correct >= 3 } }
    func resetProgress() { for i in cards.indices { cards[i].correct = 0 } }
}
