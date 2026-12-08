import Foundation
import AVFoundation
import UIKit

/// Egy futó kapcsolat állapota a felület számára.
@MainActor
final class StreamController: ObservableObject {
    enum Phase: Equatable { case idle, connecting, connected, streaming, needsPin, ended }

    @Published var phase: Phase = .idle
    @Published var message: String?
    @Published var englishText = ""

    let displayLayer = AVSampleBufferDisplayLayer()
    private var stream: GSStream?
    private var readerTask: Task<Void, Never>?

    init() {
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.black.cgColor
    }

    func start(console: SavedConsole, accountId: Data, fullHD: Bool) {
        stop()
        let stream = GSStream(host: console.host, console: console.engineConsole,
                              accountId: accountId, fullHD: fullHD)
        stream.displayLayer = displayLayer
        stream.stateHandler = { [weak self] state, message in
            self?.handle(state: state, message: message)
        }
        self.stream = stream
        phase = .connecting
        message = nil
        var error: NSString?
        if !stream.start(&error) {
            phase = .ended
            message = (error as String?) ?? "A kapcsolat nem indult el."
            self.stream = nil
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        startReading()
    }

    func sendPin(_ pin: String) {
        stream?.sendLoginPin(pin)
        phase = .connecting
    }

    func stop() {
        readerTask?.cancel()
        readerTask = nil
        if let stream {
            stream.stateHandler = nil
            stream.displayLayer = nil
            DispatchQueue.global(qos: .userInitiated).async { stream.stop() }
        }
        stream = nil
        displayLayer.flushAndRemoveImage()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func handle(state: GSStreamState, message: String?) {
        switch state {
        case .connecting: phase = .connecting
        case .connected: phase = .connected
        case .streaming: phase = .streaming
        case .needsLoginPin: phase = .needsPin; self.message = message
        case .ended:
            phase = .ended
            self.message = message
            readerTask?.cancel()
            UIApplication.shared.isIdleTimerDisabled = false
        @unknown default: break
        }
    }

    /// Félmásodpercenként kiolvassa a feliratot a legutóbbi képkockából.
    private func startReading() {
        readerTask?.cancel()
        readerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, let stream = self.stream,
                      let frame = stream.copyLatestFrame() else { continue }
                let text = await Task.detached(priority: .userInitiated) {
                    SubtitleReader.read(frame)
                }.value
                if !Task.isCancelled, text != self.englishText { self.englishText = text }
            }
        }
    }
}
