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

    private let defaults = UserDefaults.standard
    private var loading = true

    init() {
        if let id = defaults.data(forKey: "psnAccountId"), id.count == 8 { accountId = id }
        if let data = defaults.data(forKey: "consoles"),
           let list = try? JSONDecoder().decode([SavedConsole].self, from: data) { consoles = list }
        if defaults.object(forKey: "fullHD") != nil { fullHD = defaults.bool(forKey: "fullHD") }
        loading = false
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
    }
}
