import SwiftUI

@main
struct GSubApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var library = GameLibrary()
    @StateObject private var tv = TVLink()

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(store).environmentObject(library).environmentObject(tv)
                .preferredColorScheme(.dark)
                .tint(Color(red: 0.72, green: 0.55, blue: 1.0))
                .onAppear {
                    if store.tvEnabled {
                        tv.connect(host: store.tvHost, serviceName: store.tvServiceName.isEmpty ? nil : store.tvServiceName, code: store.tvCode)
                    }
                }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: GameLibrary
    @EnvironmentObject private var tv: TVLink
    @State private var showLogin = false
    @State private var manualId = ""
    @State private var showManual = false
    @State private var streaming: SavedConsole?
    @State private var notice: String?

    var body: some View {
        NavigationStack {
            Form {
 Group {
                Section("PlayStation-fiók") {
                    if store.accountId != nil {
                        Label("Bejelentkezve", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                        Button("Másik fiók", role: .destructive) { store.accountId = nil }
                    } else {
                        Button("Bejelentkezés a PlayStation-fiókba") { showLogin = true }
                        Button("Fiókazonosító beírása kézzel") { showManual = true }
                        Text("Erre csak egyszer van szükség: a konzol párosításához kell a fiókod azonosítója.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Section("Konzolok") {
                    if store.consoles.isEmpty {
                        Text("Még nincs párosított konzol.").foregroundStyle(.secondary)
                    }
                    ForEach(store.consoles) { console in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "playstation.logo")
                                VStack(alignment: .leading) {
                                    Text(console.name).font(.headline)
                                    Text("\(console.ps5 ? "PS5" : "PS4") · \(console.host)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            HStack {
                                Button("Kapcsolódás") { streaming = console }
                                    .glassProminentButton()
                                Button("Felébresztés") { wake(console) }
                                    .glassButton()
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { store.consoles.remove(atOffsets: $0) }
                    NavigationLink("Konzol párosítása") { PairView() }
                }

                Section("Játék és fordítás") {
                    Picker("Játék", selection: $store.selectedGameId) {
                        Text("Nincs kiválasztva").tag(UUID?.none)
                        ForEach(library.games) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    NavigationLink("Tudásbázis (feliratfájlok)") { GamesView() }
                        .onChange(of: store.selectedGameId) { id in
                            if let game = library.games.first(where: { $0.id == id }) { store.applyPresetIfNeeded(for: game) }
                        }
                    NavigationLink {
                        AISettingsView()
                    } label: {
                        HStack {
                            Text("Fordítás (MI)")
                            Spacer()
                            Text(store.aiEnabled ? store.aiProvider.title : "Kikapcsolva").foregroundStyle(.secondary)
                        }
                    }
                }

                Section("Beállítások") {
                    NavigationLink {
                        TVSettingsView()
                    } label: {
                        HStack {
                            Label("Tévé (G-Sub TV)", systemImage: "tv")
                            Spacer()
                            Text(store.tvEnabled ? tv.status.text : "Kikapcsolva").foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    NavigationLink("Felirat megjelenése") { SubtitleStyleView() }
                    Toggle("Full HD kép (élesebb felirat)", isOn: $store.fullHD)
                    Toggle("Futás háttérben (kép a képben)", isOn: $store.backgroundEnabled)
                }

                Section("Névjegy") {
                    NavigationLink("Licenc és nyílt forrású összetevők") { AboutView() }
                }

                Section {
                    Text("G-Sub \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") · Zónapárok: olvasási zóna ↔ feliratzóna.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.listRowBackground(GlassRowBackground())
}
            .navigationTitle("G-Sub")
        .gsubForm()
            .sheet(isPresented: $showLogin) {
                LoginView { store.accountId = $0 }
            }
            .alert("PSN-fiókazonosító", isPresented: $showManual) {
                TextField("pl. AbCdEfGh12E=", text: $manualId)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Mentés") {
                    if !store.setAccountId(base64: manualId) { notice = "Ez nem érvényes fiókazonosító." }
                    manualId = ""
                }
                Button("Mégse", role: .cancel) { manualId = "" }
            } message: {
                Text("A base64 formátumú, 12 karakteres azonosító.")
            }
            .alert("G-Sub", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("Rendben", role: .cancel) {}
            } message: { Text(notice ?? "") }
            .fullScreenCover(item: $streaming) { console in
                StreamView(console: console).environmentObject(store).environmentObject(library).environmentObject(tv)
            }
        }
    }

    private func wake(_ console: SavedConsole) {
        let engineConsole = console.engineConsole
        let host = console.host
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = GSEngine.wakeHost(host, console: engineConsole)
            DispatchQueue.main.async {
                notice = ok ? "Ébresztés elküldve. Várj kb. 20 másodpercet, aztán kapcsolódj."
                            : "Az ébresztést nem sikerült elküldeni."
            }
        }
    }
}

/// Az app gyökere. Indítási kapcsolókkal (-demo, -screen név) egy-egy képernyő közvetlenül is megnyitható:
/// ezt a képernyőképek automatikus elkészítése használja.
struct RootView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: GameLibrary
    private let args = ProcessInfo.processInfo.arguments

    private var screen: String? {
        guard let i = args.firstIndex(of: "-screen"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    var body: some View {
        Group {
            switch screen {
            case "style": NavigationStack { SubtitleStyleView() }
            case "tv": NavigationStack { TVSettingsView() }
            case "games": NavigationStack { GamesView() }
            case "game":
                NavigationStack {
                    if let game = library.games.first { GameDetailView(gameId: game.id) } else { GamesView() }
                }
            case "areas": AreaEditorView(areas: $store.areas, reset: {}, done: {})
            case "ai": NavigationStack { AISettingsView() }
            case "about": NavigationStack { AboutView() }
            default: HomeView()
            }
        }
        .onAppear(perform: setupDemo)
    }

    /// Bemutató adatok a képernyőképekhez (csak -demo kapcsolóval).
    private func setupDemo() {
        guard args.contains("-demo") else { return }
        if store.accountId == nil { store.accountId = Data(repeating: 1, count: 8) }
        if store.consoles.isEmpty {
            store.consoles = [SavedConsole(name: "NorbertPS5-je", host: "192.168.0.47", ps5: true,
                                           registKey: Data(count: 16), morning: Data(count: 16), serverMac: Data(count: 6))]
        }
        if library.games.isEmpty {
            let game = library.addGame(named: "GTA VI")
            store.selectedGameId = game.id
            store.applyPresetIfNeeded(for: game)
        }
    }
}
