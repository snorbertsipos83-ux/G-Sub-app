import Foundation
import Vision
import CoreVideo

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
        static let empty = Reading(text: "", box: nil)
    }

    static func read(_ frame: CVPixelBuffer, region: ScreenRegion) -> Reading {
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
        let found = (request.results ?? [])
            .filter { $0.topCandidates(1).first.map { $0.confidence > 0.4 } ?? false }
            .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        let text = found.compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        // Csak akkor szöveg, ha van benne legalább két betűs szó.
        guard text.range(of: "[A-Za-z]{2,}", options: .regularExpression) != nil else { return .empty }
        var box: CGRect?
        for observation in found {
            let b = observation.boundingBox
            let h = b.height * roi.height
            let rect = CGRect(x: roi.minX + b.minX * roi.width, y: 1 - (roi.minY + b.minY * roi.height) - h,
                              width: b.width * roi.width, height: h)
            box = box.map { $0.union(rect) } ?? rect
        }
        return Reading(text: text, box: box)
    }

    /// A felismert szövegsorok helye (bal felső sarokból mért, 0...1) egy keresési területen belül.
    static func textBoxes(_ frame: CVPixelBuffer, in region: ScreenRegion) -> [CGRect] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        request.regionOfInterest = region.visionRect
        request.minimumTextHeight = 0.012
        guard (try? VNImageRequestHandler(cvPixelBuffer: frame, options: [:]).perform([request])) != nil else { return [] }
        let roi = region.visionRect
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first, candidate.confidence > 0.4,
                  candidate.string.range(of: "[A-Za-z]{2,}", options: .regularExpression) != nil else { return nil }
            // A boundingBox a keresési területhez képest értendő: visszaalakítjuk a teljes képre.
            let b = observation.boundingBox
            let x = roi.minX + b.minX * roi.width
            let yBottom = roi.minY + b.minY * roi.height
            let h = b.height * roi.height
            return CGRect(x: x, y: 1 - yBottom - h, width: b.width * roi.width, height: h)
        }
    }
}

/// A felirat és a feladat sávjának automatikus megkeresése a képen talált szövegsorokból.
enum RegionDetector {
    /// Ahol keresünk: a kép alsó fele, a sarkokat (térkép, kijelzők) kihagyva.
    static let searchArea = ScreenRegion(x: 0.08, y: 0.45, width: 0.84, height: 0.53)

    struct Result {
        var dialogue: ScreenRegion?
        var objective: ScreenRegion?
    }

    static func detect(from boxes: [CGRect]) -> Result {
        // Csak a középre igazított, feliratméretű sorok számítanak.
        let lines = boxes.filter { $0.height >= 0.012 && $0.height <= 0.08 && $0.width >= 0.04 && abs($0.midX - 0.5) < 0.3 }
        guard !lines.isEmpty else { return Result() }
        // Sorokba rendezés függőleges helyzet szerint.
        var rows: [CGRect] = []
        for box in lines.sorted(by: { $0.midY < $1.midY }) {
            if let last = rows.last, abs(last.midY - box.midY) < max(last.height, box.height) * 0.6 {
                rows[rows.count - 1] = last.union(box)
            } else {
                rows.append(box)
            }
        }
        // A legnagyobb függőleges rés választja el a feliratot (fent) a feladattól (lent).
        var split: Int?
        var bestGap = 0.0
        for i in 1..<max(rows.count, 1) where rows.count > 1 {
            let gap = rows[i].minY - rows[i - 1].maxY
            let lineHeight = (rows[i].height + rows[i - 1].height) / 2
            if gap > lineHeight * 0.9, gap > bestGap { bestGap = gap; split = i }
        }
        if let split {
            return Result(dialogue: band(Array(rows[..<split]), extraLines: 1),
                          objective: band(Array(rows[split...]), extraLines: 0))
        }
        return Result(dialogue: band(rows, extraLines: 1), objective: nil)
    }

    /// Egy sorcsoportot körülvevő sáv: középre igazítva, szélesebbre hagyva a hosszabb mondatoknak,
    /// és felfelé plusz sorokkal, mert a többsoros felirat felfelé nő.
    private static func band(_ rows: [CGRect], extraLines: Int) -> ScreenRegion {
        let union = rows.dropFirst().reduce(rows[0]) { $0.union($1) }
        let lineHeight = rows.map(\.height).reduce(0, +) / Double(rows.count)
        let width = min(max(union.width + 0.12, 0.6), 0.9)
        let top = union.minY - lineHeight * (0.4 + Double(extraLines) * 1.3)
        let bottom = union.maxY + lineHeight * 0.4
        return ScreenRegion(x: union.midX - width / 2, y: top, width: width, height: bottom - top).clamped
    }
}

/// A két sáv együtt (játékonként eltárolva).
struct RegionSet: Codable, Equatable {
    var dialogue: ScreenRegion
    var objective: ScreenRegion
    var autoTrack: Bool
}

/// Ismert játékok bevált sávjai.
enum RegionPresets {
    static func preset(for gameName: String) -> RegionSet? {
        let name = gameName.lowercased().replacingOccurrences(of: " ", with: "")
        // GTA VI: a párbeszéd a kép alsó negyedében középen, alatta egysoros feladat legalul.
        if name.contains("gtavi") || name.contains("gta6") || name.contains("grandtheftautovi") || name.contains("grandtheftauto6") {
            return RegionSet(dialogue: ScreenRegion(x: 0.152, y: 0.706, width: 0.698, height: 0.236),
                             objective: ScreenRegion(x: 0.20, y: 0.942, width: 0.60, height: 0.055),
                             autoTrack: false)
        }
        return nil
    }
}
