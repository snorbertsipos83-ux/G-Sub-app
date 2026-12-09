import Foundation
import AVFoundation
import UIKit

/// Egy olvasási terület szövegének állapota.
@MainActor
final class SubtitleChannel: ObservableObject, Identifiable {
    /// A terület beállítása (helye, fajtája, színe).
    @Published var area: ReadArea
    var id: UUID { area.id }
    var kind: ReadArea.Kind { area.kind }
    /// A felismert angol szöveg.
    @Published var english = ""
    /// A kiírt magyar szöveg.
    @Published var hungarian = ""
    @Published var source: SubEntry.Source?
    @Published var translating = false
    @Published var error: String?
    /// Hol van az eredeti angol szöveg a képen (ide kerül a magyar).
    @Published var box: CGRect?
    /// Az előző magyar sor (halványan kiírható).
    @Published var previous = ""
    /// Az eredeti angol felirat sormagassága és sorainak száma (ehhez igazodik a magyar).
    @Published var lineHeight: Double?
    @Published var lineCount = 1
    /// A beszélő nevének színe a játékban (hexában), ha színes.
    @Published var speakerColor: String?
    @Published var rows: [CGRect] = []
    var translationRequest: UUID?
    var clearTask: Task<Void, Never>?

    var lastSeen = ""
    var handled = ""
    var currentEntry: SubEntry?

    init(area: ReadArea) { self.area = area }

    func reset() {
        english = ""; hungarian = ""; source = nil; translating = false; error = nil; box = nil; previous = ""
        rows = []; translationRequest = nil
        lineHeight = nil; lineCount = 1; speakerColor = nil
        clearTask?.cancel(); clearTask = nil
        lastSeen = ""; handled = ""; currentEntry = nil
    }

    var isEmpty: Bool { english.isEmpty && hungarian.isEmpty && error == nil && !translating }
}

/// Egy futó kapcsolat: kép, felirat-felismerés és magyar fordítás.
@MainActor
final class StreamController: ObservableObject {
    enum Phase: Equatable { case idle, connecting, connected, streaming, needsPin, ended }

    @Published var phase: Phase = .idle
    @Published var message: String?
    @Published var knowledgeCount = 0

    /// Az olvasási területek szövegei, a területek sorrendjében.
    @Published private(set) var channels: [SubtitleChannel] = []

    /// Mennyivel maradjon tovább kint a felirat, miután az eredeti eltűnt (másodperc).
    var holdSeconds = 0
    /// Szünetelteti az automatikus követést (pl. beállítás közben).
    var followPaused = false
    /// Jelzi a felületnek, ha az automatikus követés áthelyezett egy területet.
    var onAreaMoved: ((ReadArea) -> Void)?
    /// Magyar hangos felolvasás (ha be van kapcsolva).
    var narrator: Narrator?
    private var nextTrack = Date.distantPast
    private var pendingDetection: [UUID: ScreenRegion] = [:]
    private var nextSnapshot = Date.distantPast

    /// A területek frissítése: a meglévő szövegek megmaradnak, az újak üresen indulnak.
    func setAreas(_ areas: [ReadArea]) {
        let existing = Dictionary(uniqueKeysWithValues: channels.map { ($0.id, $0) })
        channels = areas.map { area in
            if let channel = existing[area.id] {
                if channel.area != area {
                    if channel.area.region != area.region { channel.box = nil; channel.rows = [] }
                    channel.area = area
                }
                if !area.enabled { channel.reset() }
                return channel
            }
            return SubtitleChannel(area: area)
        }
    }

    let displayLayer = AVSampleBufferDisplayLayer()
    // Háttérben futás és kép-a-képben ablak
    private let keepAlive = BackgroundKeepAlive()
    private let burner = SubtitleBurner()
    private var pip: PictureInPicture?
    @Published private(set) var pipActive = false
    var backgroundEnabled = true
    /// A tévés app, ha kapcsolódva van: oda is kimennek a feliratok.
    weak var tv: TVLink?
    var showEnglish = false
    private var sessionID = UUID()
    var tvStyle = SubtitleStyle()
    private var stream: GSStream?
    private var readerTask: Task<Void, Never>?

    // Fordítás
    private var library: GameLibrary?
    private var game: GameInfo?
    private var index: SubtitleIndex?
    private var ai: AISettings?
    private var context: [LinePair] = []
    private var unsaved = 0
    /// Játék közben kiolvasott eredeti sorok (normalizált angol szöveg szerint).
    private var captured: [String: CapturedLine] = [:]
    private var capturedLoaded = false
    private var capturedDirty = 0
    @Published var capturedCount = 0

    /// A legutóbb kiírt sorok (a kézi javításhoz, akkor is, ha a felirat már eltűnt).
    struct HistoryItem: Identifiable, Equatable {
        let id = UUID()
        var en: String
        var hu: String
        var kind: ReadArea.Kind
        var source: SubEntry.Source?
    }
    @Published private(set) var history: [HistoryItem] = []

    /// Kézi javítás: a megadott magyar szöveg kerül a tudásbázisba ehhez az angol sorhoz,
    /// és ha épp kint van a képen, azonnal lecseréli.
    func correct(en text: String, hu newHu: String) {
        let hu = newHu.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !hu.isEmpty else { return }
        let line = TextMatch.splitSpeaker(text).line
        let huLine = TextMatch.splitSpeaker(hu).line
        var entry: SubEntry
        if index == nil { index = SubtitleIndex(entries: []) }
        if let existing = index?.lookup(line, threshold: 0.95) {
            entry = existing
            if entry.originalHu == nil { entry.originalHu = entry.hu }
            entry.hu = huLine
            entry.source = .manual
            entry.checked = true
            entry.seen = true
            index?.update(entry)
        } else {
            entry = SubEntry(en: line, hu: huLine, source: .manual, checked: true, seen: true)
            index?.append(entry)
        }
        knowledgeCount = index?.entries.count ?? 0
        unsaved += 1
        saveKnowledge()
        let key = TextMatch.normalize(line)
        if var c = captured[key] { c.hu = huLine; captured[key] = c; capturedDirty += 1 }
        for i in history.indices where TextMatch.normalize(history[i].en) == key {
            history[i].hu = hu
            history[i].source = .manual
        }
        for channel in channels where !channel.handled.isEmpty && TextMatch.normalize(channel.handled) == key {
            show(entry, for: channel.handled, in: channel)
        }
    }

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
        index = nil
        knowledgeCount = 0
        let session = sessionID
        context = []
        captured = [:]
        capturedLoaded = false
        capturedDirty = 0
        capturedCount = 0
        channels.forEach { $0.reset() }
        if let game {
            Task {
                let lines = await Task.detached { library.loadCaptured(game.id) }.value
                if self.sessionID == session {
                    // Az új sorok (amik a betöltés előtt jöttek) megmaradnak.
                    for line in lines {
                        let key = TextMatch.normalize(line.en)
                        if var current = self.captured[key] {
                            current.count += line.count
                            current.firstSeen = line.firstSeen
                            current.hu = current.hu ?? line.hu
                            self.captured[key] = current
                        } else {
                            self.captured[key] = line
                        }
                    }
                    self.capturedLoaded = true
                    self.capturedCount = self.captured.count
                }
                let entries = await Task.detached { library.loadEntries(game.id) }.value
                let built = await Task.detached { SubtitleIndex(entries: entries) }.value
                if self.sessionID == session {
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
        if backgroundEnabled { startBackgroundSupport(for: stream) }
        startReading()
    }

    private func startBackgroundSupport(for stream: GSStream) {
        keepAlive.start()
        if pip == nil { pip = PictureInPicture(layer: displayLayer) }
        let burner = self.burner
        pip?.onActiveChange = { [weak self, weak stream] active in
            DispatchQueue.main.async {
                self?.pipActive = active
                // A lebegő ablakban a felület nem látszik, ezért ott a feliratot a képre írjuk.
                stream?.frameTransform = active ? { frame in burner.apply(to: frame).map { Unmanaged.passRetained($0) } } : nil
            }
        }
    }

    /// A kép-a-képben ablak kézi indítása.
    func startPictureInPicture() { pip?.start() }
    var pictureInPictureSupported: Bool { pip?.isSupported ?? false }

    func sendPin(_ pin: String) {
        stream?.sendLoginPin(pin)
        phase = .connecting
    }

    func stop() {
        sessionID = UUID()
        burner.update([])
        narrator?.stop()
        readerTask?.cancel()
        readerTask = nil
        if let stream {
            stream.stateHandler = nil
            stream.displayLayer = nil
            DispatchQueue.global(qos: .userInitiated).async { stream.stop() }
        }
        stream = nil
        tv?.clear()
        pip?.stop()
        keepAlive.stop()
        displayLayer.flushAndRemoveImage()
        saveKnowledge()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Az éppen látható szöveg újrafordítása MI-vel (ha rossz a meglévő fordítás).
    func retranslate(_ channel: SubtitleChannel) {
        guard !channel.handled.isEmpty else { return }
        translate(channel.handled, in: channel, force: true)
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

    /// Félmásodpercenként kiolvassa az összes bekapcsolt területet a legutóbbi képkockából.
    private func startReading() {
        readerTask?.cancel()
        readerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard let self, let stream = self.stream,
                      let frame = stream.copyLatestFrame() else { continue }
                let active = self.channels.filter { $0.area.enabled }
                let regions = active.map { ($0.area.region, $0.kind == .dialogue || $0.kind == .objective, $0.area.darkBackgroundOnly ?? false, $0.kind == .dialogue) }
                let track = !self.followPaused && active.contains { $0.area.follow } && Date() >= self.nextTrack
                if track { self.nextTrack = Date().addingTimeInterval(4) }
                let snapshot = Date() >= self.nextSnapshot
                if snapshot { self.nextSnapshot = Date().addingTimeInterval(6) }
                let result = await Task.detached(priority: .userInitiated) {
                    () -> ([SubtitleReader.Reading], [CGRect]?) in
                    let readings = regions.map { SubtitleReader.read(frame, region: $0.0, cluster: $0.1, darkOnly: $0.2, dialogue: $0.3) }
                    let boxes = track ? SubtitleReader.textBoxes(frame, in: RegionDetector.searchArea) : nil
                    if snapshot { FrameSnapshot.save(frame) }
                    return (readings, boxes)
                }.value
                guard !Task.isCancelled else { break }
                for (channel, reading) in zip(active, result.0) where channel.area.enabled {
                    self.process(reading, in: channel)
                }
                if let boxes = result.1 { self.follow(boxes) }
                self.sendToTV()
                if self.pipActive {
                    self.burner.update(self.channels.filter { $0.area.enabled && !$0.hungarian.isEmpty }
                        .map { channel in
                            SubtitleBurner.Line(text: channel.hungarian, color: UIColor(hexColor(channel.area.color)),
                                                covers: self.showEnglish ? [] : channel.area.coverRects(for: channel.rows),
                                                original: channel.area.displayMode(self.tvStyle) == "area" ? channel.area.region.rect : channel.box, custom: channel.area.customPlace(self.tvStyle))
                        })
                }
            }
        }
    }

    /// A kint lévő magyar szövegek átküldése a tévének (csak változáskor megy ki).
    func sendToTV() {
        guard let tv, tv.status == .connected else { return }
        let items = channels.filter { $0.area.enabled && !$0.hungarian.isEmpty }
            .map { TVLink.item(text: $0.hungarian, area: $0.area, box: $0.box, lineHeight: $0.lineHeight, lineCount: $0.lineCount, speakerColor: $0.speakerColor, rows: $0.rows) }
        tv.send(items: items, style: tvStyle)
    }

    /// A legutóbbi képkocka képként (a beállító nézetek élő hátteréhez).
    func latestImage() async -> UIImage? {
        guard let frame = stream?.copyLatestFrame() else { return nil }
        return await Task.detached { FrameSnapshot.image(from: frame, maxWidth: 1280) }.value
    }

    /// Csak akkor dolgozunk egy szövegen, ha két egymást követő képen is ugyanaz (nem félig kiírt).
    /// Egy terület friss olvasásának feldolgozása.
    /// - Ha a szöveg benne van a tudásbázisban, azonnal kiírjuk (nem várunk második képkockára).
    /// - Ha nincs, megvárjuk, hogy két egymást követő képen is ugyanaz legyen (ne félig kiírt mondatot fordítsunk).
    /// - Ha új angol szöveg jelent meg, a régi magyart azonnal levesszük, hogy ne maradjon kint rossz sor.
    private func process(_ reading: SubtitleReader.Reading, in channel: SubtitleChannel) {
        let text = reading.text
        let stable = text == channel.lastSeen
        channel.lastSeen = text
        if channel.rows != reading.rows { channel.rows = reading.rows }
        if text != channel.english { channel.english = text }
        if let box = reading.box {
            if box != channel.box { channel.box = box }
            if let lh = reading.lineHeight, lh != channel.lineHeight { channel.lineHeight = lh }
            if reading.lineCount != channel.lineCount { channel.lineCount = reading.lineCount }
            if !TextMatch.splitSpeaker(text).speaker.isEmpty, reading.speakerColor != channel.speakerColor {
                channel.speakerColor = reading.speakerColor
            }
        }

        guard text != channel.handled else { return }

        if text.isEmpty {
            guard stable else { return }
            channel.handled = ""
            channel.currentEntry = nil
            channel.error = nil
            // A fordítás még egy kicsit kint marad, hogy legyen idő elolvasni.
            let delay = max(0, 0.6 + Double(holdSeconds))
            channel.clearTask?.cancel()
            channel.clearTask = Task { [weak channel] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard !Task.isCancelled, let channel, channel.handled.isEmpty else { return }
                if !channel.hungarian.isEmpty { channel.previous = channel.hungarian }
                channel.hungarian = ""
                channel.source = nil
                channel.box = nil
            }
            return
        }

        channel.clearTask?.cancel()
        if var entry = index?.lookup(text) {
            channel.handled = text
            channel.error = nil
            // Megjelöljük, hogy játék közben előkerült: az MI-javítás ezekkel kezdhet.
            if entry.seen != true {
                entry.seen = true
                index?.update(entry)
                unsaved += 1
                if unsaved >= 15 { saveKnowledge() }
            }
            show(entry, for: text, in: channel)
            capture(text, kind: channel.kind, hu: entry.hu)
            if channel.kind == .dialogue { remember(en: text, hu: entry.hu) }
            return
        }

        // Új, még ismeretlen szöveg: a régi magyar sor ne maradjon kint fölötte.
        if !channel.hungarian.isEmpty {
            channel.previous = channel.hungarian
            channel.hungarian = ""
            channel.source = nil
        }
        guard stable else { return }
        channel.handled = text
        channel.currentEntry = nil
        channel.error = nil
        capture(text, kind: channel.kind)
        translate(text, in: channel, force: false)
    }

    private func show(_ entry: SubEntry, for text: String, in channel: SubtitleChannel) {
        channel.currentEntry = entry
        let speaker = TextMatch.splitSpeaker(text).speaker
        let hu = TextMatch.fillButtons(entry.hu, from: text)
        let line = (!speaker.isEmpty && !hu.hasPrefix(speaker)) ? speaker + hu : hu
        if !channel.hungarian.isEmpty, channel.hungarian != line { channel.previous = channel.hungarian }
        if channel.kind == .dialogue, channel.hungarian != line { narrator?.speak(line) }
        channel.hungarian = line
        channel.source = entry.source
        if history.last?.en != text {
            history.append(HistoryItem(en: text, hu: line, kind: channel.kind, source: entry.source))
            if history.count > 40 { history.removeFirst(history.count - 40) }
        }
    }

    private func translate(_ text: String, in channel: SubtitleChannel, force: Bool) {
        guard let ai, ai.isUsable else { return }
        // Túl rövid, zajos felismerést nem küldünk el.
        guard text.filter(\.isLetter).count >= 6 else { return }
        var gameName = game?.name ?? "ismeretlen játék"
        if let hint = channel.kind.aiHint { gameName += " (\(hint))" }
        let ctx = context
        let targetID = force ? (channel.currentEntry ?? index?.lookup(text))?.id : nil
        let requestID = UUID()
        let session = sessionID
        channel.translationRequest = requestID
        channel.translating = true
        channel.error = nil
        Task {
            do {
                let hu = try await AITranslator.translate(text, game: gameName, context: ctx, settings: ai)
                guard sessionID == session, channel.translationRequest == requestID,
                      channels.contains(where: { $0 === channel }) else { return }
                channel.translating = false
                store(en: text, hu: hu, in: channel, targetID: targetID)
            } catch {
                guard sessionID == session, channel.translationRequest == requestID else { return }
                channel.translating = false
                if channel.handled == text { channel.error = error.localizedDescription }
            }
        }
    }

    private func store(en text: String, hu: String, in channel: SubtitleChannel, targetID: UUID?) {
        var entry: SubEntry
        if let targetID {
            guard let existing = index?.entries.first(where: { $0.id == targetID }) else { return }
            entry = existing
            if entry.originalHu == nil { entry.originalHu = entry.hu }
            entry.hu = TextMatch.splitSpeaker(hu).line
            entry.source = .revised
            index?.update(entry)
        } else {
            entry = SubEntry(en: TextMatch.splitSpeaker(text).line, hu: TextMatch.splitSpeaker(hu).line, source: .ai, seen: true)
            if index == nil { index = SubtitleIndex(entries: []) }
            index?.append(entry)
        }
        knowledgeCount = index?.entries.count ?? 0
        unsaved += 1
        if unsaved >= 15 { saveKnowledge() }
        if channel.kind == .dialogue { remember(en: text, hu: hu) }
        capture(text, kind: channel.kind, hu: entry.hu)
        if channel.handled == text, channel.lastSeen == text { show(entry, for: text, in: channel) }
    }

    /// Automatikus követés: a követésre beállított területet (általában a párbeszédet) odaigazítja,
    /// ahol a felirat valóban megjelenik. A többi bekapcsolt terület szövegét figyelmen kívül hagyja.
    private func follow(_ boxes: [CGRect]) {
        for channel in channels where channel.area.enabled && channel.area.follow {
            let others = channels.filter { $0.id != channel.id && $0.area.enabled }.map { c -> CGRect in
                let r = c.area.region.clamped
                return CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
            }
            // A kép legalja (gombsúgó-sáv: "Select", "Back" stb.) soha nem felirat.
            let candidates = boxes.filter { box in box.midY < 0.93 && !others.contains { $0.contains(CGPoint(x: box.midX, y: box.midY)) } }
            guard var found = RegionDetector.detect(from: candidates).dialogue else { continue }
            // Csak a beállított hely közelében igazít, nem ugrik el máshová (pl. egy menü szövegére).
            let current = channel.area.region
            guard abs((found.y + found.height / 2) - (current.y + current.height / 2)) < 0.15,
                  abs((found.x + found.width / 2) - (current.x + current.width / 2)) < 0.2 else { continue }
            // Ne lógjon bele az alatta lévő területekbe.
            for other in others where other.minY > found.y && other.minY < found.y + found.height
                && other.maxX > found.x && other.minX < found.x + found.width {
                found.height = other.minY - found.y
            }
            defer { pendingDetection[channel.id] = found }
            guard let previous = pendingDetection[channel.id], close(previous, found),
                  !close(channel.area.region, found) else { continue }
            var area = channel.area
            area.region = found
            channel.area = area
            channel.box = nil
            onAreaMoved?(area)
        }
    }

    private func close(_ a: ScreenRegion, _ b: ScreenRegion) -> Bool {
        abs(a.x - b.x) < 0.03 && abs(a.y - b.y) < 0.03 && abs(a.width - b.width) < 0.06 && abs(a.height - b.height) < 0.03
    }

    /// Egyszeri keresés (a beállító nézet „Automatikus” gombjához): néhány képkockát elemez,
    /// és visszaadja a talált feliratsávot. A többi terület szövegét kihagyja.
    func detectRegion(excluding excluded: [ScreenRegion]) async -> ScreenRegion? {
        let others = excluded.map { r -> CGRect in
            let c = r.clamped
            return CGRect(x: c.x, y: c.y, width: c.width, height: c.height)
        }
        var boxes: [CGRect] = []
        for _ in 0..<4 {
            if let frame = stream?.copyLatestFrame() {
                boxes += await Task.detached { SubtitleReader.textBoxes(frame, in: RegionDetector.searchArea) }.value
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
        let candidates = boxes.filter { box in !others.contains { $0.contains(CGPoint(x: box.midX, y: box.midY)) } }
        return RegionDetector.detect(from: candidates).dialogue
    }

    private func remember(en: String, hu: String) {
        if context.last?.en == en { return }
        context.append(LinePair(en: en, hu: hu))
        if context.count > 8 { context.removeFirst(context.count - 8) }
    }

    /// Az eredeti angol sor elmentése a gyűjteménybe (a később lefordítandó nyelvi tudástárhoz).
    private func capture(_ text: String, kind: ReadArea.Kind, hu: String? = nil) {
        guard game != nil, text.filter(\.isLetter).count >= 3 else { return }
        let line = TextMatch.splitSpeaker(text).line
        let key = TextMatch.normalize(line)
        guard !key.isEmpty else { return }
        if var existing = captured[key] {
            if let hu, existing.hu != hu { existing.hu = hu } else if hu == nil {
                existing.count += 1
                existing.lastSeen = Date()
            }
            captured[key] = existing
        } else {
            captured[key] = CapturedLine(en: line, kind: kind, hu: hu.map { TextMatch.splitSpeaker($0).line })
            capturedCount = captured.count
        }
        capturedDirty += 1
        if capturedDirty >= 20 { saveCaptured() }
    }

    private func saveCaptured() {
        guard capturedDirty > 0, capturedLoaded, let library, let game else { return }
        let lines = Array(captured.values)
        capturedDirty = 0
        Task.detached(priority: .utility) {
            library.writeCaptured(lines, for: game.id)
            _ = library.exportCaptured(game.id, name: game.name)
        }
    }

    private func saveKnowledge() {
        saveCaptured()
        guard unsaved > 0, let library, let game, let index else { return }
        let entries = index.entries
        unsaved = 0
        Task { await library.save(entries, for: game.id) }
    }
}
