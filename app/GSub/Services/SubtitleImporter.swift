import Foundation

/// Kész feliratfájlok beolvasása angol–magyar sorpárokká.
///
/// Egy fájl esetén: CSV/TSV (angol és magyar oszlop), JSON ({"angol": "magyar"} vagy [{"en":..,"hu":..}]), PO (msgid/msgstr).
/// Két fájl esetén (egy angol és egy magyar): a sorokat azonosító (kulcs=érték, JSON-kulcs, CSV első oszlop, SRT sorszám)
/// vagy ennek hiányában sorrend alapján párosítja. Hogy melyik a magyar, az ékezetekből dönti el.
enum SubtitleImporter {
    enum Failure: LocalizedError {
        case unreadable(String), noPairs, tooManyFiles
        var errorDescription: String? {
            switch self {
            case .unreadable(let name): return "A(z) \(name) fájlt nem sikerült beolvasni."
            case .noPairs: return "Nem találtam angol–magyar sorpárokat. Küldd el a fájlt, és hozzáigazítom az appot."
            case .tooManyFiles: return "Egyszerre egy fájlt (angol és magyar együtt) vagy két fájlt (egy angol, egy magyar) válassz."
            }
        }
    }

    static func load(_ urls: [URL]) throws -> [LinePair] {
        guard (1...2).contains(urls.count) else { throw Failure.tooManyFiles }
        let texts = try urls.map { url -> (name: String, ext: String, text: String) in
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { throw Failure.unreadable(url.lastPathComponent) }
            return (url.lastPathComponent, url.pathExtension.lowercased(), decode(data))
        }
        let pairs: [LinePair]
        if texts.count == 1 {
            pairs = single(texts[0].text, ext: texts[0].ext)
        } else {
            var a = keyed(texts[0].text, ext: texts[0].ext)
            var b = keyed(texts[1].text, ext: texts[1].ext)
            if hungarianScore(a.map(\.value)) > hungarianScore(b.map(\.value)) { swap(&a, &b) }
            pairs = pair(english: a, hungarian: b)
        }
        var cleaned: [LinePair] = []
        cleaned.reserveCapacity(pairs.count)
        func add(_ en: String, _ hu: String) {
            let e = tidy(en), h = tidy(hu)
            guard !h.isEmpty, e != h, e.contains(where: \.isLetter) else { return }
            cleaned.append(LinePair(en: e, hu: h))
        }
        for p in pairs {
            add(p.en, p.hu)
            // A Rockstar-féle "~sl:...~" jel több, egymás után kiírt feliratra bontja a sort:
            // a darabokat külön is eltároljuk, mert a képernyőn külön jelennek meg.
            if p.en.contains("~sl") {
                let e = segments(p.en), h = segments(p.hu)
                if e.count > 1, e.count == h.count { for (a, b) in zip(e, h) { add(a, b) } }
            }
        }
        guard !cleaned.isEmpty else { throw Failure.noPairs }
        return cleaned
    }

    /// A "~sl:0:2.41~" szakaszjelek mentén feldarabolt szöveg.
    private static func segments(_ text: String) -> [String] {
        text.replacingOccurrences(of: "~sl:[0-9.:]*~", with: "\u{1}", options: .regularExpression)
            .split(separator: "\u{1}").map(String.init)
            .filter { $0.trimmingCharacters(in: .whitespaces).count > 1 }
    }

    // MARK: - Egy fájl

    private static func single(_ text: String, ext: String) -> [LinePair] {
        if ext == "po" || text.contains("msgid \"") { return po(text) }
        if ext == "json" || text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{")
            || text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[") {
            if let result = jsonPairs(text), !result.isEmpty { return result }
        }
        let rows = table(text)
        guard let first = rows.first, first.count >= 2 else { return [] }
        let header = first.map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
        let enNames = ["en", "eng", "english", "angol", "source", "original", "en-us", "en_us"]
        let huNames = ["hu", "hun", "hungarian", "magyar", "target", "translation", "forditas", "fordítás", "hu-hu", "hu_hu"]
        if let e = header.firstIndex(where: enNames.contains), let h = header.firstIndex(where: huNames.contains) {
            return rows.dropFirst().compactMap { row in
                row.count > max(e, h) ? LinePair(en: row[e], hu: row[h]) : nil
            }
        }
        // Fejléc nélkül: ha 3+ oszlop van és az első azonosítónak tűnik, a következő kettő az angol és a magyar.
        let skipId = first.count >= 3 && rows.prefix(20).allSatisfy { $0.first.map(looksLikeId) ?? false }
        let e = skipId ? 1 : 0
        var result = rows.compactMap { row in row.count > e + 1 ? LinePair(en: row[e], hu: row[e + 1]) : nil }
        if hungarianScore(result.map(\.en)) > hungarianScore(result.map(\.hu)) {
            result = result.map { LinePair(en: $0.hu, hu: $0.en) }
        }
        return result
    }

    private static func po(_ text: String) -> [LinePair] {
        var result: [LinePair] = []
        var id = "", str = "", mode = ""
        func flush() { if !id.isEmpty, !str.isEmpty { result.append(LinePair(en: id, hu: str)) }; id = ""; str = "" }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("msgid ") { flush(); mode = "id"; id = unquote(String(line.dropFirst(6))) }
            else if line.hasPrefix("msgstr ") { mode = "str"; str = unquote(String(line.dropFirst(7))) }
            else if line.hasPrefix("\"") {
                if mode == "id" { id += unquote(line) } else if mode == "str" { str += unquote(line) }
            }
        }
        flush()
        return result
    }

    private static func jsonPairs(_ text: String) -> [LinePair]? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else { return nil }
        if let dict = object as? [String: Any] {
            let strings = dict.compactMapValues { $0 as? String }
            if strings.count >= dict.count / 2 { return strings.map { LinePair(en: $0.key, hu: $0.value) } }
        }
        let array = (object as? [[String: Any]]) ?? ((object as? [String: Any])?.values.first { $0 is [[String: Any]] } as? [[String: Any]]) ?? []
        let enKeys = ["en", "english", "source", "original", "angol", "text"]
        let huKeys = ["hu", "hungarian", "target", "translation", "magyar"]
        return array.compactMap { item in
            let lower = Dictionary(item.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a })
            guard let en = enKeys.lazy.compactMap({ lower[$0] as? String }).first,
                  let hu = huKeys.lazy.compactMap({ lower[$0] as? String }).first else { return nil }
            return LinePair(en: en, hu: hu)
        }
    }

    // MARK: - Két fájl

    private static func keyed(_ text: String, ext: String) -> [(key: String, value: String)] {
        if ext == "srt" || text.contains("-->") { return srt(text) }
        if text.contains("<String id=") { return xmlStrings(text) }
        if ext == "json", let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)), let dict = object as? [String: Any] {
            return dict.compactMap { key, value in (value as? String).map { (key, $0) } }
        }
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var result: [(String, String)] = []
        let keyValue = lines.prefix(50).filter { $0.range(of: "^\\s*[^=\\s][^=]{0,80}=", options: .regularExpression) != nil }.count
        if keyValue >= 5 {
            for line in lines {
                guard let eq = line.firstIndex(of: "="), !line.trimmingCharacters(in: .whitespaces).hasPrefix("#") else { continue }
                let key = line[..<eq].trimmingCharacters(in: .whitespaces)
                let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                if !key.isEmpty, !value.isEmpty { result.append((key, unquote(value))) }
            }
            return result
        }
        // Táblázat csak akkor, ha az eleje annak tűnik (nagy fájlnál ne elemezzük feleslegesen az egészet).
        let head = table(lines.prefix(40).joined(separator: "\n"))
        if head.count >= 5, head.prefix(20).allSatisfy({ $0.count >= 2 && looksLikeId($0[0]) }) {
            return table(text).compactMap { $0.count >= 2 ? ($0[0], $0[1]) : nil }
        }
        // Sima szöveg: soronként, sorrend szerint.
        return lines.enumerated().compactMap { index, line in
            let value = line.trimmingCharacters(in: .whitespaces)
            return value.isEmpty ? nil : ("#\(index)", value)
        }
    }

    /// Rockstar-féle szövegtábla (pl. RDR2 fordítások): <String id="0x0001B945">szöveg</String>
    private static func xmlStrings(_ text: String) -> [(key: String, value: String)] {
        guard let regex = try? NSRegularExpression(pattern: "<String id=\"([^\"]+)\"\\s*>([\\s\\S]*?)</String>") else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            let value = ns.substring(with: m.range(at: 2))
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
                .replacingOccurrences(of: "&amp;", with: "&")
            return (ns.substring(with: m.range(at: 1)).lowercased(), value)
        }
    }

    private static func srt(_ text: String) -> [(key: String, value: String)] {
        let blocks = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        return blocks.compactMap { block in
            let lines = block.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            guard lines.count >= 3, lines[1].contains("-->") else { return nil }
            let body = lines.dropFirst(2).joined(separator: " ").replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            return (lines[0].trimmingCharacters(in: .whitespaces), body)
        }
    }

    private static func pair(english: [(key: String, value: String)], hungarian: [(key: String, value: String)]) -> [LinePair] {
        let hu = Dictionary(hungarian.map { ($0.key, $0.value) }, uniquingKeysWith: { a, _ in a })
        let byKey = english.compactMap { e in hu[e.key].map { LinePair(en: e.value, hu: $0) } }
        if byKey.count >= min(english.count, hungarian.count) / 2 { return byKey }
        // A kulcsok nem egyeznek: sorrend szerint párosítjuk, ha a hosszuk közel azonos.
        guard abs(english.count - hungarian.count) <= max(3, english.count / 50) else { return byKey }
        return zip(english, hungarian).map { LinePair(en: $0.value, hu: $1.value) }
    }

    // MARK: - Segédfüggvények

    private static func decode(_ data: Data) -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16) ?? ""
        }
        if let text = String(data: data, encoding: .utf8) {
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        return String(data: data, encoding: .windowsCP1250) ?? String(decoding: data, as: UTF8.self)
    }

    /// CSV/TSV beolvasás idézőjelek kezelésével; az elválasztót (tab, pontosvessző, vessző) magától felismeri.
    private static func table(_ text: String) -> [[String]] {
        let sample = text.prefix(4000)
        let delimiter: Character = sample.contains("\t") ? "\t"
            : (sample.filter { $0 == ";" }.count > sample.filter { $0 == "," }.count ? ";" : ",")
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var iterator = text.makeIterator()
        var pending: Character?
        while let char = pending ?? iterator.next() {
            pending = nil
            if quoted {
                if char == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                    } else { quoted = false }
                } else { field.append(char) }
            } else if char == "\"" && field.isEmpty {
                quoted = true
            } else if char == delimiter {
                row.append(field); field = ""
            } else if char == "\n" || char == "\r\n" || char == "\r" {
                row.append(field); field = ""
                if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
                row = []
            } else {
                field.append(char)
            }
        }
        row.append(field)
        if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
        return rows
    }

    private static func looksLikeId(_ value: String) -> Bool {
        let v = value.trimmingCharacters(in: .whitespaces)
        return !v.isEmpty && v.count <= 64 && !v.contains(" ")
    }

    private static func hungarianScore(_ values: [String]) -> Int {
        let accents = Set("áéíóöőúüűÁÉÍÓÖŐÚÜŰ")
        return values.prefix(500).reduce(0) { $0 + $1.filter(accents.contains).count }
    }

    private static func unquote(_ value: String) -> String {
        var v = value.trimmingCharacters(in: .whitespaces)
        if v.count >= 2, v.hasPrefix("\""), v.hasSuffix("\"") { v = String(v.dropFirst().dropLast()) }
        return v.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\\"", with: "\"")
    }

    /// Játékbeli jelölések eltávolítása: "~n~" sortörés, "~b~" színkód, "~BLIP_EMOJI_X~", HTML-címkék.
    private static func tidy(_ value: String) -> String {
        var v = value
        if v.contains("~") {
            // A gombok helye (pl. "~INPUT_AIM~") jelölőként megmarad: játék közben a képről olvasott gomb kerül a helyére.
            v = v.replacingOccurrences(of: "~INPUT_[A-Za-z0-9_]+~", with: " \(TextMatch.buttonMark) ", options: .regularExpression)
                .replacingOccurrences(of: "~n~", with: " ")
                .replacingOccurrences(of: "~[^~\\s]{1,40}~", with: "", options: .regularExpression)
        }
        if v.contains("<") { v = v.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression) }
        if v.contains("  ") || v.contains("\t") || v.contains("\n") {
            v = v.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        }
        return v.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
