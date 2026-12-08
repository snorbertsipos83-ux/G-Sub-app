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

/// A magyar felirat megjelenése.
struct SubtitleStyle: Codable, Equatable {
    enum Placement: String, Codable, CaseIterable, Identifiable {
        case overOriginal, custom
        var id: String { rawValue }
        var title: String { self == .overOriginal ? "Az eredeti helyén" : "Saját helyen" }
    }
    var placement: Placement = .overOriginal
    /// Betűméret a kép magasságához viszonyítva (1 = az eredeti felirat méretével közel azonos).
    var fontScale = 1.0
    /// Saját helyen: a felirat függőleges közepe (0 = fent, 1 = lent).
    var verticalPosition = 0.80
    /// Saját helyen: a felirat szélessége a kép szélességéhez képest.
    var width = 0.75
    var backgroundOpacity = 0.8
    var bold = true
    var dialogueColor = "ffffff"
    var objectiveColor = "ffd60a"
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
    @Published var dialogueRegion = ScreenRegion.dialogueDefault { didSet { save() } }
    @Published var objectiveRegion = ScreenRegion.objectiveDefault { didSet { save() } }
    @Published var objectiveEnabled = true { didSet { save() } }
    @Published var autoTrack = true { didSet { save() } }
    @Published var style = SubtitleStyle() { didSet { save() } }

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
        if let data = defaults.data(forKey: "dialogueRegion"),
           let r = try? JSONDecoder().decode(ScreenRegion.self, from: data) { dialogueRegion = r }
        if let data = defaults.data(forKey: "objectiveRegion"),
           let r = try? JSONDecoder().decode(ScreenRegion.self, from: data) { objectiveRegion = r }
        if defaults.object(forKey: "objectiveEnabled") != nil { objectiveEnabled = defaults.bool(forKey: "objectiveEnabled") }
        if defaults.object(forKey: "autoTrack") != nil { autoTrack = defaults.bool(forKey: "autoTrack") }
        if let data = defaults.data(forKey: "subtitleStyle"),
           let value = try? JSONDecoder().decode(SubtitleStyle.self, from: data) { style = value }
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
        defaults.set(try? JSONEncoder().encode(dialogueRegion), forKey: "dialogueRegion")
        defaults.set(try? JSONEncoder().encode(objectiveRegion), forKey: "objectiveRegion")
        defaults.set(objectiveEnabled, forKey: "objectiveEnabled")
        defaults.set(autoTrack, forKey: "autoTrack")
        defaults.set(try? JSONEncoder().encode(style), forKey: "subtitleStyle")
    }
}
