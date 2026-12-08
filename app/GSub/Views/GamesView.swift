import SwiftUI
import UniformTypeIdentifiers

/// A tudásbázis: játékok és feliratfájljaik.
struct GamesView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: GameLibrary
    @State private var newName = ""
    @State private var askName = false

    var body: some View {
        List {
 Group {
            Section {
                ForEach(library.games) { game in
                    NavigationLink {
                        GameDetailView(gameId: game.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(game.name).font(.headline)
                                Text("\(game.entryCount) felirat" + (game.revisedCount > 0 ? " · \(game.revisedCount) javítva" : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.selectedGameId == game.id {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    for game in offsets.map({ library.games[$0] }) {
                        if store.selectedGameId == game.id { store.selectedGameId = nil }
                        library.deleteGame(game)
                    }
                }
                Button {
                    askName = true
                } label: {
                    Label("Új játék", systemImage: "plus")
                }
            } footer: {
                Text("Játékonként tárolja a kész feliratfájlokat és az MI által lefordított sorokat. Ami benne van, azt az app azonnal, internet és költség nélkül írja ki.")
            }
        }.listRowBackground(GlassRowBackground())
}
        .navigationTitle("Tudásbázis")
        .gsubForm()
        .alert("Új játék", isPresented: $askName) {
            TextField("A játék neve, pl. GTA VI", text: $newName)
            Button("Hozzáadás") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty {
                    let game = library.addGame(named: name)
                    if store.selectedGameId == nil { store.selectedGameId = game.id }
                    store.applyPresetIfNeeded(for: game)
                }
                newName = ""
            }
            Button("Mégse", role: .cancel) { newName = "" }
        }
    }
}

/// Egy játék feliratai: betöltés, MI-javítás, visszaállítás.
struct GameDetailView: View {
    let gameId: UUID
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: GameLibrary
    @State private var importing = false
    @State private var notice: String?
    @State private var search = ""
    @State private var preview: [SubEntry] = []
    @State private var revising: Task<Void, Never>?
    @State private var progress: (done: Int, total: Int) = (0, 0)
    @State private var confirmRevise = false
    @State private var confirmRestore = false
    @State private var working: String?
    @State private var seenOnly = true
    @State private var stats = (total: 0, unchecked: 0, seenUnchecked: 0)
    @State private var results: [SubEntry] = []
    @State private var capturedStats = (total: 0, missing: 0)
    @State private var exportURL: URL?
    @State private var filling: Task<Void, Never>?
    @State private var fillProgress = (done: 0, total: 0)
    @State private var pendingDelete: DeleteKind?

    enum DeleteKind: String, Identifiable {
        case file, ai, all, captured
        var id: String { rawValue }
        var title: String {
            switch self {
            case .file: return "Betöltött feliratfájl sorainak törlése"
            case .ai: return "MI által fordított sorok törlése"
            case .all: return "Minden felirat törlése ennél a játéknál"
            case .captured: return "Gyűjtött sorok törlése"
            }
        }
    }

    private var game: GameInfo? { library.games.first { $0.id == gameId } }

    var body: some View {
        List {
 Group {
            if let game {
                Section {
                    if store.selectedGameId == game.id {
                        Label("Ezt használja játék közben", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Ezt a játékot használja") {
                            store.selectedGameId = game.id
                            store.applyPresetIfNeeded(for: game)
                        }
                    }
                    LabeledContent("Feliratok", value: "\(game.entryCount)")
                    LabeledContent("MI-vel javítva", value: "\(game.revisedCount)")
                }

                Section {
                    if let working {
                        HStack { ProgressView(); Text(working).font(.callout) }
                    } else {
                        Button {
                            importing = true
                        } label: {
                            Label("Feliratfájl betöltése", systemImage: "square.and.arrow.down")
                        }
                    }
                } footer: {
                    Text("Egy fájlt válassz, amiben az angol és a magyar szöveg is benne van (CSV, TSV, JSON, PO), vagy egyszerre két fájlt: egy angolt és egy magyart (például ORIGINAL.txt és TRANSLATED.txt, soronként egymásnak megfelelve). Nagy fájlnál a betöltés fél-egy percig is eltarthat.")
                }

                Section {
                    if revising != nil {
                        VStack(alignment: .leading) {
                            ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                            Text("Javítás: \(progress.done) / \(progress.total) sor").font(.caption)
                        }
                        Button("Javítás leállítása", role: .destructive) { revising?.cancel() }
                    } else {
                        Picker("Mit javítson", selection: $seenOnly) {
                            Text("Játékban előkerült (\(stats.seenUnchecked))").tag(true)
                            Text("Összes (\(stats.unchecked))").tag(false)
                        }
                        Button {
                            confirmRevise = true
                        } label: {
                            Label("Feliratok javítása MI-vel", systemImage: "wand.and.stars")
                        }
                        .disabled((seenOnly ? stats.seenUnchecked : stats.unchecked) == 0 || working != nil)
                        Button(role: .destructive) {
                            confirmRestore = true
                        } label: {
                            Label("Eredeti fordítások visszaállítása", systemImage: "arrow.uturn.backward")
                        }
                        .disabled(game.revisedCount == 0)
                    }
                } footer: {
                    Text("Az MI átnézi a meglévő fordításokat: kijavítja a félrefordításokat, és természetesebbé teszi a mondatokat. A már átnézett sorokat kihagyja, így bármikor leállíthatod és folytathatod. Az eredeti fordítás megmarad. Nagy fájlnál érdemes csak a játékban már előkerült sorokat javíttatni, az olcsó és gyors; az összes sor javítása sok pénzbe kerülhet.")
                }

                Section {
                    LabeledContent("Összegyűjtött sorok", value: "\(capturedStats.total)")
                    LabeledContent("Ebből fordítás nélkül", value: "\(capturedStats.missing)")
                    if filling != nil {
                        VStack(alignment: .leading) {
                            ProgressView(value: Double(fillProgress.done), total: Double(max(fillProgress.total, 1)))
                            Text("Fordítás: \(fillProgress.done) / \(fillProgress.total) sor").font(.caption)
                        }
                        Button("Leállítás", role: .destructive) { filling?.cancel() }
                    } else {
                        Button {
                            fillMissing()
                        } label: {
                            Label("Hiányzó fordítások pótlása MI-vel", systemImage: "text.badge.plus")
                        }
                        .disabled(capturedStats.missing == 0 || working != nil)
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Gyűjtött sorok mentése / megosztása (CSV)", systemImage: "square.and.arrow.up")
                        }
                    }
                } header: {
                    Text("Játék közben gyűjtött sorok")
                } footer: {
                    Text("Játék közben az app minden kiolvasott eredeti angol sort elment ehhez a játékhoz, azokat is, amikhez még nincs fordítás. Ezekből bővül a játék nyelvi tudástára. A fájl a telefon Fájlok appjában is megtalálható: Saját iPhone › G-Sub. Táblázatkezelőben szerkeszthető, és a „Feliratfájl betöltése” gombbal visszatölthető.")
                }

                Section {
                    ForEach([DeleteKind.file, .ai, .all, .captured]) { kind in
                        Button(kind.title, role: .destructive) { pendingDelete = kind }
                            .disabled(working != nil || revising != nil || filling != nil)
                    }
                } header: {
                    Text("Törlés")
                } footer: {
                    Text("A feliratfájl törlése után újra betöltheted ugyanazt vagy egy javított változatot. Egy-egy sort a lenti keresőben balra húzással törölhetsz, rákoppintva pedig kézzel javíthatod.")
                }

                Section("Keresés a feliratok között") {
                    TextField("Angol vagy magyar szöveg, majd Enter", text: $search)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit(runSearch)
                    ForEach(results) { entry in
                        NavigationLink {
                            TranslationEditor(english: entry.en, current: entry.hu) { hu in
                                Task {
                                    await library.updateEntry(in: gameId, entryId: entry.id, hu: hu)
                                    await reload()
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.en).font(.caption).foregroundStyle(.secondary)
                                Text(entry.hu)
                                if entry.source == .manual {
                                    Label("Kézzel javítva", systemImage: "pencil").font(.caption2).foregroundStyle(.green)
                                }
                                if let original = entry.originalHu {
                                    Text("Eredeti: \(original)").font(.caption2).foregroundStyle(.orange)
                                }
                            }
                        }
                        .swipeActions {
                            Button("Törlés", role: .destructive) { deleteOne(entry) }
                        }
                    }
                }
            }
        }.listRowBackground(GlassRowBackground())
}
        .confirmationDialog(pendingDelete?.title ?? "", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { kind in
            Button("Törlés", role: .destructive) { delete(kind) }
            Button("Mégse", role: .cancel) {}
        } message: { _ in
            Text("Ez nem vonható vissza.")
        }
        .navigationTitle(game?.name ?? "Játék")
        .gsubForm()
        .task { await reload() }
        .onDisappear { revising?.cancel(); filling?.cancel() }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.data, .text, .json, .commaSeparatedText, .tabSeparatedText, .plainText],
                      allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): load(urls)
            case .failure(let error): notice = error.localizedDescription
            }
        }
        .confirmationDialog("Feliratok javítása MI-vel", isPresented: $confirmRevise, titleVisibility: .visible) {
            Button("Javítás indítása") { startRevision() }
            Button("Mégse", role: .cancel) {}
        } message: {
            Text("\(seenOnly ? stats.seenUnchecked : stats.unchecked) sort küld el részletekben a(z) \(store.aiProvider.title) fordítónak. Ez a kulcsodhoz tartozó keretből fizetődik\((seenOnly ? stats.seenUnchecked : stats.unchecked) > 20000 ? ", és ennyi sornál ez nagyon sok pénz lehet" : "").")
        }
        .confirmationDialog("Visszaállítod az eredeti fordításokat?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Visszaállítás", role: .destructive) {
                Task {
                    working = "Visszaállítás…"
                    let count = await library.restoreOriginals(for: gameId)
                    working = nil
                    notice = "\(count) sor visszaállítva."
                    await reload()
                }
            }
            Button("Mégse", role: .cancel) {}
        }
        .alert("G-Sub", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("Rendben", role: .cancel) {}
        } message: { Text(notice ?? "") }
    }

    private func reload() async {
        let all = await library.entries(for: gameId)
        let counts = await Task.detached { () -> (Int, Int, Int) in
            var unchecked = 0, seen = 0
            for e in all where e.checked != true {
                unchecked += 1
                if e.seen == true { seen += 1 }
            }
            return (all.count, unchecked, seen)
        }.value
        stats = (counts.0, counts.1, counts.2)
        let gid = gameId, name = game?.name ?? "jatek"
        let info = await Task.detached { () -> (Int, Int, URL?) in
            let lines = library.loadCaptured(gid)
            return (lines.count, lines.filter { ($0.hu ?? "").isEmpty }.count, library.exportCaptured(gid, name: name))
        }.value
        capturedStats = (info.0, info.1)
        exportURL = info.2
        preview = all
        if search.isEmpty { results = Array(all.prefix(40)) } else { runSearch() }
    }

    private func runSearch() {
        let query = search.trimmingCharacters(in: .whitespaces)
        let all = preview
        Task {
            results = await Task.detached { () -> [SubEntry] in
                guard !query.isEmpty else { return Array(all.prefix(40)) }
                var found: [SubEntry] = []
                for e in all where e.en.localizedCaseInsensitiveContains(query) || e.hu.localizedCaseInsensitiveContains(query) {
                    found.append(e)
                    if found.count >= 60 { break }
                }
                return found
            }.value
        }
    }

    private func load(_ urls: [URL]) {
        working = "Fájl beolvasása…"
        Task {
            do {
                let pairs = try await Task.detached(priority: .userInitiated) { try SubtitleImporter.load(urls) }.value
                working = "\(pairs.count) sorpár mentése a tudásbázisba…"
                let result = await library.importPairs(pairs, into: gameId)
                working = nil
                notice = "Betöltve: \(pairs.count) sorpár. Új: \(result.added), frissítve: \(result.updated)."
                if store.selectedGameId == nil { store.selectedGameId = gameId }
                await reload()
            } catch {
                working = nil
                notice = error.localizedDescription
            }
        }
    }

    private func delete(_ kind: DeleteKind) {
        let gid = gameId
        working = "Törlés…"
        Task {
            switch kind {
            case .file:
                let n = await library.removeEntries(from: gid) { $0.source == .file || $0.source == .revised }
                notice = "\(n) sor törölve."
            case .ai:
                let n = await library.removeEntries(from: gid) { $0.source == .ai }
                notice = "\(n) sor törölve."
            case .all:
                let n = await library.removeEntries(from: gid) { _ in true }
                notice = "\(n) sor törölve."
            case .captured:
                await library.clearCaptured(gid)
                notice = "A gyűjtött sorok törölve."
            }
            working = nil
            await reload()
        }
    }

    private func deleteOne(_ entry: SubEntry) {
        let target = entry.id
        results.removeAll { $0.id == target }
        Task {
            _ = await library.removeEntries(from: gameId) { $0.id == target }
            await reload()
        }
    }

    /// A gyűjtött, de még fordítás nélküli sorok lefordítása MI-vel, részletekben; az eredmény a tudásbázisba kerül.
    private func fillMissing() {
        let settings = store.aiSettings
        guard settings.isUsable else {
            notice = "Előbb add meg az API-kulcsot a Fordítás beállításainál."
            return
        }
        let gid = gameId, name = game?.name ?? "játék"
        filling = Task {
            var lines = await Task.detached { library.loadCaptured(gid) }.value
            lines.sort { $0.firstSeen < $1.firstSeen }
            let todo = lines.indices.filter { (lines[$0].hu ?? "").isEmpty }
            fillProgress = (0, todo.count)
            var newPairs: [LinePair] = []
            var failures = 0
            for chunk in stride(from: 0, to: todo.count, by: 30).map({ Array(todo[$0..<min($0 + 30, todo.count)]) }) {
                if Task.isCancelled { break }
                do {
                    let hu = try await AITranslator.translateBatch(chunk.map { lines[$0].en }, game: name, settings: settings)
                    for (offset, index) in chunk.enumerated() {
                        guard let text = hu[offset] else { continue }
                        lines[index].hu = text
                        newPairs.append(LinePair(en: lines[index].en, hu: text))
                    }
                    let snapshot = lines
                    await Task.detached { library.writeCaptured(snapshot, for: gid) }.value
                    fillProgress.done += chunk.count
                    failures = 0
                } catch {
                    failures += 1
                    if failures >= 3 { notice = "A fordítás megállt: \(error.localizedDescription)"; break }
                }
            }
            if !newPairs.isEmpty { _ = await library.importAIPairs(newPairs, into: gid) }
            if notice == nil { notice = "\(newPairs.count) új fordítás került a tudásbázisba." }
            filling = nil
            await reload()
        }
    }

    private func startRevision() {
        let settings = store.aiSettings
        guard settings.isUsable else {
            notice = "Előbb add meg az API-kulcsot a Fordítás beállításainál."
            return
        }
        let name = game?.name ?? "játék"
        let onlySeen = seenOnly
        revising = Task {
            var entries = await library.entries(for: gameId)
            let todo = entries.indices.filter { entries[$0].checked != true && (!onlySeen || entries[$0].seen == true) }
            progress = (0, todo.count)
            var failures = 0
            for chunk in stride(from: 0, to: todo.count, by: 40).map({ Array(todo[$0..<min($0 + 40, todo.count)]) }) {
                if Task.isCancelled { break }
                let pairs = chunk.map { LinePair(en: entries[$0].en, hu: entries[$0].hu) }
                do {
                    let revised = try await AITranslator.revise(pairs, game: name, settings: settings)
                    for (offset, index) in chunk.enumerated() {
                        let new = revised[offset]
                        if new != entries[index].hu {
                            if entries[index].originalHu == nil { entries[index].originalHu = entries[index].hu }
                            entries[index].hu = new
                            entries[index].source = .revised
                        }
                        entries[index].checked = true
                    }
                    await library.save(entries, for: gameId)
                    progress.done += chunk.count
                    failures = 0
                } catch {
                    failures += 1
                    if failures >= 3 || error is CancellationError {
                        notice = "A javítás megállt: \(error.localizedDescription)"
                        break
                    }
                }
            }
            if !Task.isCancelled, notice == nil { notice = "A javítás kész: \(progress.done) sor átnézve." }
            revising = nil
            await reload()
        }
    }
}
