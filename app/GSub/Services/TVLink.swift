import Foundation
import Network

/// Kapcsolat a tévén futó G-Sub TV appal a helyi hálózaton.
/// A telefon küldi át a kiírandó magyar szövegeket, a helyükkel és a megjelenítés beállításaival együtt.
@MainActor
final class TVLink: ObservableObject {
    enum Status: Equatable {
        case off, searching, connecting, connected, denied, failed(String)
        var text: String {
            switch self {
            case .off: return "Kikapcsolva"
            case .searching: return "Tévé keresése…"
            case .connecting: return "Kapcsolódás…"
            case .connected: return "Kapcsolódva"
            case .denied: return "Hibás párosító kód"
            case .failed(let why): return "Nincs kapcsolat: \(why)"
            }
        }
    }

    struct Found: Identifiable, Hashable {
        let name: String
        let endpoint: NWEndpoint
        var id: String { name }
    }

    @Published private(set) var status: Status = .off
    @Published private(set) var found: [Found] = []

    private var connection: NWConnection?
    private var browser: NWBrowser?
    private var target: NWEndpoint?
    private var code = ""
    private var lastSent: Data?
    private var retryTask: Task<Void, Never>?
    private var buffer = Data()

    static let port: UInt16 = 8765

    /// A tévék keresése a hálózaton (a G-Sub TV hirdeti magát).
    func startBrowsing() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: "_gsub._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let list = results.compactMap { result -> Found? in
                if case let .service(name, _, _, _) = result.endpoint { return Found(name: name, endpoint: result.endpoint) }
                return nil
            }
            Task { @MainActor in self?.found = list.sorted { $0.name < $1.name } }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stopBrowsing() {
        browser?.cancel()
        browser = nil
    }

    /// Kapcsolódás a megadott tévéhez (felfedezett név vagy IP-cím) a párosító kóddal.
    func connect(host: String, serviceName: String?, code: String) {
        self.code = code.trimmingCharacters(in: .whitespaces)
        if let serviceName, let match = found.first(where: { $0.name == serviceName }) {
            target = match.endpoint
        } else if !host.isEmpty, let port = NWEndpoint.Port(rawValue: Self.port) {
            target = .hostPort(host: NWEndpoint.Host(host), port: port)
        } else {
            target = nil
            status = .searching
            startBrowsing()
            return
        }
        open()
    }

    func disconnect() {
        retryTask?.cancel()
        retryTask = nil
        connection?.cancel()
        connection = nil
        target = nil
        lastSent = nil
        status = .off
    }

    private func open() {
        guard let target else { return }
        connection?.cancel()
        buffer = Data()
        lastSent = nil
        status = .connecting
        let params = NWParameters.tcp
        params.includePeerToPeer = false
        let connection = NWConnection(to: target, using: params)
        connection.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in self?.handle(state, of: connection) }
        }
        connection.start(queue: .main)
        self.connection = connection
    }

    private func handle(_ state: NWConnection.State, of conn: NWConnection) {
        guard conn === connection else { return }
        switch state {
        case .ready:
            sendRaw(["type": "hello", "code": code])
            receive(on: conn)
        case .failed(let error):
            status = .failed(error.localizedDescription)
            scheduleRetry()
        case .waiting(let error):
            status = .failed(error.localizedDescription)
            scheduleRetry()
        case .cancelled:
            break
        default:
            break
        }
    }

    private func receive(on conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, complete, error in
            Task { @MainActor in
                guard let self, conn === self.connection else { return }
                if let data { self.buffer.append(data) }
                while let newline = self.buffer.firstIndex(of: 10) {
                    let line = self.buffer[..<newline]
                    self.buffer.removeSubrange(...newline)
                    if let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                        switch json["type"] as? String {
                        case "ok": self.status = .connected; self.lastSent = nil
                        case "denied": self.status = .denied; self.connection?.cancel(); self.connection = nil; return
                        default: break
                        }
                    }
                }
                if complete || error != nil {
                    if self.status != .denied { self.status = .failed("a tévé bontotta a kapcsolatot"); self.scheduleRetry() }
                    return
                }
                self.receive(on: conn)
            }
        }
    }

    private func scheduleRetry() {
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self, self.target != nil, self.status != .connected else { return }
            self.open()
        }
    }

    // MARK: - Küldés

    /// A kiírandó szövegek elküldése (csak ha változott).
    func send(items: [[String: Any]], style: SubtitleStyle) {
        guard status == .connected else { return }
        let message: [String: Any] = [
            "type": "state",
            "style": [
                "fontScale": style.fontScale,
                "backgroundOpacity": style.backgroundOpacity,
                "bold": style.bold,
                "box": style.box.rawValue,
                "placement": style.placement.rawValue,
                "verticalPosition": style.verticalPosition,
                "width": style.width,
                "horizontalPosition": style.horizontalPosition,
                "matchOriginal": style.matchOriginal,
                "boxWidthAdjust": style.boxWidthAdjust, "boxHeightAdjust": style.boxHeightAdjust,
                "boxOffsetX": style.boxOffsetX, "boxOffsetY": style.boxOffsetY,
                "paddingScale": style.paddingScale, "cornerRadius": style.cornerRadius, "lineSpacing": style.lineSpacing,
            ],
            "items": items,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: message, options: [.sortedKeys]),
              data != lastSent else { return }
        lastSent = data
        connection?.send(content: data + Data([10]), completion: .contentProcessed { _ in })
    }

    func clear() {
        lastSent = nil
        sendRaw(["type": "clear"])
    }

    /// Meddig látszik még a próbafelirat (közben a beállítások változása azonnal frissíti).
    @Published private(set) var testRunning = false
    private var testTask: Task<Void, Never>?

    /// Próbafelirat a tévén egy percre.
    func sendTest(style: SubtitleStyle, areas: [ReadArea]) {
        showTest(style: style, areas: areas)
        testRunning = true
        testTask?.cancel()
        testTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard !Task.isCancelled else { return }
            self?.stopTest()
        }
    }

    /// Ha fut a próba, a módosított beállításokkal azonnal újrarajzolja.
    func refreshTest(style: SubtitleStyle, areas: [ReadArea]) {
        if testRunning { showTest(style: style, areas: areas) }
    }

    func stopTest() {
        testTask?.cancel()
        testRunning = false
        clear()
    }

    private func showTest(style: SubtitleStyle, areas: [ReadArea]) {
        var items: [[String: Any]] = []
        for area in areas where area.enabled {
            let sample: String
            switch area.kind {
            case .dialogue: sample = "Lucia: Na, gyere már, nincs egész napunk!"
            case .objective: sample = "Menj az őrrel az ajtóhoz."
            case .info: sample = "Nyomd meg a gombot a futáshoz."
            case .message: sample = "Jason: Hol vagy már?"
            case .other: sample = "Vice City"
            }
            items.append(Self.item(text: sample, area: area, box: nil))
        }
        send(items: items, style: style)
    }

    static func item(text: String, area: ReadArea, box: CGRect?, lineHeight: Double? = nil, lineCount: Int = 1, speakerColor: String? = nil, rows: [CGRect] = []) -> [String: Any] {
        var item: [String: Any] = [
            "text": text, "kind": area.kind.rawValue, "color": area.color, "fs": area.fontScale ?? 1,
            "ax": area.region.clamped.x, "ay": area.region.clamped.y,
            "aw": area.region.clamped.width, "ah": area.region.clamped.height,
        ]
        if let box {
            item["bx"] = Double(box.minX); item["by"] = Double(box.minY)
            item["bw"] = Double(box.width); item["bh"] = Double(box.height)
            if let lineHeight { item["lh"] = lineHeight; item["ln"] = lineCount }
        }
        if let speakerColor { item["sc"] = speakerColor }
        // Az angol szöveg takarandó részei (soronként, vagy az egész terület).
        let covers = area.coverRects(for: rows)
        if !covers.isEmpty { item["covers"] = covers.map { [Double($0.minX), Double($0.minY), Double($0.width), Double($0.height)] } }
        // A terület saját megjelenítési helye (ha van).
        if area.display == "custom", let p = area.place { item["px"] = p.x; item["py"] = p.y; item["pw"] = p.width }
        if area.display == "area" { item["inArea"] = true }
        if area.display == "original" { item["atOriginal"] = true }
        return item
    }

    private func sendRaw(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        connection?.send(content: data + Data([10]), completion: .contentProcessed { _ in })
    }
}
