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
        }
        .navigationTitle("Tudásbázis")
        .alert("Új játék", isPresented: $askName) {
            TextField("A játék neve, pl. GTA VI", text: $newName)
            Button("Hozzáadás") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty {
                    let game = library.addGame(named: name)
                    if store.selectedGameId == nil { store.selectedGameId = game.id }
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

    private var game: GameInfo? { library.games.first { $0.id == gameId } }

    var body: some View {
        List {
            if let game {
                Section {
                    if store.selectedGameId == game.id {
                        Label("Ezt használja játék közben", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    } else {
                        Button("Ezt a játékot használja") { store.selectedGameId = game.id }
                    }
                    LabeledContent("Feliratok", value: "\(game.entryCount)")
                    LabeledContent("MI-vel javítva", value: "\(game.revisedCount)")
                }

                Section {
                    Button {
                        importing = true
                    } label: {
                        Label("Feliratfájl betöltése", systemImage: "square.and.arrow.down")
                    }
                } footer: {
                    Text("Egy fájlt válassz, amiben az angol és a magyar szöveg is benne van (CSV, TSV, JSON, PO), vagy egyszerre két fájlt: egy angolt és egy magyart. Az app az ékezetekből ismeri fel, melyik a magyar.")
                }

                Section {
                    if revising != nil {
                        VStack(alignment: .leading) {
                            ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                            Text("Javítás: \(progress.done) / \(progress.total) sor").font(.caption)
                        }
                        Button("Javítás leállítása", role: .destructive) { revising?.cancel() }
                    } else {
                        Button {
                            confirmRevise = true
                        } label: {
                            Label("Feliratok javítása MI-vel", systemImage: "wand.and.stars")
                        }
                        .disabled(game.entryCount == 0)
                        Button(role: .destructive) {
                            confirmRestore = true
                        } label: {
                            Label("Eredeti fordítások visszaállítása", systemImage: "arrow.uturn.backward")
                        }
                        .disabled(game.revisedCount == 0)
                    }
                } footer: {
                    Text("Az MI átnézi a meglévő fordításokat: kijavítja a félrefordításokat, és természetesebbé teszi a mondatokat. A már átnézett sorokat kihagyja, így bármikor leállíthatod és folytathatod. Az eredeti fordítás megmarad.")
                }

                Section("Keresés a feliratok között") {
                    TextField("Angol vagy magyar szöveg", text: $search)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    ForEach(filtered.prefix(60)) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.en).font(.caption).foregroundStyle(.secondary)
                            Text(entry.hu)
                            if let original = entry.originalHu {
                                Text("Eredeti: \(original)").font(.caption2).foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(game?.name ?? "Játék")
        .onAppear(perform: reload)
        .onDisappear { revising?.cancel() }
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
            Text("\(uncheckedCount) sort küld el részletekben a(z) \(store.aiProvider.title) fordítónak. Ez a kulcsodhoz tartozó keretből fizetődik, nagy fájlnál ez több dollár is lehet.")
        }
        .confirmationDialog("Visszaállítod az eredeti fordításokat?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Visszaállítás", role: .destructive) {
                let count = library.restoreOriginals(for: gameId)
                notice = "\(count) sor visszaállítva."
                reload()
            }
            Button("Mégse", role: .cancel) {}
        }
        .alert("G-Sub", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("Rendben", role: .cancel) {}
        } message: { Text(notice ?? "") }
    }

    private var filtered: [SubEntry] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return Array(preview.prefix(60)) }
        return preview.filter { $0.en.localizedCaseInsensitiveContains(query) || $0.hu.localizedCaseInsensitiveContains(query) }
    }

    private var uncheckedCount: Int { preview.filter { $0.checked != true }.count }

    private func reload() { preview = library.entries(for: gameId) }

    private func load(_ urls: [URL]) {
        do {
            let pairs = try SubtitleImporter.load(urls)
            let result = library.importPairs(pairs, into: gameId)
            notice = "Betöltve: \(pairs.count) sorpár. Új: \(result.added), frissítve: \(result.updated)."
            if store.selectedGameId == nil { store.selectedGameId = gameId }
            reload()
        } catch {
            notice = error.localizedDescription
        }
    }

    private func startRevision() {
        let settings = store.aiSettings
        guard settings.isUsable else {
            notice = "Előbb add meg az API-kulcsot a Fordítás beállításainál."
            return
        }
        let name = game?.name ?? "játék"
        var entries = library.entries(for: gameId)
        let todo = entries.indices.filter { entries[$0].checked != true }
        progress = (0, todo.count)
        revising = Task {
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
                    library.save(entries, for: gameId)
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
            reload()
        }
    }
}
