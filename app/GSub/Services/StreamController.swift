import Foundation
import AVFoundation
import UIKit

/// Egy futó kapcsolat: kép, felirat-felismerés és magyar fordítás.
@MainActor
final class StreamController: ObservableObject {
    enum Phase: Equatable { case idle, connecting, connected, streaming, needsPin, ended }

    @Published var phase: Phase = .idle
    @Published var message: String?
    /// A felismert angol felirat.
    @Published var englishText = ""
    /// A kiírt magyar felirat.
    @Published var hungarianText = ""
    /// Honnan jött a magyar felirat (tudásbázis vagy MI).
    @Published var hungarianSource: SubEntry.Source?
    @Published var translating = false
    @Published var aiError: String?
    @Published var knowledgeCount = 0

    let displayLayer = AVSampleBufferDisplayLayer()
    private var stream: GSStream?
    private var readerTask: Task<Void, Never>?

    // Fordítás
    private var library: GameLibrary?
    private var game: GameInfo?
    private var index: SubtitleIndex?
    private var ai: AISettings?
    private var context: [LinePair] = []
    private var lastSeen = ""
    private var handled = ""
    private var currentEntry: SubEntry?
    private var unsaved = 0

    init() {
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = UIColor.black.cgColor
    }

    func start(console: SavedConsole, accountId: Data, fullHD: Bool,
               game: GameInfo?, library: GameLibrary, ai: AISettings?) {
        stop()
        self.library = library
        self.game = game
        self.ai = ai
        context = []
        lastSeen = ""
        handled = ""
        englishText = ""
        hungarianText = ""
        aiError = nil
        if let game {
            Task {
                let entries = await Task.detached { library.loadEntries(game.id) }.value
                let built = await Task.detached { SubtitleIndex(entries: entries) }.value
                if self.game?.id == game.id {
                    self.index = built
                    self.knowledgeCount = built.entries.count
                }
            }
        }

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
        saveKnowledge()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Az éppen látható felirat újrafordítása MI-vel (ha rossz a meglévő fordítás).
    func retranslateCurrent() {
        guard !handled.isEmpty else { return }
        translate(handled, force: true)
    }

    var canUseAI: Bool { ai?.isUsable ?? false }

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
            saveKnowledge()
            UIApplication.shared.isIdleTimerDisabled = false
        @unknown default: break
        }
    }

    /// Félmásodpercenként kiolvassa a feliratot a legutóbbi képkockából.
    private func startReading() {
        readerTask?.cancel()
        readerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 450_000_000)
                guard let self, let stream = self.stream,
                      let frame = stream.copyLatestFrame() else { continue }
                let text = await Task.detached(priority: .userInitiated) {
                    SubtitleReader.read(frame)
                }.value
                guard !Task.isCancelled else { break }
                self.process(text)
            }
        }
    }

    /// Csak akkor dolgozunk egy feliraton, ha két egymást követő képen is ugyanaz (nem félig kiírt szöveg).
    private func process(_ text: String) {
        if text != englishText { englishText = text }
        guard text == lastSeen else { lastSeen = text; return }
        guard text != handled else { return }
        handled = text
        currentEntry = nil
        if text.isEmpty {
            hungarianText = ""
            hungarianSource = nil
            return
        }
        if let entry = index?.lookup(text) {
            show(entry: entry, for: text)
            remember(en: text, hu: entry.hu)
        } else {
            hungarianText = ""
            hungarianSource = nil
            translate(text, force: false)
        }
    }

    private func show(entry: SubEntry, for text: String) {
        currentEntry = entry
        let speaker = TextMatch.splitSpeaker(text).speaker
        let hu = entry.hu
        hungarianText = (!speaker.isEmpty && !hu.hasPrefix(speaker)) ? speaker + hu : hu
        hungarianSource = entry.source
    }

    private func translate(_ text: String, force: Bool) {
        guard let ai, ai.isUsable else { return }
        // Túl rövid, zajos felismerést nem küldünk el.
        let letters = text.filter(\.isLetter).count
        guard letters >= 6 else { return }
        let gameName = game?.name ?? "ismeretlen játék"
        let ctx = context
        translating = true
        aiError = nil
        Task {
            do {
                let hu = try await AITranslator.translate(text, game: gameName, context: ctx, settings: ai)
                translating = false
                store(en: text, hu: hu, force: force)
            } catch {
                translating = false
                aiError = error.localizedDescription
            }
        }
    }

    private func store(en text: String, hu: String, force: Bool) {
        var entry: SubEntry
        if force, let existing = currentEntry ?? index?.lookup(text) {
            entry = existing
            if entry.originalHu == nil { entry.originalHu = entry.hu }
            entry.hu = hu
            entry.source = .revised
            index?.update(entry)
        } else {
            let line = TextMatch.splitSpeaker(text).line
            entry = SubEntry(en: line, hu: TextMatch.splitSpeaker(hu).line, source: .ai)
            if index == nil { index = SubtitleIndex(entries: []) }
            index?.append(entry)
        }
        knowledgeCount = index?.entries.count ?? 0
        unsaved += 1
        if unsaved >= 15 { saveKnowledge() }
        remember(en: text, hu: hu)
        if handled == text { show(entry: entry, for: text) }
    }

    private func remember(en: String, hu: String) {
        if context.last?.en == en { return }
        context.append(LinePair(en: en, hu: hu))
        if context.count > 8 { context.removeFirst(context.count - 8) }
    }

    private func saveKnowledge() {
        guard unsaved > 0, let library, let game, let index else { return }
        library.save(index.entries, for: game.id)
        unsaved = 0
    }
}
