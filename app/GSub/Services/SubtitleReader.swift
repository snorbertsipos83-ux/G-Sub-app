import Foundation
import Vision
import CoreVideo

/// Az angol felirat kiolvasása a játék képéből (Apple Vision, a telefonon helyben).
enum SubtitleReader {
    /// A kép alsó része, ahol a játékok feliratai általában vannak (Vision-koordináták: az origó bal lent).
    static let defaultRegion = CGRect(x: 0.05, y: 0.0, width: 0.90, height: 0.32)

    static func read(_ frame: CVPixelBuffer, region: CGRect = defaultRegion) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = true
        request.regionOfInterest = region
        request.minimumTextHeight = 0.02
        do {
            try VNImageRequestHandler(cvPixelBuffer: frame, options: [:]).perform([request])
        } catch {
            return ""
        }
        let lines = (request.results ?? [])
            .filter { $0.topCandidates(1).first.map { $0.confidence > 0.4 } ?? false }
            .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .compactMap { $0.topCandidates(1).first?.string }
        let text = lines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        // Csak akkor felirat, ha van benne legalább két betűs szó.
        guard text.range(of: "[A-Za-z]{2,}", options: .regularExpression) != nil else { return "" }
        return text
    }
}
