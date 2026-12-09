import SwiftUI
import Network

/// Új konzol párosítása a konzolon kiírt 8 jegyű kóddal.
struct PairView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    // A beírt IP-cím és kód megmarad akkor is, ha az app közben bezárul (pl. az engedélykérő ablak miatt).
    @AppStorage("pairHost") private var host = ""
    @AppStorage("pairPS5") private var ps5 = true
    @AppStorage("pairPin") private var pin = ""
    @State private var networkProbe: NWBrowser?
    @State private var registration: GSRegistration?
    @State private var error: String?

    private var canPair: Bool {
        isIPv4(host) && pin.count == 8 && pin.allSatisfy(\.isNumber) && store.accountId != nil && registration == nil
    }

    var body: some View {
        Form {
 Group {
            Section {
                Text(ps5
                     ? "A PS5-ön: Beállítások › Rendszer › Távoli lejátszás › Eszköz összekapcsolása. A képernyőn megjelenik egy 8 jegyű kód."
                     : "A PS4-en: Beállítások › Távoli lejátszás kapcsolati beállításai › Eszköz hozzáadása.")
                    .font(.callout)
                Text("A konzol IP-címét itt találod: Beállítások › Hálózat › Kapcsolat állapota.")
                    .font(.callout).foregroundStyle(.secondary)
                Text("Ha az iPhone megkérdezi, hogy a G-Sub kereshet-e eszközöket a helyi hálózaton, nyomd meg az Engedélyezés gombot, különben a párosítás nem működik.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Konzol") {
                Picker("Típus", selection: $ps5) {
                    Text("PS5").tag(true)
                    Text("PS4").tag(false)
                }
                .pickerStyle(.segmented)
                TextField("IP-cím, pl. 192.168.1.50", text: $host)
                    .keyboardType(.numbersAndPunctuation)
                    .onChange(of: host) { value in
                        // Magyar billentyűzeten a tizedesjel vessző: azt pontra cseréljük.
                        let fixed = value.replacingOccurrences(of: ",", with: ".")
                            .filter { $0.isNumber || $0 == "." }
                        if fixed != value { host = fixed }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("8 jegyű kód", text: $pin)
                    .keyboardType(.numberPad)
            }
            Section {
                Button {
                    pair()
                } label: {
                    HStack {
                        Text(registration == nil ? "Párosítás" : "Párosítás folyamatban…")
                        if registration != nil { Spacer(); ProgressView() }
                    }
                }
                .disabled(!canPair)
                if store.accountId == nil {
                    Text("Előbb jelentkezz be a PlayStation-fiókodba a főoldalon.")
                        .font(.footnote).foregroundStyle(.red)
                }
            }
        }.listRowBackground(GlassRowBackground())
}
        .navigationTitle("Konzol párosítása")
        .gsubForm()
        .onAppear(perform: askLocalNetwork)
        .onDisappear { registration?.cancel(); registration = nil; networkProbe?.cancel(); networkProbe = nil }
        .alert("Nem sikerült", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("Rendben", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    /// A helyi hálózat engedélyét már az oldal megnyitásakor kéri az iPhone, nem a párosítás közben.
    private func askLocalNetwork() {
        guard networkProbe == nil else { return }
        let browser = NWBrowser(for: .bonjour(type: "_gsub._tcp", domain: nil), using: .tcp)
        browser.start(queue: .main)
        networkProbe = browser
    }

    private func pair() {
        guard let account = store.accountId, let code = UInt32(pin) else { return }
        let address = host.trimmingCharacters(in: .whitespaces)
        let isPS5 = ps5
        registration = GSRegistration(host: address, ps5: isPS5, accountId: account, pin: code) { console, message in
            registration = nil
            if let console {
                pin = ""
                store.consoles.removeAll { $0.host == address }
                store.consoles.append(SavedConsole(name: console.nickname, host: address, ps5: console.ps5,
                                                   registKey: console.registKey, morning: console.morning,
                                                   serverMac: console.serverMac))
                dismiss()
            } else {
                error = message ?? "Ismeretlen hiba."
            }
        }
    }
}

func isIPv4(_ text: String) -> Bool {
    let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ".", omittingEmptySubsequences: false)
    return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil }
}
