import Foundation

/// Egy angol felirat és a magyar fordítása a tudásbázisban.
struct SubEntry: Codable, Identifiable, Equatable {
    enum Source: String, Codable { case file, ai, revised, manual }
    var id = UUID()
    var en: String
    var hu: String
    /// Az MI-javítás előtti fordítás, hogy vissza lehessen állítani.
    var originalHu: String?
    var source: Source
    /// Az MI már átnézte (akkor is, ha nem változtatott rajta).
    var checked: Bool?
    /// Játék közben már előkerült (ezeket érdemes elsőként javíttatni).
    var seen: Bool?
}

/// Játék közben kiolvasott eredeti (angol) sor: a nyelvi tudástár gyűjtéséhez.
struct CapturedLine: Codable, Identifiable, Equatable {
    var id = UUID()
    var en: String
    /// Melyik fajta területről jött (felirat, feladat, tipp…).
    var kind: ReadArea.Kind
    var firstSeen = Date()
    var lastSeen = Date()
    var count = 1
    /// A magyar fordítás, ha már van (tudásbázisból vagy MI-től).
    var hu: String?
}

/// Egy játék a tudásbázisban.
struct GameInfo: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var entryCount = 0
    var revisedCount = 0
}

/// Szöveg-normalizálás és hasonlóság a felismert felirat és a tudásbázis összevetéséhez.
enum TextMatch {
    /// "Lucia: Hey there" -> ("Lucia: ", "Hey there")
    static func splitSpeaker(_ text: String) -> (speaker: String, line: String) {
        let pattern = "^([A-Z][A-Za-z0-9 .'\\-]{0,28}):\\s+"
        guard let range = text.range(of: pattern, options: .regularExpression) else { return ("", text) }
        return (String(text[range]), String(text[range.upperBound...]))
    }

    /// Egy kontrollergomb helye a fordításban.
    static let buttonMark = "◆"
    /// A képen gombikonként felismert szövegek (ezek nem számítanak bele az összevetésbe).
    private static let buttonWords: Set<Substring> = ["l1", "l2", "l3", "r1", "r2", "r3"]

    /// A képről olvasott gombok ("L2", "R1"…), sorrendben.
    static func buttons(in text: String) -> [String] {
        text.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .filter { buttonWords.contains(Substring($0.lowercased())) }
            .map { $0.uppercased() }
    }

    /// A fordításban lévő gombjelölők kitöltése a képen látott gombokkal (ha nincs, kimarad).
    static func fillButtons(_ hu: String, from english: String) -> String {
        guard hu.contains(buttonMark) else { return hu }
        var found = buttons(in: english).makeIterator()
        var out = ""
        for ch in hu {
            if String(ch) == buttonMark { out += found.next() ?? "" } else { out.append(ch) }
        }
        return out.replacingOccurrences(of: "\\s{2,}", with: " ", options: .regularExpression)
            .replacingOccurrences(of: " ([.,!?])", with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static func normalize(_ text: String) -> String {
        let folded = splitSpeaker(text).line
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "'", with: "")
        var out = ""
        out.reserveCapacity(folded.count)
        var lastSpace = true
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
                lastSpace = false
            } else if !lastSpace {
                out.append(" ")
                lastSpace = true
            }
        }
        // A gombikonok ("L2" stb.) ne rontsák az egyezést: a fájlban ezek helyén csak jelölő van.
        return out.split(separator: " ").filter { !buttonWords.contains($0) }.joined(separator: " ")
    }

    static func words(_ normalized: String) -> [Substring] {
        normalized.split(separator: " ").filter { $0.count >= 3 }
    }

    /// 0...1 közötti hasonlóság (1 = azonos), szerkesztési távolság alapján.
    static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(a.utf8), y = Array(b.utf8)
        if x.isEmpty || y.isEmpty { return x.count == y.count ? 1 : 0 }
        let longest = max(x.count, y.count)
        if Double(abs(x.count - y.count)) / Double(longest) > 0.35 { return 0 }
        var previous = Array(0...y.count)
        var current = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            current[0] = i
            for j in 1...y.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1,
                                 previous[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            swap(&previous, &current)
        }
        return 1 - Double(previous[y.count]) / Double(longest)
    }
}

/// Gyors kereső egy játék feliratai között (pontos és közelítő egyezés).
final class SubtitleIndex {
    private(set) var entries: [SubEntry]
    private var exact: [String: Int] = [:]
    private var normalized: [String] = []
    private var postings: [Substring: [Int]] = [:]

    init(entries: [SubEntry]) {
        self.entries = entries
        normalized.reserveCapacity(entries.count)
        for (index, entry) in entries.enumerated() { add(index: index, entry: entry) }
    }

    private func add(index: Int, entry: SubEntry) {
        let key = TextMatch.normalize(entry.en)
        normalized.append(key)
        if exact[key] == nil { exact[key] = index }
        for word in Set(TextMatch.words(key)) { postings[word, default: []].append(index) }
    }

    func append(_ entry: SubEntry) {
        entries.append(entry)
        add(index: entries.count - 1, entry: entry)
    }

    func update(_ entry: SubEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) { entries[index] = entry }
    }

    /// A felismert angol szöveghez tartozó bejegyzés, ha van elég közeli.
    func lookup(_ text: String, threshold: Double = 0.84) -> SubEntry? {
        let key = TextMatch.normalize(text)
        guard !key.isEmpty else { return nil }
        if let index = exact[key] { return entries[index] }
        var hits: [Int: Int] = [:]
        for word in Set(TextMatch.words(key)) {
            guard let list = postings[word], list.count < 4000 else { continue }
            for index in list { hits[index, default: 0] += 1 }
        }
        let candidates = hits.sorted { $0.value > $1.value }.prefix(40)
        var best: (index: Int, score: Double)?
        for (index, _) in candidates {
            let score = TextMatch.similarity(key, normalized[index])
            if score >= threshold, score > (best?.score ?? 0) { best = (index, score) }
        }
        return best.map { entries[$0.index] }
    }
}

/// A játékok és feliratfájljaik tárolása a telefonon.
@MainActor
final class GameLibrary: ObservableObject {
    @Published private(set) var games: [GameInfo] = []

    private let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Games", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    private var indexURL: URL { folder.appendingPathComponent("games.json") }
    private func entriesURL(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    init() {
        if let data = try? Data(contentsOf: indexURL),
           let list = try? JSONDecoder().decode([GameInfo].self, from: data) { games = list }
    }

    func addGame(named name: String) -> GameInfo {
        let game = GameInfo(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        games.append(game)
        games.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        saveIndex()
        return game
    }

    func deleteGame(_ game: GameInfo) {
        games.removeAll { $0.id == game.id }
        try? FileManager.default.removeItem(at: entriesURL(game.id))
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(game.id.uuidString).captured.json"))
        saveIndex()
    }

    /// Háttérszálról is hívható beolvasás (nagy fájloknál ne akassza meg a felületet).
    nonisolated func loadEntries(_ id: UUID) -> [SubEntry] {
        let url = folder.appendingPathComponent("\(id.uuidString).json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SubEntry].self, from: data)) ?? []
    }

    nonisolated func writeEntries(_ entries: [SubEntry], for id: UUID) {
        let url = folder.appendingPathComponent("\(id.uuidString).json")
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: url, options: .atomic) }
    }

    // MARK: Játék közben gyűjtött sorok

    nonisolated func loadCaptured(_ id: UUID) -> [CapturedLine] {
        let url = folder.appendingPathComponent("\(id.uuidString).captured.json")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([CapturedLine].self, from: data)) ?? []
    }

    nonisolated func writeCaptured(_ lines: [CapturedLine], for id: UUID) {
        let url = folder.appendingPathComponent("\(id.uuidString).captured.json")
        if let data = try? JSONEncoder().encode(lines) { try? data.write(to: url, options: .atomic) }
    }

    /// A gyűjtött sorok CSV-fájlba (angol;magyar;fajta;hányszor), pl. táblázatkezelőben szerkesztéshez.
    nonisolated func exportCaptured(_ id: UUID, name: String) -> URL? {
        let lines = loadCaptured(id)
        guard !lines.isEmpty else { return nil }
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var csv = "en;hu;fajta;hanyszor\n"
        for l in lines.sorted(by: { $0.firstSeen < $1.firstSeen }) {
            csv += [q(l.en), q(l.hu ?? ""), l.kind.rawValue, String(l.count)].joined(separator: ";") + "\n"
        }
        let safe = name.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
        // A telefon Fájlok appjában is látszik: Saját iPhone › G-Sub.
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = documents.appendingPathComponent("\(safe.isEmpty ? "jatek" : safe)-gyujtott-sorok.csv")
        do { try Data(("\u{FEFF}" + csv).utf8).write(to: url, options: .atomic) } catch { return nil }
        return url
    }

    func entries(for id: UUID) async -> [SubEntry] {
        await Task.detached(priority: .userInitiated) { self.loadEntries(id) }.value
    }

    /// Mentés háttérszálon, utána a számlálók frissítése.
    func save(_ entries: [SubEntry], for id: UUID) async {
        let revised = await Task.detached(priority: .utility) { () -> Int in
            self.writeEntries(entries, for: id)
            return entries.reduce(0) { $0 + ($1.source == .revised ? 1 : 0) }
        }.value
        updateCounts(id, count: entries.count, revised: revised)
    }

    private func updateCounts(_ id: UUID, count: Int, revised: Int) {
        guard let index = games.firstIndex(where: { $0.id == id }) else { return }
        games[index].entryCount = count
        games[index].revisedCount = revised
        saveIndex()
    }

    /// Beolvasott sorpárok hozzáadása; a már meglévő angol sorok fordítását felülírja.
    func importPairs(_ pairs: [LinePair], into id: UUID) async -> (added: Int, updated: Int) {
        let result = await Task.detached(priority: .userInitiated) { () -> ([SubEntry], Int, Int) in
            var list = self.loadEntries(id)
            var byKey: [String: Int] = [:]
            byKey.reserveCapacity(list.count + pairs.count)
            for (index, entry) in list.enumerated() { byKey[TextMatch.normalize(entry.en)] = index }
            var added = 0, updated = 0
            var touched = Set<String>()
            for pair in pairs {
                let key = TextMatch.normalize(pair.en)
                // Egy fájlon belül ugyanaz az angol sor többször is előfordulhat: az elsőt tartjuk meg.
                guard !key.isEmpty, !pair.hu.isEmpty, touched.insert(key).inserted else { continue }
                if let index = byKey[key] {
                    if list[index].hu != pair.hu {
                        list[index].hu = pair.hu
                        list[index].originalHu = nil
                        list[index].source = .file
                        list[index].checked = nil
                        updated += 1
                    }
                } else {
                    list.append(SubEntry(en: pair.en, hu: pair.hu, source: .file))
                    byKey[key] = list.count - 1
                    added += 1
                }
            }
            self.writeEntries(list, for: id)
            return (list, added, updated)
        }.value
        updateCounts(id, count: result.0.count, revised: result.0.reduce(0) { $0 + ($1.source == .revised ? 1 : 0) })
        return (result.1, result.2)
    }

    /// Sorok törlése a tudásbázisból; visszaadja, hány sor törlődött.
    func removeEntries(from id: UUID, where shouldRemove: @escaping @Sendable (SubEntry) -> Bool) async -> Int {
        let result = await Task.detached(priority: .userInitiated) { () -> ([SubEntry], Int) in
            let list = self.loadEntries(id)
            let kept = list.filter { !shouldRemove($0) }
            self.writeEntries(kept, for: id)
            return (kept, list.count - kept.count)
        }.value
        updateCounts(id, count: result.0.count, revised: result.0.reduce(0) { $0 + ($1.source == .revised ? 1 : 0) })
        return result.1
    }

    /// Egy sor fordításának kézi javítása (az eredeti megmarad visszaállításhoz).
    func updateEntry(in id: UUID, entryId: UUID, hu: String) async {
        let text = hu.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        var list = await entries(for: id)
        guard let i = list.firstIndex(where: { $0.id == entryId }), list[i].hu != text else { return }
        if list[i].originalHu == nil { list[i].originalHu = list[i].hu }
        list[i].hu = text
        list[i].source = .manual
        list[i].checked = true
        await save(list, for: id)
    }

    /// A játék közben gyűjtött sorok törlése.
    func clearCaptured(_ id: UUID) async {
        await Task.detached { self.writeCaptured([], for: id) }.value
    }

    /// MI-vel lefordított sorok felvétele (a meglévő fordításokat nem írja felül).
    func importAIPairs(_ pairs: [LinePair], into id: UUID) async -> Int {
        let result = await Task.detached(priority: .userInitiated) { () -> ([SubEntry], Int) in
            var list = self.loadEntries(id)
            var keys = Set(list.map { TextMatch.normalize($0.en) })
            var added = 0
            for pair in pairs {
                let key = TextMatch.normalize(pair.en)
                guard !key.isEmpty, keys.insert(key).inserted else { continue }
                list.append(SubEntry(en: pair.en, hu: pair.hu, source: .ai, seen: true))
                added += 1
            }
            self.writeEntries(list, for: id)
            return (list, added)
        }.value
        updateCounts(id, count: result.0.count, revised: result.0.reduce(0) { $0 + ($1.source == .revised ? 1 : 0) })
        return result.1
    }

    /// Az MI-javítások visszavonása: az eredeti fordítások visszaállítása.
    func restoreOriginals(for id: UUID) async -> Int {
        var list = await entries(for: id)
        var count = 0
        for index in list.indices {
            if let original = list[index].originalHu {
                list[index].hu = original
                list[index].originalHu = nil
                list[index].source = .file
                list[index].checked = nil
                count += 1
            }
        }
        await save(list, for: id)
        return count
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(games) { try? data.write(to: indexURL, options: .atomic) }
    }
}
