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
    /// Saját helyen: vízszintes közép (0 = bal szél, 1 = jobb szél).
    var horizontalPosition = 0.5
    enum Box: String, Codable, CaseIterable, Identifiable {
        case black, gray, white
        var id: String { rawValue }
        var title: String { ["black": "Fekete", "gray": "Szürke", "white": "Fehér"][rawValue]! }
    }
    var box: Box = .black
    /// Mennyivel tovább (vagy rövidebben) maradjon kint a felirat, másodpercben.
    var holdSeconds = 0
    /// Gyors párbeszédnél az előző sor halványan fent marad.
    var showPrevious = false
    /// A beszélő neve mindig ugyanolyan színnel.
    var speakerColors = false

    init() {}

    // Régebbi mentésből hiányzó mezők esetén az alapérték marad.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SubtitleStyle()
        placement = (try? c.decode(Placement.self, forKey: .placement)) ?? d.placement
        fontScale = (try? c.decode(Double.self, forKey: .fontScale)) ?? d.fontScale
        verticalPosition = (try? c.decode(Double.self, forKey: .verticalPosition)) ?? d.verticalPosition
        width = (try? c.decode(Double.self, forKey: .width)) ?? d.width
        backgroundOpacity = (try? c.decode(Double.self, forKey: .backgroundOpacity)) ?? d.backgroundOpacity
        bold = (try? c.decode(Bool.self, forKey: .bold)) ?? d.bold
        dialogueColor = (try? c.decode(String.self, forKey: .dialogueColor)) ?? d.dialogueColor
        objectiveColor = (try? c.decode(String.self, forKey: .objectiveColor)) ?? d.objectiveColor
        horizontalPosition = (try? c.decode(Double.self, forKey: .horizontalPosition)) ?? d.horizontalPosition
        box = (try? c.decode(Box.self, forKey: .box)) ?? d.box
        holdSeconds = (try? c.decode(Int.self, forKey: .holdSeconds)) ?? d.holdSeconds
        showPrevious = (try? c.decode(Bool.self, forKey: .showPrevious)) ?? d.showPrevious
        speakerColors = (try? c.decode(Bool.self, forKey: .speakerColors)) ?? d.speakerColors
    }
}

/// Az app adatai: PSN-azonosító, konzolok, beállítások.
@MainActor
final class AppStore: ObservableObject {
    @Published var accountId: Data? { didSet { save() } }
    @Published var consoles: [SavedConsole] = [] { didSet { save() } }
    @Published var fullHD = true { didSet { save() } }
    @Published var selectedGameId: UUID? {
        didSet {
            guard oldValue != selectedGameId else { return }
            // Játékváltáskor a sávok is váltanak: minden játék a saját beállítását kapja vissza.
            if let old = oldValue { gameRegions[old.uuidString] = currentRegions }
            if let new = selectedGameId, let saved = gameRegions[new.uuidString] { apply(saved) }
            save()
        }
    }
    /// Játékonként elmentett sávok.
    @Published var gameRegions: [String: RegionSet] = [:] { didSet { save() } }
    @Published var aiEnabled = true { didSet { save() } }
    @Published var aiProvider: AIProvider = .claude { didSet { save() } }
    @Published var claudeModel = AIProvider.claude.defaultModel { didSet { save() } }
    @Published var openAIModel = AIProvider.openai.defaultModel { didSet { save() } }
    @Published var showEnglish = false { didSet { save() } }
    @Published var dialogueRegion = ScreenRegion.dialogueDefault { didSet { rememberRegions() } }
    @Published var objectiveRegion = ScreenRegion.objectiveDefault { didSet { rememberRegions() } }
    @Published var objectiveEnabled = true { didSet { save() } }
    @Published var autoTrack = true { didSet { rememberRegions() } }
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
        if let data = defaults.data(forKey: "gameRegions"),
           let value = try? JSONDecoder().decode([String: RegionSet].self, from: data) { gameRegions = value }
        if let data = defaults.data(forKey: "subtitleStyle"),
           let value = try? JSONDecoder().decode(SubtitleStyle.self, from: data) { style = value }
        loading = false
    }

    var currentRegions: RegionSet {
        RegionSet(dialogue: dialogueRegion, objective: objectiveRegion, autoTrack: autoTrack)
    }

    private var applying = false

    private func apply(_ set: RegionSet) {
        applying = true
        dialogueRegion = set.dialogue
        objectiveRegion = set.objective
        autoTrack = set.autoTrack
        applying = false
    }

    private func rememberRegions() {
        if !applying, !loading, let id = selectedGameId { gameRegions[id.uuidString] = currentRegions }
        save()
    }

    /// Ha a játéknak még nincs saját beállítása, ismert játéknál a bevált sávokat kapja.
    func applyPresetIfNeeded(for game: GameInfo) {
        guard gameRegions[game.id.uuidString] == nil else { return }
        if let preset = RegionPresets.preset(for: game.name) {
            if selectedGameId == game.id { apply(preset) }
            gameRegions[game.id.uuidString] = preset
        }
    }

    /// A sávok visszaállítása: ismert játéknál a bevált, egyébként az általános alapértékekre.
    func resetRegions(gameName: String?) {
        apply(gameName.flatMap(RegionPresets.preset(for:))
              ?? RegionSet(dialogue: .dialogueDefault, objective: .objectiveDefault, autoTrack: true))
        rememberRegions()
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
        defaults.set(try? JSONEncoder().encode(gameRegions), forKey: "gameRegions")
    }
}
