import Foundation
import AVFoundation
import AVKit
import CoreImage
import UIKit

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
        let color: UIColor
        let covers: [CGRect]
        let original: CGRect?
        let custom: DisplayPlace?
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
        let font = UIFont.systemFont(ofSize: size.height * 0.045, weight: .semibold)
        let maxWidth = size.width * 0.8
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            UIColor.black.setFill()
            for rect in lines.flatMap(\.covers) {
                renderer.fill(CGRect(x: rect.minX * size.width, y: rect.minY * size.height,
                                     width: rect.width * size.width, height: rect.height * size.height))
            }
            var bottom = size.height * 0.95
            for line in lines.reversed() {
                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .center
                let attributed = NSAttributedString(string: line.text, attributes: [
                    .font: font, .foregroundColor: line.color, .paragraphStyle: paragraph,
                ])
                let pad = font.pointSize * 0.35
                let width: CGFloat = min(size.width - 2 * pad, line.custom.map { CGFloat($0.width) * size.width } ?? maxWidth)
                let bounds = attributed.boundingRect(with: CGSize(width: max(1, width), height: .greatestFiniteMagnitude),
                                                     options: [.usesLineFragmentOrigin], context: nil).integral
                let center: CGFloat = line.custom.map { CGFloat($0.x) } ?? line.original.map { $0.midX } ?? 0.5
                let anchor: CGFloat = line.custom.map { CGFloat($0.y + 0.04) * size.height }
                    ?? line.original.map { ($0.maxY + 0.005) * size.height } ?? bottom
                let boxWidth = bounds.width + pad * 2
                let boxHeight = bounds.height + pad * 2
                let left = min(max(0, center * size.width - boxWidth / 2), max(0, size.width - boxWidth))
                let box = CGRect(x: left, y: max(0, min(anchor, size.height) - boxHeight),
                                 width: boxWidth, height: boxHeight)
                UIColor.black.withAlphaComponent(0.8).setFill()
                UIBezierPath(roundedRect: box, cornerRadius: pad).fill()
                attributed.draw(with: CGRect(x: box.minX + pad, y: box.minY + pad,
                                             width: bounds.width, height: bounds.height),
                                options: [.usesLineFragmentOrigin], context: nil)
                if line.original == nil, line.custom == nil { bottom = box.minY - pad }
            }
        }
        guard let cg = image.cgImage else { return nil }
        // A UIKit felülről, a Core Image alulról mér: a kép tükrözés nélkül jó, mert CGImage-ből készül.
        return CIImage(cgImage: cg)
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
