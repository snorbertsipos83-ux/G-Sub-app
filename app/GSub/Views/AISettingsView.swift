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
                    Picker("Hang", selection: $store.voiceId) {
                        ForEach(store.voiceList) { Text($0.name).tag($0.id) }
                    }
                    Toggle("Szereplőnként más-más hang", isOn: $store.voicePerSpeaker)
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
                Text("Játék közben a párbeszéd magyar fordítását felolvassa a telefon (vagy a hozzá kapcsolt fülhallgató/hangszóró). A kulcsot az elevenlabs.io oldalon, a profilodnál, az API Keys résznél találod. A felolvasás az ElevenLabs-kreditjeidből megy; a már egyszer felolvasott mondatokat a telefon elmenti, azok ismétlésnél ingyenesek. Szereplőnként más hangnál a betöltött hangok közül mindenki kap egy sajátot.")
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
                    if !list.contains(where: { $0.id == store.voiceId }) { store.voiceId = list.first?.id ?? "" }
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
