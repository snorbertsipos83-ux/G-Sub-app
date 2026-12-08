import Foundation

/// Melyik mesterséges intelligencia fordítson.
enum AIProvider: String, CaseIterable, Codable, Identifiable {
    case claude, openai
    var id: String { rawValue }
    var title: String { self == .claude ? "Claude" : "ChatGPT" }
    var defaultModel: String { self == .claude ? "claude-haiku-5-5" : "gpt-5-mini" }
    var keychainAccount: String { self == .claude ? "anthropic" : "openai" }
    var keyHint: String { self == .claude ? "Kulcs: console.anthropic.com › API Keys" : "Kulcs: platform.openai.com › API keys" }
}

struct AISettings: Equatable {
    var provider: AIProvider
    var model: String
    var apiKey: String
    var isUsable: Bool { !apiKey.isEmpty && !model.isEmpty }
}

/// Egy angol–magyar sorpár, a fordítás szövegkörnyezetéhez.
struct LinePair: Codable, Equatable {
    var en: String
    var hu: String
}

enum AIError: LocalizedError {
    case noKey, http(Int, String), empty, badFormat
    var errorDescription: String? {
        switch self {
        case .noKey: return "Nincs megadva API-kulcs a beállításokban."
        case let .http(code, text):
            switch code {
            case 401: return "Érvénytelen API-kulcs."
            case 402, 429: return "Elfogyott a keret, vagy túl sok a kérés (HTTP \(code)). \(text)"
            default: return "A fordító hibát jelzett (HTTP \(code)). \(text)"
            }
        case .empty: return "A fordító üres választ adott."
        case .badFormat: return "A fordító válasza nem a várt formában jött."
        }
    }
}

/// Fordítás és feliratjavítás Claude-dal vagy ChatGPT-vel.
enum AITranslator {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        return URLSession(configuration: config)
    }()

    private static let style = """
    Természetes, élő, beszélt magyar nyelven fordíts, ahogy egy jó magyar szinkron vagy filmfelirat mondaná. \
    Ne szó szerint fordíts: az angol kifejezések, szleng, káromkodás és szójátékok magyar megfelelőjét használd, \
    a stílus és a hangnem maradjon meg (laza, durva, hivatalos stb.). \
    A tulajdonneveket (szereplők, helyek, cégek, járművek) ne fordítsd le. \
    Ha a sor elején a beszélő neve áll kettősponttal (pl. "Lucia:"), az maradjon változatlanul. \
    Tegeződés és magázódás a helyzethez illjen. A felirat legyen rövid és jól olvasható.
    """

    /// Egy felirat lefordítása, a játék nevével és az előző sorokkal mint szövegkörnyezettel.
    static func translate(_ text: String, game: String, context: [LinePair], settings: AISettings) async throws -> String {
        var prompt = "Játék: \(game)\n"
        if !context.isEmpty {
            prompt += "Az előző feliratok (angol → magyar), a szövegkörnyezethez:\n"
            for pair in context.suffix(6) { prompt += "- \(pair.en) → \(pair.hu)\n" }
        }
        prompt += "\nFordítsd le ezt a játékfeliratot magyarra. Csak a magyar fordítást írd, semmi mást:\n\(text)"
        let system = "Videojáték-feliratok profi magyar fordítója vagy. " + style
        let answer = try await complete(system: system, user: prompt, settings: settings, maxTokens: 400)
        return clean(answer)
    }

    /// Meglévő fordítások javítása: félrefordítások, döcögős mondatok, egységes nevek.
    /// A visszakapott tömb ugyanannyi elemű és ugyanabban a sorrendben van.
    static func revise(_ pairs: [LinePair], game: String, settings: AISettings) async throws -> [String] {
        let input = pairs.enumerated().map { ["i": $0.offset, "en": $0.element.en, "hu": $0.element.hu] as [String: Any] }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: input), as: UTF8.self)
        let system = """
        Videojáték-feliratok magyar fordításának lektora vagy. \(style) \
        Javítsd a félrefordításokat, a nyelvtani hibákat és a döcögős, tükörfordításszerű mondatokat. \
        Ami már jó, azt hagyd változatlanul.
        """
        let user = """
        Játék: \(game)
        Az alábbi JSON-tömb angol feliratokat ("en") és meglévő magyar fordításukat ("hu") tartalmazza.
        Válaszolj KIZÁRÓLAG egy JSON-tömbbel, ugyanennyi elemmel, ugyanebben a sorrendben,
        elemenként {"i": sorszám, "hu": "javított magyar szöveg"} formában. Semmi más szöveg ne legyen a válaszban.

        \(json)
        """
        let answer = try await complete(system: system, user: user, settings: settings, maxTokens: 8000)
        guard let start = answer.firstIndex(of: "["), let end = answer.lastIndex(of: "]"),
              let data = String(answer[start...end]).data(using: .utf8),
              let items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw AIError.badFormat
        }
        var result = pairs.map(\.hu)
        for item in items {
            guard let hu = item["hu"] as? String, !hu.isEmpty else { continue }
            let index = (item["i"] as? Int) ?? (item["i"] as? NSNumber)?.intValue ?? -1
            if result.indices.contains(index) { result[index] = clean(hu) }
        }
        return result
    }

    /// Több sor egyszerre fordítása (a gyűjtött, még fordítás nélküli sorokhoz).
    static func translateBatch(_ lines: [String], game: String, settings: AISettings) async throws -> [String?] {
        let input = lines.enumerated().map { ["i": $0.offset, "en": $0.element] as [String: Any] }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: input), as: UTF8.self)
        let system = "Videojáték-feliratok profi magyar fordítója vagy. " + style
        let user = """
        Játék: \(game)
        Fordítsd le magyarra az alábbi JSON-tömb angol szövegeit ("en"). A sorok egy játékból, nagyjából
        a megjelenésük sorrendjében jönnek, így egymás szövegkörnyezetét adják.
        Válaszolj KIZÁRÓLAG egy JSON-tömbbel, ugyanennyi elemmel, elemenként {"i": sorszám, "hu": "magyar fordítás"} formában.

        \(json)
        """
        let answer = try await complete(system: system, user: user, settings: settings, maxTokens: 8000)
        guard let start = answer.firstIndex(of: "["), let end = answer.lastIndex(of: "]"),
              let data = String(answer[start...end]).data(using: .utf8),
              let items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw AIError.badFormat
        }
        var result = [String?](repeating: nil, count: lines.count)
        for item in items {
            guard let hu = item["hu"] as? String, !hu.isEmpty else { continue }
            let index = (item["i"] as? Int) ?? (item["i"] as? NSNumber)?.intValue ?? -1
            if result.indices.contains(index) { result[index] = clean(hu) }
        }
        return result
    }

    /// A kulcs kipróbálása egy rövid kéréssel.
    static func test(settings: AISettings) async throws -> String {
        try await translate("Hey, you made it! Let's go.", game: "Teszt", context: [], settings: settings)
    }

    private static func clean(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count >= 2, let first = value.first, let last = value.last,
           (first == "\"" && last == "\"") || (first == "„" && last == "”") {
            value = String(value.dropFirst().dropLast())
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func complete(system: String, user: String, settings: AISettings, maxTokens: Int) async throws -> String {
        guard !settings.apiKey.isEmpty else { throw AIError.noKey }
        var request: URLRequest
        let body: [String: Any]
        switch settings.provider {
        case .claude:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
            request.setValue(settings.apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body = [
                "model": settings.model,
                "max_tokens": maxTokens,
                "system": system,
                "messages": [["role": "user", "content": user]],
            ]
        case .openai:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
            request.setValue("Bearer \(settings.apiKey)", forHTTPHeaderField: "Authorization")
            body = [
                "model": settings.model,
                "max_completion_tokens": maxTokens * 4,
                "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
            ]
        }
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200...299).contains(code) else {
            let message = ((json?["error"] as? [String: Any])?["message"] as? String) ?? ""
            throw AIError.http(code, String(message.prefix(160)))
        }
        let text: String?
        switch settings.provider {
        case .claude:
            text = (json?["content"] as? [[String: Any]])?
                .compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
                .joined()
        case .openai:
            text = ((json?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String
        }
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AIError.empty }
        return text
    }
}
