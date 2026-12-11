import Foundation
import AVFoundation
import AVKit
import CoreImage
import UIKit
import SwiftUI

/// Háttérben futás: amíg kapcsolódva vagy, az app nem alszik el, ha kilépsz belőle vagy lezárod a telefont,
/// így a kapcsolat, a szövegfelismerés, a fordítás és a sorgyűjtés tovább megy.
/// (Egy néma hanglejátszás tartja ébren; a játék hangját nem befolyásolja.)
final class BackgroundKeepAlive {
    private var player: AVAudioPlayer?

    func start() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? session.setActive(true)
        guard player == nil, let player = try? AVAudioPlayer(data: Self.silentWAV()) else { return }
        player.numberOfLoops = -1
        player.volume = 0
        player.play()
        self.player = player
    }

    func stop() {
        player?.stop()
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Egy másodpercnyi csend WAV-formátumban.
    private static func silentWAV() -> Data {
        let sampleRate: UInt32 = 8000, samples: UInt32 = 8000
        var data = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 2)) }
        data.append("RIFF".data(using: .ascii)!); u32(36 + samples * 2)
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!); u32(16); u16(1); u16(1); u32(sampleRate); u32(sampleRate * 2); u16(2); u16(16)
        data.append("data".data(using: .ascii)!); u32(samples * 2)
        data.append(Data(count: Int(samples * 2)))
        return data
    }
}

/// A magyar feliratok ráégetése a képre (a kép-a-képben ablakhoz, ahol a felület nem látszik).
final class SubtitleBurner {
    private let lock = NSLock()
    private var overlay: CIImage?
    private var overlaySize: CGSize = .zero
    struct Line: Equatable {
        let text: String
        let previous: String
        let area: ReadArea
        let speakerColor: String?
        /// Az angol felirat helye és sormagassága (takarásnál ide kerül a magyar).
        var box: CGRect? = nil
        var lineHeight: Double? = nil
        var lineCount = 1
    }

    private var lines: [Line] = []
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var pool: CVPixelBufferPool?
    private var poolSize: CGSize = .zero

    func update(_ newLines: [Line]) {
        lock.lock()
        let changed = newLines != lines
        lines = newLines
        if changed { overlay = nil }
        lock.unlock()
    }

    /// A képkocka másolata a feliratokkal (vagy nil, ha nincs mit ráírni).
    func apply(to frame: CVPixelBuffer) -> CVPixelBuffer? {
        let size = CGSize(width: CVPixelBufferGetWidth(frame), height: CVPixelBufferGetHeight(frame))
        lock.lock()
        let current = lines
        var image = overlay
        if image == nil || overlaySize != size, !current.isEmpty {
            image = Self.render(current, size: size)
            overlay = image
            overlaySize = size
        }
        lock.unlock()
        guard let image, !current.isEmpty, let output = makeBuffer(size: size) else { return nil }
        let composed = image.composited(over: CIImage(cvPixelBuffer: frame))
        context.render(composed, to: output)
        return output
    }

    private func makeBuffer(size: CGSize) -> CVPixelBuffer? {
        if pool == nil || poolSize != size {
            let attrs: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey: Int(size.width),
                kCVPixelBufferHeightKey: Int(size.height),
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            ]
            var newPool: CVPixelBufferPool?
            CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &newPool)
            pool = newPool
            poolSize = size
        }
        guard let pool else { return nil }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        return buffer
    }

    private static func render(_ lines: [Line], size: CGSize) -> CIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            for line in lines {
                let area = line.area
                if area.zoneFollow, let box = line.box {
                    // Az angol felirat helyén, azt eltakarva.
                    let g = CoverGeometry(box: box, lineHeight: line.lineHeight, lineCount: line.lineCount,
                                          video: CGRect(origin: .zero, size: size), scale: area.zoneFontScale)
                    let fontSize = ZoneText.fit(line.text, design: area.zoneFontDesign, bold: area.zoneBold, base: g.fontBase,
                                                width: g.maxWidth, height: size.height * 0.5)
                    let font = zoneUIFont(area.zoneFontDesign, size: fontSize, bold: area.zoneBold)
                    drawCover(attributed(line.text, font: font, area: area, speakerColor: line.speakerColor), g: g, fontSize: fontSize, area: area)
                    continue
                }
                let z = area.zone.rect
                let zone = CGRect(x: z.minX * size.width, y: z.minY * size.height, width: z.width * size.width, height: z.height * size.height)
                // A feliratzóna hátterének elsötétítése.
                if area.zoneDim > 0 {
                    UIColor.black.withAlphaComponent(CGFloat(area.zoneDim)).setFill()
                    renderer.fill(zone)
                }
                let base = max(4, size.height * 0.04 * CGFloat(area.zoneFontScale))
                let fontSize = ZoneText.fit(line.text, design: area.zoneFontDesign, bold: area.zoneBold, base: base,
                                            width: zone.width * 0.96, height: zone.height)
                let font = zoneUIFont(area.zoneFontDesign, size: fontSize, bold: area.zoneBold)
                let text = attributed(line.text, font: font, area: area, speakerColor: line.speakerColor)
                if area.zoneShowPrevious, !line.previous.isEmpty, line.previous != line.text {
                    let previous = NSMutableAttributedString(attributedString: attributed(line.previous, font: zoneUIFont(area.zoneFontDesign, size: fontSize * 0.8, bold: area.zoneBold), area: area, speakerColor: nil))
                    previous.addAttribute(.foregroundColor, value: UIColor(hexColor(area.color)).withAlphaComponent(0.5), range: NSRange(location: 0, length: previous.length))
                    previous.append(NSAttributedString(string: "\n"))
                    previous.append(text)
                    draw(previous, in: zone, fontSize: fontSize, area: area)
                } else {
                    draw(text, in: zone, fontSize: fontSize, area: area)
                }
            }
        }
        guard let cg = image.cgImage else { return nil }
        // A UIKit felülről, a Core Image alulról mér: a kép tükrözés nélkül jó, mert CGImage-ből készül.
        return CIImage(cgImage: cg)
    }

    private static func attributed(_ text: String, font: UIFont, area: ReadArea, speakerColor: String?) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let color = UIColor(hexColor(area.color))
        let result = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
        let (speaker, _) = TextMatch.splitSpeaker(text)
        if area.zoneSpeakerColor, !speaker.isEmpty, let speakerColor, text.hasPrefix(speaker) {
            result.addAttribute(.foregroundColor, value: UIColor(hexColor(speakerColor)),
                                range: NSRange(location: 0, length: (speaker as NSString).length))
        }
        switch area.zoneEffect {
        case "outline":
            result.addAttributes([.strokeColor: UIColor.black, .strokeWidth: -4.0], range: NSRange(location: 0, length: result.length))
        case "shadow":
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.9)
            shadow.shadowBlurRadius = max(1, font.pointSize * 0.08)
            shadow.shadowOffset = CGSize(width: 0, height: max(1, font.pointSize * 0.05))
            result.addAttribute(.shadow, value: shadow, range: NSRange(location: 0, length: result.length))
        default: break
        }
        return result
    }

    /// A szöveg a zóna közepére, a beállított színű és átlátszóságú dobozzal.
    /// Takarás: legalább akkora, átlátszatlan doboz, mint az angol szöveg, az alja helyben, középre igazítva.
    private static func drawCover(_ text: NSAttributedString, g: CoverGeometry, fontSize: CGFloat, area: ReadArea) {
        let pad = fontSize * 0.3
        let bounds = text.boundingRect(with: CGSize(width: max(1, g.maxWidth - pad * 2), height: .greatestFiniteMagnitude),
                                       options: [.usesLineFragmentOrigin], context: nil).integral
        let width = max(g.cover.width, bounds.width + pad * 2)
        let height = max(g.cover.height, bounds.height + pad * 0.8)
        let box = CGRect(x: g.cover.midX - width / 2, y: g.cover.maxY - height, width: width, height: height)
        UIColor(hexColor(area.zoneBoxColor)).withAlphaComponent(CGFloat(max(area.zoneBoxOpacity, 0.96))).setFill()
        UIBezierPath(roundedRect: box, cornerRadius: 3).fill()
        text.draw(with: CGRect(x: box.midX - bounds.width / 2, y: box.midY - bounds.height / 2, width: bounds.width, height: bounds.height),
                  options: [.usesLineFragmentOrigin], context: nil)
    }

    private static func draw(_ text: NSAttributedString, in zone: CGRect, fontSize: CGFloat, area: ReadArea) {
        let pad = fontSize * 0.3
        let bounds = text.boundingRect(with: CGSize(width: max(1, zone.width - pad * 2), height: .greatestFiniteMagnitude),
                                       options: [.usesLineFragmentOrigin], context: nil).integral
        let box = CGRect(x: zone.midX - (bounds.width + pad * 2) / 2, y: zone.midY - (bounds.height + pad * 0.8) / 2,
                         width: bounds.width + pad * 2, height: bounds.height + pad * 0.8)
        if area.zoneBoxOpacity > 0 {
            UIColor(hexColor(area.zoneBoxColor)).withAlphaComponent(CGFloat(area.zoneBoxOpacity)).setFill()
            UIBezierPath(roundedRect: box, cornerRadius: pad * 0.6).fill()
        }
        text.draw(with: CGRect(x: box.minX + pad, y: box.minY + pad * 0.4, width: bounds.width, height: bounds.height),
                  options: [.usesLineFragmentOrigin], context: nil)
    }
}

/// Kép-a-képben ablak: ha kilépsz az appból, a játék képe a magyar felirattal egy kis lebegő ablakban
/// fut tovább más appok fölött.
final class PictureInPicture: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate, AVPictureInPictureControllerDelegate {
    private var controller: AVPictureInPictureController?
    var onActiveChange: ((Bool) -> Void)?

    init(layer: AVSampleBufferDisplayLayer) {
        super.init()
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: layer, playbackDelegate: self)
        let controller = AVPictureInPictureController(contentSource: source)
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.requiresLinearPlayback = true
        controller.delegate = self
        self.controller = controller
    }

    var isSupported: Bool { controller != nil }

    func start() { controller?.startPictureInPicture() }
    func stop() { controller?.stopPictureInPicture() }

    func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) { onActiveChange?(true) }
    func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) { onActiveChange?(false) }

    // Élő kép: nincs szünet, nincs tekerés.
    func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {}
    func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }
    func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { false }
    func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) { completionHandler() }
}
