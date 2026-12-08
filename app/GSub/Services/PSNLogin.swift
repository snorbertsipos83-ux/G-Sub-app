import Foundation

/// A PSN-fiókazonosító lekérése a Sony bejelentkezésével (ugyanaz, amit a Chiaki is használ).
enum PSNLogin {
    static let clientId = "ba495a24-818c-472b-b12d-ff231c1b5745"
    static let clientSecret = "mvaiZkRsAsI1IBkY"
    static let redirectPrefix = "https://remoteplay.dl.playstation.net/remoteplay/redirect"
    static let tokenURL = URL(string: "https://auth.api.sonyentertainmentnetwork.com/2.0/oauth/token")!

    static var loginURL: URL {
        var parts = URLComponents(string: "https://auth.api.sonyentertainmentnetwork.com/2.0/oauth/authorize")!
        parts.queryItems = [
            .init(name: "service_entity", value: "urn:service-entity:psn"),
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: clientId),
            .init(name: "redirect_uri", value: redirectPrefix),
            .init(name: "scope", value: "psn:clientapp"),
            .init(name: "request_locale", value: "hu_HU"),
            .init(name: "ui", value: "pr"),
            .init(name: "service_logo", value: "ps"),
            .init(name: "layout_type", value: "popup"),
            .init(name: "smcid", value: "remoteplay"),
            .init(name: "prompt", value: "always"),
            .init(name: "PlatformPrivacyWs1", value: "minimal"),
        ]
        return parts.url!
    }

    enum Failure: LocalizedError {
        case noCode, http(Int), noUser
        var errorDescription: String? {
            switch self {
            case .noCode: return "A bejelentkezés nem adott vissza kódot."
            case .http(let code): return "A Sony szervere hibát jelzett (HTTP \(code))."
            case .noUser: return "Nem sikerült kiolvasni a fiókazonosítót."
            }
        }
    }

    static func code(from url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "code" })?.value
    }

    private static var basicAuth: String {
        "Basic " + Data("\(clientId):\(clientSecret)".utf8).base64EncodedString()
    }

    /// A bejelentkezési kódból lekéri a 8 bájtos fiókazonosítót.
    static func accountId(code: String) async throws -> Data {
        var request = URLRequest(url: tokenURL)
        request.httpMethod = "POST"
        request.setValue(basicAuth, forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "grant_type", value: "authorization_code"),
            .init(name: "code", value: code),
            .init(name: "redirect_uri", value: redirectPrefix),
        ]
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["access_token"] as? String else { throw Failure.noUser }

        let escaped = token.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? token
        var info = URLRequest(url: URL(string: tokenURL.absoluteString + "/" + escaped)!)
        info.setValue(basicAuth, forHTTPHeaderField: "Authorization")
        let (infoData, infoResponse) = try await URLSession.shared.data(for: info)
        try check(infoResponse)
        guard let account = try JSONSerialization.jsonObject(with: infoData) as? [String: Any] else {
            throw Failure.noUser
        }
        let userId: UInt64?
        if let text = account["user_id"] as? String { userId = UInt64(text) }
        else if let number = account["user_id"] as? NSNumber { userId = number.uint64Value }
        else { userId = nil }
        guard var value = userId?.littleEndian else { throw Failure.noUser }
        return Data(bytes: &value, count: 8)
    }

    private static func check(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else { throw Failure.http(code) }
    }
}
