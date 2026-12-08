import SwiftUI

/// Egy fordítás kézi javítása. A szöveget be is diktálhatod: a billentyűzet mikrofon gombjával.
struct TranslationEditor: View {
    let english: String
    let current: String
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        Form {
 Group {
            Section("Eredeti angol") {
                Text(english).textSelection(.enabled)
            }
            Section {
                TextField("Magyar fordítás", text: $text, axis: .vertical)
                    .lineLimit(2...8)
                    .focused($focused)
            } header: {
                Text("Magyar fordítás")
            } footer: {
                Text("Írd át, vagy diktáld be: koppints a billentyűzet mikrofon gombjára. Mentés után ez a fordítás kerül a tudásbázisba, és legközelebb már ez jelenik meg.")
            }
            if !current.isEmpty && current != text {
                Section("Eddigi fordítás") {
                    Text(current).foregroundStyle(.secondary)
                    Button("Visszaírás az eddigire") { text = current }
                }
            }
        }.listRowBackground(GlassRowBackground())
}
        .navigationTitle("Fordítás javítása")
        .gsubForm()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Mentés") { save(text); dismiss() }
                    .bold()
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            text = current
            focused = true
        }
    }
}

/// Játék közben: a legutóbbi sorok listája, bármelyik javítható (akkor is, ha már eltűnt a képről).
struct CorrectionView: View {
    @ObservedObject var controller: StreamController
    /// Ha egy kiírt feliratra koppintottál, ez nyílik meg rögtön.
    var initial: StreamController.HistoryItem?
    @Environment(\.dismiss) private var dismiss
    @State private var path: [StreamController.HistoryItem] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
 Group {
                if controller.history.isEmpty {
                    Text("Még nem jelent meg fordított sor.").foregroundStyle(.secondary)
                }
                ForEach(controller.history.reversed()) { item in
                    NavigationLink(value: item) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.en).font(.caption).foregroundStyle(.secondary)
                            Text(item.hu)
                            if item.source == .manual {
                                Label("Kézzel javítva", systemImage: "pencil").font(.caption2).foregroundStyle(.green)
                            }
                        }
                    }
                }
            }.listRowBackground(GlassRowBackground())
}
            .navigationTitle("Legutóbbi sorok")
        .gsubForm()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Bezárás") { dismiss() } } }
            .navigationDestination(for: StreamController.HistoryItem.self) { item in
                TranslationEditor(english: item.en, current: item.hu) { controller.correct(en: item.en, hu: $0) }
            }
        }
        .onAppear { if let initial, path.isEmpty { path = [initial] } }
    }
}

extension StreamController.HistoryItem: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
