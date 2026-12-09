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
    /// A magyar szöveg mérete az eredeti angol felirathoz igazodik (betűméret és doboz), a betűméret-csúszka ehhez képest nagyít vagy kicsinyít.
    var matchOriginal = true
    /// A doboz (háttér) mérete és helye a szövegtől függetlenül, a kép méretéhez viszonyítva.
    var boxWidthAdjust = 0.0
    var boxHeightAdjust = 0.0
    var boxOffsetX = 0.0
    var boxOffsetY = 0.0
    /// Belső margó a szöveg körül (1 = alap) és a sarkok kerekítése (pont).
    var paddingScale = 1.0
    var cornerRadius = 4.0
    /// Sortávolság (1 = alap).
    var lineSpacing = 1.0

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
        horizontalPosition = (try? c.decode(Double.self, forKey: .horizontalPosition)) ?? d.horizontalPosition
        box = (try? c.decode(Box.self, forKey: .box)) ?? d.box
        holdSeconds = (try? c.decode(Int.self, forKey: .holdSeconds)) ?? d.holdSeconds
        showPrevious = (try? c.decode(Bool.self, forKey: .showPrevious)) ?? d.showPrevious
        speakerColors = (try? c.decode(Bool.self, forKey: .speakerColors)) ?? d.speakerColors
        matchOriginal = (try? c.decode(Bool.self, forKey: .matchOriginal)) ?? d.matchOriginal
        boxWidthAdjust = (try? c.decode(Double.self, forKey: .boxWidthAdjust)) ?? d.boxWidthAdjust
        boxHeightAdjust = (try? c.decode(Double.self, forKey: .boxHeightAdjust)) ?? d.boxHeightAdjust
        boxOffsetX = (try? c.decode(Double.self, forKey: .boxOffsetX)) ?? d.boxOffsetX
        boxOffsetY = (try? c.decode(Double.self, forKey: .boxOffsetY)) ?? d.boxOffsetY
        paddingScale = (try? c.decode(Double.self, forKey: .paddingScale)) ?? d.paddingScale
        cornerRadius = (try? c.decode(Double.self, forKey: .cornerRadius)) ?? d.cornerRadius
        lineSpacing = (try? c.decode(Double.self, forKey: .lineSpacing)) ?? d.lineSpacing
    }
}

/// Az app adatai: PSN-azonosító, konzolok, beállítások.
/// Egy játék szereplőlistája: a szereplők, a kézzel megadott nemük és a választott hangjuk.
struct GameCast: Codable, Equatable {
    var speakers: [String] = []
    var genders: [String: String] = [:]
    var voices: [String: String] = [:]
}

@MainActor
final class AppStore: ObservableObject {
    @Published var accountId: Data? { didSet { save() } }
    @Published var consoles: [SavedConsole] = [] { didSet { save() } }
    @Published var fullHD = true { didSet { save() } }
    @Published var selectedGameId: UUID? {
        didSet {
            guard oldValue != selectedGameId else { return }
            // Játékváltáskor a sávok is váltanak: minden játék a saját beállítását kapja vissza.
            if let old = oldValue { gameAreas[old.uuidString] = areas }
            if let new = selectedGameId, let saved = gameAreas[new.uuidString] { apply(saved) }
            // A szereplőlista (és a hangjaik) is játékonként külön van.
            if let old = oldValue { gameCasts[old.uuidString] = GameCast(speakers: knownSpeakers, genders: speakerGenders, voices: speakerVoices) }
            let cast = selectedGameId.flatMap { gameCasts[$0.uuidString] } ?? GameCast()
            knownSpeakers = cast.speakers
            speakerGenders = cast.genders
            speakerVoices = cast.voices
            save()
        }
    }
    /// Játékonként elmentett olvasási területek.
    @Published var gameAreas: [String: [ReadArea]] = [:] { didSet { save() } }
    /// Az aktuális olvasási területek.
    @Published var areas: [ReadArea] = AreaPresets.standard { didSet { rememberAreas() } }
    @Published var aiEnabled = true { didSet { save() } }
    @Published var aiProvider: AIProvider = .claude { didSet { save() } }
    @Published var claudeModel = AIProvider.claude.defaultModel { didSet { save() } }
    @Published var openAIModel = AIProvider.openai.defaultModel { didSet { save() } }
    @Published var showEnglish = false { didSet { save() } }
    @Published var style = SubtitleStyle() { didSet { save() } }
    /// Futás háttérben (kilépve vagy lezárt telefonnal is), kép-a-képben ablakkal.
    @Published var backgroundEnabled = true { didSet { save() } }
    // Tévé (G-Sub TV)
    @Published var tvEnabled = false { didSet { save() } }
    @Published var tvHost = "" { didSet { save() } }
    @Published var tvServiceName = "" { didSet { save() } }
    @Published var tvCode = "" { didSet { save() } }
    /// Magyar hangos felolvasás (ElevenLabs).
    @Published var voiceEnabled = false { didSet { save() } }
    @Published var voiceId = "" { didSet { save() } }
    @Published var voiceList: [VoiceInfo] = [] { didSet { save() } }
    @Published var voicePerSpeaker = true { didSet { save() } }
    /// A többi férfi / női szereplő hangja (akinek nincs saját, névre szóló hangja).
    @Published var maleVoiceId = "" { didSet { save() } }
    @Published var femaleVoiceId = "" { didSet { save() } }
    /// Kézzel megadott nemek szereplőnként ("m"/"f"), és az eddig hallott szereplők.
    @Published var speakerGenders: [String: String] = [:] { didSet { save() } }
    @Published var knownSpeakers: [String] = [] { didSet { save() } }
    /// Szereplőnként kézzel választott hang (a névre szóló hangot, pl. Jason, Lucia, ez nem írja felül).
    @Published var speakerVoices: [String: String] = [:] { didSet { save() } }
    /// Játékonként elmentett szereplőlisták (a nem aktív játékoké).
    @Published var gameCasts: [String: GameCast] = [:] { didSet { save() } }
    /// A felolvasás a tévén szóljon (ha a tévé csatlakozik).
    @Published var voiceOnTV = false { didSet { save() } }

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
        tvEnabled = defaults.bool(forKey: "tvEnabled")
        tvHost = defaults.string(forKey: "tvHost") ?? ""
        tvServiceName = defaults.string(forKey: "tvServiceName") ?? ""
        tvCode = defaults.string(forKey: "tvCode") ?? ""
        voiceEnabled = defaults.bool(forKey: "voiceEnabled")
        voiceId = defaults.string(forKey: "voiceId") ?? ""
        if defaults.object(forKey: "voicePerSpeaker") != nil { voicePerSpeaker = defaults.bool(forKey: "voicePerSpeaker") }
        if let data = defaults.data(forKey: "voiceList"), let value = try? JSONDecoder().decode([VoiceInfo].self, from: data) { voiceList = value }
        maleVoiceId = defaults.string(forKey: "maleVoiceId") ?? ""
        femaleVoiceId = defaults.string(forKey: "femaleVoiceId") ?? ""
        speakerGenders = (defaults.dictionary(forKey: "speakerGenders") as? [String: String]) ?? [:]
        knownSpeakers = defaults.stringArray(forKey: "knownSpeakers") ?? []
        speakerVoices = (defaults.dictionary(forKey: "speakerVoices") as? [String: String]) ?? [:]
        if let data = defaults.data(forKey: "gameCasts"), let value = try? JSONDecoder().decode([String: GameCast].self, from: data) { gameCasts = value }
        voiceOnTV = defaults.bool(forKey: "voiceOnTV")
        if defaults.object(forKey: "backgroundEnabled") != nil { backgroundEnabled = defaults.bool(forKey: "backgroundEnabled") }
        if let data = defaults.data(forKey: "readAreas"),
           let value = try? JSONDecoder().decode([ReadArea].self, from: data), !value.isEmpty { areas = value }
        if let data = defaults.data(forKey: "gameAreas"),
           let value = try? JSONDecoder().decode([String: [ReadArea]].self, from: data) { gameAreas = value }
        // Egyszeri javítás: a "követés" alapból ki van kapcsolva, mert menük szövegére is ráugorhatott,
        // és a kézzel beállított hely helyett máshová tette a területet.
        if !defaults.bool(forKey: "followOffV1") {
            areas = areas.map { var a = $0; a.follow = false; return a }
            gameAreas = gameAreas.mapValues { $0.map { var a = $0; a.follow = false; return a } }
            defaults.set(true, forKey: "followOffV1")
        }
        if let data = defaults.data(forKey: "subtitleStyle"),
           let value = try? JSONDecoder().decode(SubtitleStyle.self, from: data) { style = value }
        loading = false
        save()
    }

    private var applying = false

    private func apply(_ list: [ReadArea]) {
        applying = true
        areas = list
        applying = false
    }

    private func rememberAreas() {
        if !applying, !loading, let id = selectedGameId { gameAreas[id.uuidString] = areas }
        save()
    }

    /// Ha a játéknak még nincsenek saját területei, ismert játéknál a bevált beállítást kapja.
    func applyPresetIfNeeded(for game: GameInfo) {
        guard gameAreas[game.id.uuidString] == nil, let preset = AreaPresets.preset(for: game.name) else { return }
        gameAreas[game.id.uuidString] = preset
        if selectedGameId == game.id { apply(preset) }
    }

    /// Visszaállítás: ismert játéknál a bevált, egyébként az általános területekre.
    func resetAreas(gameName: String?) {
        areas = gameName.flatMap(AreaPresets.preset(for:)) ?? AreaPresets.standard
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
        defaults.set(try? JSONEncoder().encode(areas), forKey: "readAreas")
        defaults.set(backgroundEnabled, forKey: "backgroundEnabled")
        defaults.set(tvEnabled, forKey: "tvEnabled")
        defaults.set(tvHost, forKey: "tvHost")
        defaults.set(tvServiceName, forKey: "tvServiceName")
        defaults.set(tvCode, forKey: "tvCode")
        defaults.set(voiceEnabled, forKey: "voiceEnabled")
        defaults.set(voiceId, forKey: "voiceId")
        defaults.set(voicePerSpeaker, forKey: "voicePerSpeaker")
        defaults.set(try? JSONEncoder().encode(voiceList), forKey: "voiceList")
        defaults.set(maleVoiceId, forKey: "maleVoiceId")
        defaults.set(femaleVoiceId, forKey: "femaleVoiceId")
        defaults.set(speakerGenders, forKey: "speakerGenders")
        defaults.set(knownSpeakers, forKey: "knownSpeakers")
        defaults.set(speakerVoices, forKey: "speakerVoices")
        defaults.set(try? JSONEncoder().encode(gameCasts), forKey: "gameCasts")
        defaults.set(voiceOnTV, forKey: "voiceOnTV")
        defaults.set(try? JSONEncoder().encode(style), forKey: "subtitleStyle")
        defaults.set(try? JSONEncoder().encode(gameAreas), forKey: "gameAreas")
    }
}
