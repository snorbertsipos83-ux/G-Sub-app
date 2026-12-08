import SwiftUI

@main
struct GSubApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            HomeView().environmentObject(store)
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showLogin = false
    @State private var manualId = ""
    @State private var showManual = false
    @State private var streaming: SavedConsole?
    @State private var notice: String?

    var body: some View {
        NavigationStack {
            Form {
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
                                    .buttonStyle(.borderedProminent)
                                Button("Felébresztés") { wake(console) }
                                    .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { store.consoles.remove(atOffsets: $0) }
                    NavigationLink("Konzol párosítása") { PairView() }
                }

                Section("Beállítások") {
                    Toggle("Full HD kép (élesebb felirat)", isOn: $store.fullHD)
                }

                Section {
                    Text("G-Sub 0.1 · 1. lépés: kapcsolat és kép. A felirat egyelőre angolul jelenik meg, a magyar fordítás a következő lépés.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("G-Sub")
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
                StreamView(console: console).environmentObject(store)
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
