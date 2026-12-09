import Foundation
import AVFoundation
import CryptoKit

/// Egy ElevenLabs-hang.
struct VoiceInfo: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    /// Az ElevenLabs szerinti nem ("male"/"female"), ha meg van adva.
    var gender: String? = nil
    /// Az ElevenLabs-címkék és a leírás (stílus szerinti választáshoz).
    var traits: String? = nil
}

/// Magyar hangos felolvasás (szinkron) az ElevenLabs szolgáltatással.
/// A már egyszer felolvasott mondatokat elmenti, így azok ismétlésnél nem kerülnek újra pénzbe.
final class Narrator: NSObject, AVAudioPlayerDelegate {
    private let apiKey: String
    private let voice: String
    private let voices: [VoiceInfo]
    private let perSpeaker: Bool
    private let maleVoice: String
    private let femaleVoice: String
    private let genders: [String: String]
    private let speakerVoices: [String: String]
    /// Új szereplő név jelzése (a beállításoknál a szereplők listájához).
    var onSpeaker: (@MainActor (String) -> Void)?
    /// Ha megadják és igazat ad vissza, a hang máshol szól (a tévén), nem a telefonon.
    var output: (@MainActor (Data) -> Bool)?
    private var remoteTimer: DispatchWorkItem?
    private var player: AVAudioPlayer?
    private var pending: (text: String, voice: String)?
    private var busy = false
    private var lastSpoken = ""

    init(apiKey: String, voice: String, voices: [VoiceInfo], perSpeaker: Bool,
         maleVoice: String = "", femaleVoice: String = "", genders: [String: String] = [:], speakerVoices: [String: String] = [:]) {
        self.speakerVoices = speakerVoices
        self.apiKey = apiKey
        self.voice = voice
        self.voices = voices
        self.perSpeaker = perSpeaker
        self.maleVoice = maleVoice
        self.femaleVoice = femaleVoice
        self.genders = genders
    }

    /// A mondat felolvasása. Ha épp beszél, a legújabb mondat vár a sorára (a régebbiek kimaradnak, hogy ne csússzon el).
    func speak(_ line: String) {
        let (speaker, rest) = TextMatch.splitSpeaker(line)
        let text = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2, text != lastSpoken else { return }
        lastSpoken = text
        let chosen = voiceFor(speaker: speaker)
        guard !chosen.isEmpty else { return }
        if busy || player?.isPlaying == true || remoteTimer != nil { pending = (text, chosen); return }
        play(text, voice: chosen)
    }

    func stop() {
        pending = nil
        remoteTimer?.cancel()
        remoteTimer = nil
        player?.stop()
        player = nil
    }

    /// Egy szereplőnek mindig ugyanaz az egy hangja van (lásd VoiceCast).
    private func voiceFor(speaker: String) -> String {
        let name = VoiceCast.key(speaker)
        guard perSpeaker, !name.isEmpty else { return voice }
        if let report = onSpeaker { Task { @MainActor in report(name) } }
        if let named = VoiceCast.namedVoice(for: name, in: voices) { return named.id }
        if let own = speakerVoices[name], voices.contains(where: { $0.id == own }) { return own }
        switch VoiceCast.gender(of: name, overrides: genders) {
        case .male: return maleVoice.isEmpty ? voice : maleVoice
        case .female: return femaleVoice.isEmpty ? voice : femaleVoice
        case nil: return voice
        }
    }

    private func play(_ text: String, voice: String) {
        busy = true
        Task { [weak self] in
            guard let self else { return }
            let data = try? await Self.audio(text: text, voice: voice, apiKey: self.apiKey)
            await MainActor.run {
                self.busy = false
                if let data, let output = self.output, output(data) {
                    // A tévén szól: annyit várunk, amilyen hosszú a mondat, utána jöhet a következő.
                    let length = (try? AVAudioPlayer(data: data))?.duration ?? 3
                    let work = DispatchWorkItem { [weak self] in self?.remoteTimer = nil; self?.next() }
                    self.remoteTimer = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + length + 0.2, execute: work)
                } else if let data, let player = try? AVAudioPlayer(data: data) {
                    let session = AVAudioSession.sharedInstance()
                    if session.category != .playback { try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers]) }
                    try? session.setActive(true)
                    player.delegate = self
                    player.play()
                    self.player = player
                } else {
                    self.next()
                }
            }
        }
    }

    private func next() {
        guard let p = pending else { return }
        pending = nil
        play(p.text, voice: p.voice)
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { self.next() }
    }

    // MARK: - ElevenLabs

    private static var cacheFolder: URL {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Felolvasas")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func audio(text: String, voice: String, apiKey: String) async throws -> Data {
        let digest = SHA256.hash(data: Data((voice + "|" + text).utf8)).map { String(format: "%02x", $0) }.joined()
        let file = cacheFolder.appendingPathComponent(digest + ".mp3")
        if let cached = try? Data(contentsOf: file), !cached.isEmpty { return cached }
        var request = URLRequest(url: URL(string: "https://api.elevenlabs.io/v1/text-to-speech/\(voice)?output_format=mp3_44100_128")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "xi-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("audio/mpeg", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "text": text, "model_id": "eleven_flash_v2_5", "language_code": "hu",
        ])
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, !data.isEmpty else { throw NarratorError.http(code, String(data: data, encoding: .utf8) ?? "") }
        try? data.write(to: file)
        return data
    }

    static func voices(apiKey: String) async throws -> [VoiceInfo] {
        // A v2-es lista gyorsabb (lapozott); a régi, teljes lista sokszor időtúllépéssel járt.
        var request = URLRequest(url: URL(string: "https://api.elevenlabs.io/v2/voices?page_size=100")!)
        request.setValue(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "xi-api-key")
        request.timeoutInterval = 45
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .timedOut || error.code == .networkConnectionLost {
            // Egyszer újrapróbáljuk.
            (data, response) = try await URLSession.shared.data(for: request)
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw NarratorError.http(code, String(data: data, encoding: .utf8) ?? "") }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let list = (json?["voices"] as? [[String: Any]]) ?? []
        return list.compactMap { v in
            guard let id = v["voice_id"] as? String, let name = v["name"] as? String else { return nil }
            let labels = (v["labels"] as? [String: Any]) ?? [:]
            let gender = (labels["gender"] as? String)?.lowercased()
            let traits = (labels.values.compactMap { $0 as? String } + [(v["description"] as? String) ?? ""])
                .joined(separator: " ").lowercased()
            return VoiceInfo(id: id, name: name, gender: gender, traits: traits)
        }
    }

    /// Egy kis próba-felolvasás a beállításoknál.
    private static var testPlayer: AVAudioPlayer?
    static func test(apiKey: String, voice: String) async throws {
        let data = try await audio(text: "Szia! Így fognak szólni a magyar feliratok játék közben.", voice: voice, apiKey: apiKey)
        await MainActor.run {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
            testPlayer = try? AVAudioPlayer(data: data)
            testPlayer?.play()
        }
    }
}

enum NarratorError: LocalizedError {
    case http(Int, String)
    var errorDescription: String? {
        switch self {
        case .http(let code, let body):
            if body.contains("missing_permissions") {
                return "Az ElevenLabs-kulcsnak nincs ehhez joga. Az elevenlabs.io oldalon az API Keys résznél a kulcsnál engedélyezd a „Text to Speech” és a „Voices” (olvasás) hozzáférést, vagy készíts új kulcsot teljes hozzáféréssel."
            }
            if body.contains("quota") || body.contains("credits") { return "Elfogyott az ElevenLabs keret (kredit)." }
            if body.contains("unusual_activity") { return "Az ElevenLabs szokatlan forgalom miatt letiltotta az ingyenes kulcsot (pl. VPN miatt). Ingyenes fióknál VPN nélkül, vagy fizetős csomaggal működik." }
            if code == 401 { return "Az ElevenLabs nem fogadta el a kulcsot (HTTP 401). \(body.prefix(140))" }
            if code == 0 { return "Nincs kapcsolat az ElevenLabs szerverével." }
            return "Az ElevenLabs hibát jelzett (HTTP \(code)). \(body.prefix(140))"
        }
    }
}
