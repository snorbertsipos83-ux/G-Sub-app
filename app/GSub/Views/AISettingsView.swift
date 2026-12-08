import SwiftUI

/// A fordító MI kiválasztása és a kulcsok megadása.
struct AISettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var claudeKey = Keychain.get(AIProvider.claude.keychainAccount)
    @State private var openAIKey = Keychain.get(AIProvider.openai.keychainAccount)
    @State private var elevenLabsKey = Keychain.get("elevenlabs")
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
            } header: {
                Text("ElevenLabs")
            } footer: {
                Text("A későbbi magyar hangos felolvasáshoz (szinkronhoz). A kulcsot az elevenlabs.io oldalon, a profilodnál, az API Keys résznél találod. Egyelőre csak eltárolja, még nem használja.")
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
