import Foundation

public struct HistoryItem: Identifiable, Codable {
    public var id: UUID = UUID()
    public var timestamp: Date = Date()
    public var text: String
    public var duration: Double
    
    public init(text: String, duration: Double) {
        self.id = UUID()
        self.timestamp = Date()
        self.text = text
        self.duration = duration
    }
}

public final class HistoryStore: ObservableObject {
    public static let shared = HistoryStore()
    
    @Published public var items: [HistoryItem] = []
    
    private let storageKey = "ElevenSpoken_History_Items"
    private let maxItems = 50
    
    init() {
        load()
    }
    
    public func add(text: String, duration: Double) {
        let item = HistoryItem(text: text, duration: duration)
        DispatchQueue.main.async {
            self.items.insert(item, at: 0)
            if self.items.count > self.maxItems {
                self.items = Array(self.items.prefix(self.maxItems))
            }
            self.save()
        }
    }
    
    public func clear() {
        DispatchQueue.main.async {
            self.items.removeAll()
            self.save()
        }
    }
    
    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
    
    private func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let list = try? JSONDecoder().decode([HistoryItem].self, from: data) {
            self.items = list
        }
    }
}
