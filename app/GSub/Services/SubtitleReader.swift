import Foundation
import Vision
import CoreVideo
import CoreImage
import UIKit

/// A beszélő nevének színe a kiolvasott képpontokból (RGBA).
enum SpeakerColor {
    /// A szöveg színe: a telített (színes) és elég világos képpontok átlaga. Ha alig van színes képpont, a szöveg fehér/szürke → nil.
    static func estimate(pixels: [UInt8], count: Int) -> String? {
        var colored: [(r: Int, g: Int, b: Int)] = []
        var bright = 0
        for i in 0..<count {
            let r = Int(pixels[i * 4]), g = Int(pixels[i * 4 + 1]), b = Int(pixels[i * 4 + 2])
            let mx = max(r, g, b), mn = min(r, g, b)
            guard mx > 90 else { continue }
            bright += 1
            if Double(mx - mn) / Double(mx) > 0.35 { colored.append((r, g, b)) }
        }
        // Legalább a világos képpontok ötöde legyen színes (különben fehér a név, és csak a háttér színes).
        guard colored.count >= 6, colored.count * 5 >= bright else { return nil }
        // A legtelítettebb fele számít (a betűk közepe), az élek elmosódott színe nem.
        let sorted = colored.sorted { (max($0.r, $0.g, $0.b) - min($0.r, $0.g, $0.b)) > (max($1.r, $1.g, $1.b) - min($1.r, $1.g, $1.b)) }
        let top = sorted.prefix(max(6, sorted.count / 2))
        let r = top.map(\.r).reduce(0, +) / top.count, g = top.map(\.g).reduce(0, +) / top.count, b = top.map(\.b).reduce(0, +) / top.count
        // Kicsit élénkítjük, hogy a fekete dobozon is jól látsszon.
        let m = max(r, g, b, 1)
        let k = min(255.0 / Double(m), 1.25)
        return String(format: "%02x%02x%02x", min(255, Int(Double(r) * k)), min(255, Int(Double(g) * k)), min(255, Int(Double(b) * k)))
    }
}

/// Egy sáv a képen, a kép méretéhez viszonyítva (0...1), bal felső sarokból mérve.
struct ScreenRegion: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    /// Párbeszédes felirat: a kép alsó harmadában, középen.
    static let dialogueDefault = ScreenRegion(x: 0.15, y: 0.70, width: 0.70, height: 0.17)
    /// Feladat (küldetés-utasítás): fix helyen, a kép legalján.
    static let objectiveDefault = ScreenRegion(x: 0.12, y: 0.87, width: 0.76, height: 0.125)

    var clamped: ScreenRegion {
        let w = min(max(width, 0.05), 1), h = min(max(height, 0.03), 1)
        return ScreenRegion(x: min(max(x, 0), 1 - w), y: min(max(y, 0), 1 - h), width: w, height: h)
    }

    /// A Vision bal alsó sarokból mér.
    var visionRect: CGRect {
        let r = clamped
        return CGRect(x: r.x, y: 1 - r.y - r.height, width: r.width, height: r.height)
    }
}

/// Az angol szöveg kiolvasása a játék képéből (Apple Vision, a telefonon helyben).
enum SubtitleReader {
    struct Reading: Equatable {
        var text: String
        /// Hol van a szöveg a képen (bal felső sarokból mérve, 0...1).
        var box: CGRect?
        /** Az angol sorok átlagos magassága (a kép magasságához képest) és a sorok száma: ehhez igazodik a magyar betűméret. */
        var lineHeight: Double? = nil
        var lineCount = 1
        var rows: [CGRect] = []
        /// A beszélő nevének színe a játékban (pl. "Lucia:" kékkel), hexában; nil, ha fehér vagy nincs név.
        var speakerColor: String? = nil
        static let empty = Reading(text: "", box: nil)
    }

    /// - Parameter cluster: feliratnál csak az alsó, egybefüggő sorcsoportot vesszük (a többi kiírás – rádió-,
    ///   HUD-szöveg máshol – ne keveredjen bele, és ne húzza el a doboz helyét).
    static func read(_ frame: CVPixelBuffer, region: ScreenRegion, cluster: Bool = false, darkOnly: Bool = false, dialogue: Bool = false) -> Reading {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = true
        let roi = region.visionRect
        request.regionOfInterest = roi
        request.minimumTextHeight = 0.015
        do {
            try VNImageRequestHandler(cvPixelBuffer: frame, options: [:]).perform([request])
        } catch {
            return .empty
        }
        // Sorok a teljes képhez viszonyítva, bal felső sarokból mérve.
        func toImage(_ b: CGRect) -> CGRect {
            let h = b.height * roi.height
            return CGRect(x: roi.minX + b.minX * roi.width, y: 1 - (roi.minY + b.minY * roi.height) - h,
                          width: b.width * roi.width, height: h)
        }
        var lines: [(text: String, rect: CGRect, speaker: CGRect?)] = (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first, candidate.confidence > 0.4 else { return nil }
            var speaker: CGRect?
            let text = candidate.string
            if let r = text.range(of: "^[A-Z][A-Za-z0-9 .'\\-]{0,28}:", options: .regularExpression) {
                if let box = try? candidate.boundingBox(for: r) {
                    speaker = toImage(box.boundingBox)
                } else {
                    // Ha a Vision nem adja meg a név helyét, a sor elejéből becsüljük (betűszám arányában).
                    let full = toImage(observation.boundingBox)
                    let share = Double(text.distance(from: text.startIndex, to: r.upperBound)) / Double(max(text.count, 1))
                    speaker = CGRect(x: full.minX, y: full.minY, width: full.width * share, height: full.height)
                }
            }
            return (text, toImage(observation.boundingBox), speaker)
        }
        // Rendszámok, számok és hasonló nem-mondat kiírások kiszűrése.
        lines = lines.filter { !SubtitleReader.looksLikeJunk($0.text) }
        // Csak a sötét (fekete) feliratháttéren lévő szöveg: a játék képén lévő feliratok (táblák, rendszámok) kimaradnak.
        if darkOnly { lines = lines.filter { SubtitleReader.isOnDarkBackground(frame, $0.rect) } }
        // Párbeszédnél a rövid, mondatvég nélküli kiírások (fegyvernév, "Pickup", tárgyak) nem feliratok.
        if dialogue { lines = lines.filter { !SubtitleReader.looksLikeLabel($0.text) } }
        guard !lines.isEmpty else { return .empty }
        if cluster, lines.count > 1 {
            // Alulról felfelé: az alsó sorhoz csak a hozzá közeli, vele egy oszlopban lévő sorok tartoznak.
            let sorted = lines.sorted { $0.rect.maxY > $1.rect.maxY }
            var group = [sorted[0]]
            var area = sorted[0].rect
            for line in sorted.dropFirst() {
                let gap = area.minY - line.rect.maxY
                let overlaps = line.rect.maxX > area.minX - 0.05 && line.rect.minX < area.maxX + 0.05
                guard overlaps else { continue }
                guard gap < line.rect.height * 1.3 else { break }
                group.append(line)
                area = area.union(line.rect)
            }
            lines = group
        }
        lines.sort { $0.rect.minY < $1.rect.minY }
        let text = lines.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        // Csak akkor szöveg, ha van benne legalább két betűs szó.
        guard text.range(of: "[A-Za-z]{2,}", options: .regularExpression) != nil else { return .empty }
        let box = lines.dropFirst().reduce(lines[0].rect) { $0.union($1.rect) }
        // Egy sorba eső darabok (pl. gombikon miatt kettévágott sor) egy sornak számítanak.
        var rows: [CGRect] = []
        for line in lines {
            if let i = rows.firstIndex(where: { abs($0.midY - line.rect.midY) < max($0.height, line.rect.height) * 0.5 }) {
                rows[i] = rows[i].union(line.rect)
            } else { rows.append(line.rect) }
        }
        let heights = rows.map(\.height).sorted()
        let median = heights[heights.count / 2]
        let color = lines.first(where: { $0.speaker != nil })?.speaker.flatMap { dominantColor(frame, in: $0) }
        return Reading(text: text, box: box, lineHeight: Double(median), lineCount: rows.count, rows: rows, speakerColor: color)
    }

    private static let colorContext = CIContext(options: [.workingColorSpace: NSNull()])

    /// Egy-két szavas felirat beszélő és mondatvégi írásjel nélkül (pl. "Knife", "Pickup", "Pump Shotgun").
    static func looksLikeLabel(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        if !TextMatch.splitSpeaker(t).speaker.isEmpty { return false }
        // Csupa nagybetűs rövid kiírás (matrica, felirat egy autón vagy táblán): a párbeszéd kis- és nagybetűs.
        if !t.contains(where: \.isLowercase), t.split(separator: " ").count <= 5 { return true }
        if let last = t.last, ".!?…\"'”-".contains(last) { return false }
        return t.split(separator: " ").count <= 2
    }

    /// Rendszám, szám, rövid csupa nagybetűs kód: nem felirat.
    static func looksLikeJunk(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return true }
        let letters = t.filter(\.isLetter)
        if letters.isEmpty { return true }
        let hasDigit = t.contains(where: \.isNumber)
        let hasLower = t.contains(where: \.isLowercase)
        let words = t.split(separator: " ").count
        return hasDigit && !hasLower && t.count <= 10 && words <= 2
    }

    /// A szöveg mögötti háttér sötét-e (a játék fekete feliratháttere): a képpontok mediánja alapján.
    static func isOnDarkBackground(_ frame: CVPixelBuffer, _ rect: CGRect) -> Bool {
        let w = CGFloat(CVPixelBufferGetWidth(frame)), h = CGFloat(CVPixelBufferGetHeight(frame))
        let padded = rect.insetBy(dx: -rect.height * 0.3, dy: -rect.height * 0.25).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        let crop = CGRect(x: padded.minX * w, y: (1 - padded.maxY) * h, width: padded.width * w, height: padded.height * h).integral
        guard crop.width >= 4, crop.height >= 4 else { return false }
        let outW = 48, outH = 12
        let image = CIImage(cvPixelBuffer: frame).cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(outW) / crop.width, y: CGFloat(outH) / crop.height))
        var pixels = [UInt8](repeating: 0, count: outW * outH * 4)
        colorContext.render(image, toBitmap: &pixels, rowBytes: outW * 4, bounds: CGRect(x: 0, y: 0, width: outW, height: outH),
                            format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        var lum: [Int] = []
        lum.reserveCapacity(outW * outH)
        for i in 0..<(outW * outH) {
            lum.append((Int(pixels[i * 4]) * 3 + Int(pixels[i * 4 + 1]) * 6 + Int(pixels[i * 4 + 2])) / 10)
        }
        lum.sort()
        // A betűk a képpontok kisebb része; a medián a háttért mutatja.
        return lum[lum.count / 2] < 85
    }

    /// A szöveg színe egy kis területen: a legvilágosabb képpontok átlaga. Fehér/szürke szövegnél nil.
    static func dominantColor(_ frame: CVPixelBuffer, in rect: CGRect) -> String? {
        let w = CGFloat(CVPixelBufferGetWidth(frame)), h = CGFloat(CVPixelBufferGetHeight(frame))
        // A CIImage bal alsó sarokból mér.
        let crop = CGRect(x: rect.minX * w, y: (1 - rect.maxY) * h, width: rect.width * w, height: rect.height * h).integral
        guard crop.width >= 4, crop.height >= 4 else { return nil }
        let outW = 48, outH = 12
        let image = CIImage(cvPixelBuffer: frame).cropped(to: crop)
            .transformed(by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(outW) / crop.width, y: CGFloat(outH) / crop.height))
        var pixels = [UInt8](repeating: 0, count: outW * outH * 4)
        colorContext.render(image, toBitmap: &pixels, rowBytes: outW * 4, bounds: CGRect(x: 0, y: 0, width: outW, height: outH),
                            format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return SpeakerColor.estimate(pixels: pixels, count: outW * outH)
    }
}

/// Egy olvasási terület: a képnek az a része, ahonnan az app szöveget olvas ki és fordít.
struct ReadArea: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case dialogue, objective, info, message, other
        var id: String { rawValue }
        var title: String {
            switch self {
            case .dialogue: return "Felirat (párbeszéd)"
            case .objective: return "Feladat"
            case .info: return "Tipp / információ"
            case .message: return "Üzenet / értesítés"
            case .other: return "Egyéb szöveg"
            }
        }
        var defaultColor: String {
            switch self {
            case .dialogue: return "ffffff"
            case .objective: return "ffd60a"
            case .info: return "64d2ff"
            case .message: return "d7a6ff"
            case .other: return "7ee08a"
            }
        }
        /// Az MI-nek adott tipp a szöveg jellegéről.
        var aiHint: String? {
            switch self {
            case .dialogue: return nil
            case .objective: return "ez egy küldetés-feladat, rövid felszólító mondatként fordítsd"
            case .info: return "ez egy játékbeli tipp vagy információs szöveg, a gombok és menüpontok nevét hagyd angolul"
            case .message: return "ez egy telefonos üzenet vagy értesítés, laza, beszélt nyelven fordítsd"
            case .other: return "ez egy játékbeli kiírás"
            }
        }
        var symbol: String {
            switch self {
            case .dialogue: return "text.bubble"
            case .objective: return "flag"
            case .info: return "info.circle"
            case .message: return "message"
            case .other: return "text.viewfinder"
            }
        }
    }

    var id = UUID()
    var name: String
    var kind: Kind
    var region: ScreenRegion
    var enabled = true
    var color: String
    /// Régi beállítás (automatikus követés) – már nincs használatban.
    var follow = false
    /// Csak a sötét (fekete) feliratháttéren lévő szöveget olvassa.
    var darkBackgroundOnly: Bool?
    /// Alapból a párbeszéd-zóna csak a fekete feliratháttéren lévő szöveget olvassa (autók matricái, táblák kimaradnak).
    var readsDarkOnly: Bool { darkBackgroundOnly ?? (kind == .dialogue) }

    // MARK: Feliratzóna: ahol a fordítás megjelenik, és hogyan néz ki

    /// A feliratzóna helye és mérete (nil = ugyanott, ahol az olvasási zóna).
    var show: ScreenRegion?
    /// Betűtípus: "default", "rounded", "serif", "mono".
    var fontDesign: String?
    /// Betűméret (1 = alap).
    var fontScale: Double?
    var bold: Bool?
    /// Kiemelés: "none", "shadow", "outline".
    var effect: String?
    /// A szöveg körüli doboz színe (hex) és átlátszósága (0 = nincs doboz).
    var boxColor: String?
    var boxOpacity: Double?
    /// A feliratzóna hátterének elsötétítése (0…1; 1 = teljesen takar).
    var dim: Double?
    /// Az előző sor halványan fent marad.
    var showPrevious: Bool?
    /// A beszélő neve a játékban látott színnel.
    var speakerColor: Bool?
    /// A magyar szöveg az angol felirat helyére kerül, és követi azt (méretben és helyben is), eltakarva az angolt.
    var followText: Bool?

    var zone: ScreenRegion { (show ?? region).clamped }
    var zoneFontDesign: String { fontDesign ?? "default" }
    var zoneFontScale: Double { fontScale ?? 1 }
    var zoneBold: Bool { bold ?? true }
    var zoneEffect: String { effect ?? "shadow" }
    var zoneBoxColor: String { boxColor ?? "000000" }
    var zoneBoxOpacity: Double { boxOpacity ?? 0.75 }
    var zoneDim: Double { dim ?? 0 }
    var zoneShowPrevious: Bool { showPrevious ?? false }
    var zoneSpeakerColor: Bool { speakerColor ?? true }
    var zoneFollow: Bool { followText ?? true }

    init(name: String? = nil, kind: Kind, region: ScreenRegion, enabled: Bool = true, follow: Bool = false) {
        self.name = name ?? kind.title
        self.kind = kind
        self.region = region
        self.enabled = enabled
        self.color = kind.defaultColor
        self.follow = follow
    }
}

/// Ismert játékok bevált olvasási területei.
enum AreaPresets {
    static var standard: [ReadArea] {
        [ReadArea(name: "Felirat", kind: .dialogue, region: .dialogueDefault),
         ReadArea(name: "Feladat", kind: .objective, region: .objectiveDefault)]
    }

    static func preset(for gameName: String) -> [ReadArea]? {
        let name = gameName.lowercased().replacingOccurrences(of: " ", with: "")
        if name.contains("gtavi") || name.contains("gta6") || name.contains("grandtheftautovi") || name.contains("grandtheftauto6") {
            return [
                ReadArea(name: "Felirat", kind: .dialogue, region: ScreenRegion(x: 0.152, y: 0.706, width: 0.698, height: 0.236)),
                ReadArea(name: "Feladat", kind: .objective, region: ScreenRegion(x: 0.20, y: 0.942, width: 0.60, height: 0.055)),
                ReadArea(name: "Tipp (bal fent)", kind: .info, region: ScreenRegion(x: 0.0, y: 0.22, width: 0.28, height: 0.24)),
                ReadArea(name: "Tipp (középen)", kind: .info, region: ScreenRegion(x: 0.25, y: 0.35, width: 0.50, height: 0.27), enabled: false),
                ReadArea(name: "Értesítés (jobb fent)", kind: .message, region: ScreenRegion(x: 0.763, y: 0.22, width: 0.237, height: 0.24)),
                ReadArea(name: "Üzenet (jobb lent)", kind: .message, region: ScreenRegion(x: 0.78, y: 0.785, width: 0.22, height: 0.205)),
                ReadArea(name: "Helyszín (bal lent)", kind: .other, region: ScreenRegion(x: 0.0, y: 0.743, width: 0.198, height: 0.124), enabled: false),
            ]
        }
        return nil
    }
}

/// A legutóbbi játékkép eltárolása, hogy a beállításoknál háttérként látszódjon.
enum FrameSnapshot {
    private static let context = CIContext()
    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("lastFrame.jpg")
    }

    static func image(from frame: CVPixelBuffer, maxWidth: CGFloat = 1280) -> UIImage? {
        var image = CIImage(cvPixelBuffer: frame)
        let scale = min(1, maxWidth / image.extent.width)
        if scale < 1 { image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) }
        guard let cg = context.createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    static func save(_ frame: CVPixelBuffer) {
        guard let data = image(from: frame)?.jpegData(compressionQuality: 0.7) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static func load() -> UIImage? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
}
