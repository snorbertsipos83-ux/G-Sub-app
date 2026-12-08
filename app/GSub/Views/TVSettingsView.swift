import SwiftUI

/// A tévés G-Sub TV app összekapcsolása a telefonnal.
struct TVSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var tv: TVLink

    var body: some View {
        Form {
 Group {
            Section {
                Toggle("Feliratok a tévén is", isOn: Binding(get: { store.tvEnabled }, set: { on in
                    store.tvEnabled = on
                    if on { connect() } else { tv.disconnect() }
                }))
                HStack {
                    Text("Állapot")
                    Spacer()
                    Text(store.tvEnabled ? tv.status.text : "Kikapcsolva")
                        .foregroundStyle(tv.status == .connected ? .green : .secondary)
                        .multilineTextAlignment(.trailing)
                }
            } footer: {
                Text("A telefon a helyi Wi-Fin küldi át a magyar feliratot a tévén futó G-Sub TV appnak, a beállított betűmérettel, színekkel és dobozzal együtt. A tévé és a telefon legyen ugyanazon a hálózaton.")
            }

            Section("Talált tévék") {
                if tv.found.isEmpty {
                    HStack { ProgressView(); Text("Keresés… (a G-Sub TV-nek futnia kell a tévén)").foregroundStyle(.secondary) }
                }
                ForEach(tv.found) { item in
                    Button {
                        store.tvServiceName = item.name
                        store.tvHost = ""
                        if store.tvEnabled { connect() }
                    } label: {
                        HStack {
                            Image(systemName: "tv")
                            Text(item.name)
                            Spacer()
                            if store.tvServiceName == item.name { Image(systemName: "checkmark").foregroundStyle(.green) }
                        }
                    }
                }
            }

            Section {
                TextField("A tévé címe, pl. 192.168.0.60 (ha nem jelenik meg fent)", text: $store.tvHost)
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onChange(of: store.tvHost) { value in
                        let fixed = value.replacingOccurrences(of: ",", with: ".").filter { $0.isNumber || $0 == "." }
                        if fixed != value { store.tvHost = fixed }
                        if !fixed.isEmpty { store.tvServiceName = "" }
                    }
                TextField("Párosító kód a tévéről (4 számjegy)", text: $store.tvCode)
                    .keyboardType(.numberPad)
                Button("Kapcsolódás") { store.tvEnabled = true; connect() }
                    .disabled(store.tvCode.count != 4 || (store.tvHost.isEmpty && store.tvServiceName.isEmpty))
            } header: {
                Text("Párosítás")
            } footer: {
                Text("A címet és a kódot a tévén, a G-Sub TV app főképernyőjén látod.")
            }

            Section {
                Button(tv.testRunning ? "Próbafelirat leállítása" : "Próbafelirat a tévén (1 perc)") {
                    if tv.testRunning { tv.stopTest() } else { tv.sendTest(style: store.style, areas: store.areas) }
                }
                .disabled(tv.status != .connected)
            }
        }.listRowBackground(GlassRowBackground())
}
        .navigationTitle("Tévé")
        .gsubForm()
        .onAppear { tv.startBrowsing() }
    }

    private func connect() {
        tv.connect(host: store.tvHost, serviceName: store.tvServiceName.isEmpty ? nil : store.tvServiceName, code: store.tvCode)
    }
}
