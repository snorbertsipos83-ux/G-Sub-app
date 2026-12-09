import SwiftUI

/// A fordító MI kiválasztása és a kulcsok megadása.
struct AISettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var claudeKey = Keychain.get(AIProvider.claude.keychainAccount)
    @State private var openAIKey = Keychain.get(AIProvider.openai.keychainAccount)
    @State private var elevenLabsKey = Keychain.get("elevenlabs")
    @State private var voiceLoading = false
    @State private var voiceTesting = false
    @State private var voiceMessage: String?
    @State private var testing = false
    @State private var testResult: String?

    var body: some View {
        Form {
 Group {
            Section {
                Toggle("MI-fordítás, ha a felirat nincs a tudásbázisban", isOn: $store.aiEnabled)
                Picker("Fordító", selection: $store.aiProvider) {
                    ForEach(AIProvider.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                SecureField("Claude API-kulcs (sk-ant-…)", text: $claudeKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onChange(of: claudeKey) { Keychain.set($0, for: AIProvider.claude.keychainAccount) }
                TextField("Modell", text: $store.claudeModel)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: {
                Text("Claude")
            } footer: {
                Text(AIProvider.claude.keyHint + ". A kulcs nem azonos a Claude-előfizetéssel, külön kell rá egyenleget feltölteni.")
            }

            Section {
                SecureField("OpenAI API-kulcs (sk-…)", text: $openAIKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onChange(of: openAIKey) { Keychain.set($0, for: AIProvider.openai.keychainAccount) }
                TextField("Modell", text: $store.openAIModel)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: {
                Text("ChatGPT")
            } footer: {
                Text(AIProvider.openai.keyHint + ". A kulcs nem azonos a ChatGPT-előfizetéssel, külön kell rá egyenleget feltölteni.")
            }

            Section {
                SecureField("ElevenLabs API-kulcs", text: $elevenLabsKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onChange(of: elevenLabsKey) { Keychain.set($0, for: "elevenlabs") }
                Toggle("Magyar felolvasás játék közben", isOn: $store.voiceEnabled)
                Button {
                    loadVoices()
                } label: {
                    HStack {
                        Text(store.voiceList.isEmpty ? "Hangok betöltése" : "Hangok frissítése (\(store.voiceList.count))")
                        Spacer()
                        if voiceLoading { ProgressView() }
                    }
                }
                .disabled(elevenLabsKey.isEmpty || voiceLoading)
                if !store.voiceList.isEmpty {
                    Picker("Ismeretlen szereplő (Stranger)", selection: $store.voiceId) {
                        ForEach(store.voiceList) { Text($0.name).tag($0.id) }
                    }
                    Toggle("Szereplőnként más-más hang", isOn: $store.voicePerSpeaker)
                    if store.voicePerSpeaker {
                        Picker("Többi férfi szereplő", selection: $store.maleVoiceId) {
                            Text("Az alap hang").tag("")
                            ForEach(store.voiceList) { Text($0.name).tag($0.id) }
                        }
                        Picker("Többi női szereplő", selection: $store.femaleVoiceId) {
                            Text("Az alap hang").tag("")
                            ForEach(store.voiceList) { Text($0.name).tag($0.id) }
                        }
                        NavigationLink {
                            SpeakerVoicesView()
                        } label: {
                            HStack {
                                Text("Szereplők")
                                Spacer()
                                Text("\(store.knownSpeakers.count)").foregroundStyle(.secondary)
                            }
                        }
                    }
                    Toggle("Felolvasás a tévén", isOn: $store.voiceOnTV)
                    Button {
                        testVoice()
                    } label: {
                        HStack {
                            Text("Hang kipróbálása")
                            Spacer()
                            if voiceTesting { ProgressView() }
                        }
                    }
                    .disabled(store.voiceId.isEmpty || voiceTesting)
                }
                if let voiceMessage { Text(voiceMessage).font(.footnote) }
            } header: {
                Text("Magyar hang (ElevenLabs)")
            } footer: {
                Text("Játék közben a párbeszéd magyar fordítását felolvassa a telefon (vagy a hozzá kapcsolt fülhallgató/hangszóró). A kulcsot az elevenlabs.io oldalon, a profilodnál, az API Keys résznél találod. A felolvasás az ElevenLabs-kreditjeidből megy; a már egyszer felolvasott mondatokat a telefon elmenti, azok ismétlésnél ingyenesek. Szereplőnként: akinek a nevével egyező hang van a fiókodban (pl. „Jason”, „Lucia”), mindig azon a hangon beszél; a többi férfi és női szereplő a fent választott férfi, illetve női hangon. Egy szereplőnek mindig csak egy hangja van. „Felolvasás a tévén”: ha a tévés app csatlakozik, a hang a tévén szól, nem a telefonon.")
            }

            Section {
                Button {
                    test()
                } label: {
                    HStack {
                        Text("Kipróbálás (\(store.aiProvider.title))")
                        if testing { Spacer(); ProgressView() }
                    }
                }
                .disabled(testing)
                if let testResult { Text(testResult).font(.callout) }
            } footer: {
                Text("A kulcsok csak ezen a telefonon, a biztonságos kulcskarikában tárolódnak. A fordítónak csak a felirat szövege és a játék neve megy el.")
            }
        }.listRowBackground(GlassRowBackground())
}
        .navigationTitle("Fordítás")
        .gsubForm()
    }

    private func loadVoices() {
        voiceLoading = true
        voiceMessage = nil
        let key = elevenLabsKey
        Task {
            do {
                let list = try await Narrator.voices(apiKey: key)
                await MainActor.run {
                    store.voiceList = list
                    // Az ismeretlen szereplők (Stranger) hangja semleges legyen, ne egy konkrét szereplőé (pl. Jason).
                    let charNames = store.knownSpeakers + ["jason", "lucia"]
                    let current = list.first { $0.id == store.voiceId }
                    if current == nil || charNames.contains(where: { VoiceCast.namedVoice(for: $0, in: [current!]) != nil }) {
                        store.voiceId = VoiceCast.neutral(in: list, otherNames: charNames)?.id ?? list.first?.id ?? ""
                    }
                    // A többi férfi/női szereplőnek alapból egy olyan hang, ami nem egy konkrét szereplőé.
                    let named = Set(store.knownSpeakers.compactMap { VoiceCast.namedVoice(for: $0, in: list)?.id })
                    if !list.contains(where: { $0.id == store.maleVoiceId }) {
                        store.maleVoiceId = list.first { $0.gender == "male" && !named.contains($0.id) && VoiceCast.namedVoice(for: "jason", in: [$0]) == nil }?.id ?? ""
                    }
                    if !list.contains(where: { $0.id == store.femaleVoiceId }) {
                        store.femaleVoiceId = list.first { $0.gender == "female" && !named.contains($0.id) && VoiceCast.namedVoice(for: "lucia", in: [$0]) == nil }?.id ?? ""
                    }
                    voiceMessage = list.isEmpty ? "Nem találtam hangot a fiókodban." : "\(list.count) hang betöltve."
                    voiceLoading = false
                }
            } catch {
                await MainActor.run { voiceMessage = error.localizedDescription; voiceLoading = false }
            }
        }
    }

    private func testVoice() {
        voiceTesting = true
        voiceMessage = nil
        let key = elevenLabsKey, voice = store.voiceId
        Task {
            do { try await Narrator.test(apiKey: key, voice: voice) }
            catch { await MainActor.run { voiceMessage = error.localizedDescription } }
            await MainActor.run { voiceTesting = false }
        }
    }

    private func test() {
        testing = true
        testResult = nil
        let settings = store.aiSettings
        Task {
            do {
                let text = try await AITranslator.test(settings: settings)
                testResult = "Működik: „\(text)”"
            } catch {
                testResult = "Hiba: \(error.localizedDescription)"
            }
            testing = false
        }
    }
}


/// Az eddig hallott szereplők: kinek melyik hang jut, és a nemük kézzel is megadható.
struct SpeakerVoicesView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: GameLibrary

    private var gameName: String {
        library.games.first { $0.id == store.selectedGameId }?.name ?? "nincs kiválasztott játék"
    }
    @State private var newNames = ""
    @State private var newGender = ""
    @State private var newStyle = ""
    @State private var search = ""

    private var shownSpeakers: [String] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? store.knownSpeakers : store.knownSpeakers.filter { $0.contains(q) }
    }

    var body: some View {
        Form {
            Group {
            Section {
                TextField("Nevek, pl. Jason, Lucia, Cal", text: $newNames, axis: .vertical)
                    .lineLimit(1...6)
                    .autocorrectionDisabled()
                Picker("Nem", selection: $newGender) {
                    Text("Magától").tag("")
                    Text("Férfi").tag("m")
                    Text("Nő").tag("f")
                }
                .pickerStyle(.segmented)
                TextField("Hangja, pl. mély, rekedt, idős", text: $newStyle)
                    .autocorrectionDisabled()
                Button("Hozzáadás") { addNames() }
                    .disabled(newNames.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("Szereplők hozzáadása – \(gameName)")
            } footer: {
                Text("Minden játéknak saját szereplőlistája van; ez most a(z) \(gameName) listája. Írhatsz egy nevet, vagy egyszerre többet is: vesszővel vagy soronként elválasztva (egy egész listát is bemásolhatsz). Ha megadod a nemét és a hangja stílusát (pl. mély, rekedt, idős, fiatal, nyugodt, kemény, lágy, brit), a program magától választ hozzá illő hangot a fiókodban lévők közül; lent bármikor átállíthatod.")
            }
            Section {
                if store.knownSpeakers.isEmpty {
                    Text("Még nem hallottunk szereplőt. Játék közben, felolvasással, a megszólaló szereplők ide kerülnek.")
                        .foregroundStyle(.secondary)
                }
                if !search.isEmpty && shownSpeakers.isEmpty {
                    Text("Nincs ilyen nevű szereplő.").foregroundStyle(.secondary)
                }
                ForEach(shownSpeakers, id: \.self) { name in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(name.capitalized).font(.headline)
                            Spacer()
                            Text(voiceName(for: name)).font(.footnote).foregroundStyle(.secondary)
                        }
                        if VoiceCast.namedVoice(for: name, in: store.voiceList) == nil {
                            Picker("Hang", selection: Binding(
                                get: { store.speakerVoices[name] ?? "" },
                                set: { store.speakerVoices[name] = $0.isEmpty ? nil : $0 })) {
                                Text("A neme szerint").tag("")
                                ForEach(store.voiceList) { Text($0.name).tag($0.id) }
                            }
                            .pickerStyle(.menu)
                            if store.speakerVoices[name] == nil {
                            Picker("Nem", selection: Binding(
                                get: { store.speakerGenders[name] ?? "" },
                                set: { store.speakerGenders[name] = $0.isEmpty ? nil : $0 })) {
                                Text("Magától").tag("")
                                Text("Férfi").tag("m")
                                Text("Nő").tag("f")
                            }
                            .pickerStyle(.segmented)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    let names = offsets.map { shownSpeakers[$0] }
                    store.knownSpeakers.removeAll { names.contains($0) }
                }
            } footer: {
                Text("Akinek a nevével egyező hang van a fiókodban (pl. Jason, Lucia), az mindig azon a hangon beszél, ezt nem lehet átállítani. A többieknek egyesével választhatsz saját hangot; ha „A neme szerint” marad, a többi férfi vagy női hangot kapja (a „Magától” a név alapján dönti el a nemét).")
            }
            }
            .listRowBackground(GlassRowBackground())
        }
        .navigationTitle("Szereplők")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Szereplő keresése")
        .gsubForm()
    }

    private func addNames() {
        let names = newNames.components(separatedBy: CharacterSet(charactersIn: ",;\n"))
            .map { VoiceCast.key($0) }.filter { !$0.isEmpty }
        for name in names {
            if !store.knownSpeakers.contains(name) { store.knownSpeakers.append(name) }
            if !newGender.isEmpty { store.speakerGenders[name] = newGender }
            // Saját, névre szóló hangja van (pl. Jason): azt nem írjuk felül.
            guard VoiceCast.namedVoice(for: name, in: store.voiceList) == nil else { continue }
            let style = newStyle.trimmingCharacters(in: .whitespaces)
            guard !newGender.isEmpty || !style.isEmpty else { continue }
            let gender = SpeakerGender(rawValue: newGender) ?? VoiceCast.guess(name)
            let used = Set(store.speakerVoices.values).union([store.voiceId, store.maleVoiceId, store.femaleVoiceId])
            if let voice = VoiceCast.pick(gender: gender, style: style, voices: store.voiceList, avoid: used,
                                          otherNames: store.knownSpeakers.filter { $0 != name } + ["jason", "lucia"]) {
                store.speakerVoices[name] = voice.id
            }
        }
        newNames = ""
        newStyle = ""
    }

    private func voiceName(for name: String) -> String {
        if let named = VoiceCast.namedVoice(for: name, in: store.voiceList) { return named.name }
        if let own = store.speakerVoices[name], let v = store.voiceList.first(where: { $0.id == own }) { return v.name }
        let id: String
        switch VoiceCast.gender(of: name, overrides: store.speakerGenders) {
        case .male: id = store.maleVoiceId.isEmpty ? store.voiceId : store.maleVoiceId
        case .female: id = store.femaleVoiceId.isEmpty ? store.voiceId : store.femaleVoiceId
        case nil: id = store.voiceId
        }
        return store.voiceList.first { $0.id == id }?.name ?? "alap hang"
    }
}
