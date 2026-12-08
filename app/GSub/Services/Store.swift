import Foundation

/// Egy párosított konzol, ahogy a telefonon elmentjük.
struct SavedConsole: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var host: String
    var ps5: Bool
    var registKey: Data
    var morning: Data
    var serverMac: Data

    var engineConsole: GSRegisteredConsole {
        let console = GSRegisteredConsole()
        console.ps5 = ps5
        console.nickname = name
        console.registKey = registKey
        console.morning = morning
        console.serverMac = serverMac
        return console
    }
}

/// Az app adatai: PSN-azonosító, konzolok, beállítások.
@MainActor
final class AppStore: ObservableObject {
    @Published var accountId: Data? { didSet { save() } }
    @Published var consoles: [SavedConsole] = [] { didSet { save() } }
    @Published var fullHD = true { didSet { save() } }
    @Published var selectedGameId: UUID? { didSet { save() } }
    @Published var aiEnabled = true { didSet { save() } }
    @Published var aiProvider: AIProvider = .claude { didSet { save() } }
    @Published var claudeModel = AIProvider.claude.defaultModel { didSet { save() } }
    @Published var openAIModel = AIProvider.openai.defaultModel { didSet { save() } }
    @Published var showEnglish = false { didSet { save() } }

    private let defaults = UserDefaults.standard
    private var loading = true

    init() {
        if let id = defaults.data(forKey: "psnAccountId"), id.count == 8 { accountId = id }
        if let data = defaults.data(forKey: "consoles"),
           let list = try? JSONDecoder().decode([SavedConsole].self, from: data) { consoles = list }
        if defaults.object(forKey: "fullHD") != nil { fullHD = defaults.bool(forKey: "fullHD") }
        if let id = defaults.string(forKey: "selectedGame") { selectedGameId = UUID(uuidString: id) }
        if defaults.object(forKey: "aiEnabled") != nil { aiEnabled = defaults.bool(forKey: "aiEnabled") }
        if let raw = defaults.string(forKey: "aiProvider"), let p = AIProvider(rawValue: raw) { aiProvider = p }
        if let m = defaults.string(forKey: "claudeModel"), !m.isEmpty { claudeModel = m }
        if let m = defaults.string(forKey: "openAIModel"), !m.isEmpty { openAIModel = m }
        showEnglish = defaults.bool(forKey: "showEnglish")
        loading = false
    }

    /// Az aktuális MI-beállítás (a kulcs a kulcskarikából jön).
    var aiSettings: AISettings {
        AISettings(provider: aiProvider,
                   model: aiProvider == .claude ? claudeModel : openAIModel,
                   apiKey: Keychain.get(aiProvider.keychainAccount))
    }

    var accountIdBase64: String { accountId?.base64EncodedString() ?? "" }

    /// Kézzel beírt, base64 formátumú PSN-fiókazonosító elfogadása.
    func setAccountId(base64: String) -> Bool {
        let trimmed = base64.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: trimmed), data.count == 8 else { return false }
        accountId = data
        return true
    }

    private func save() {
        guard !loading else { return }
        defaults.set(accountId, forKey: "psnAccountId")
        defaults.set(try? JSONEncoder().encode(consoles), forKey: "consoles")
        defaults.set(fullHD, forKey: "fullHD")
        defaults.set(selectedGameId?.uuidString, forKey: "selectedGame")
        defaults.set(aiEnabled, forKey: "aiEnabled")
        defaults.set(aiProvider.rawValue, forKey: "aiProvider")
        defaults.set(claudeModel, forKey: "claudeModel")
        defaults.set(openAIModel, forKey: "openAIModel")
        defaults.set(showEnglish, forKey: "showEnglish")
    }
}
