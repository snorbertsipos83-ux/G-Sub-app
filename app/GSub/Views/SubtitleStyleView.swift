import SwiftUI
import UIKit

/// Felirat beállításai: a zónapárok (olvasási zóna ↔ feliratzóna) és az időzítés.
struct SubtitleStyleView: View {
    /// Játék közben az élő kép a zónák beállításához.
    var liveImage: (() async -> UIImage?)? = nil
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: GameLibrary
    @EnvironmentObject private var tv: TVLink
    @State private var showAreas = false

    var body: some View {
        Form {
            Group {
                Section {
                    Button {
                        showAreas = true
                    } label: {
                        HStack {
                            Label("Zónák beállítása", systemImage: "rectangle.dashed")
                            Spacer()
                            Text("\(store.areas.filter(\.enabled).count) zónapár").foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("Minden olvasási zónához tartozik egy feliratzóna. Amit a program az 1. olvasási zónában lát, annak a magyar fordítása az 1. feliratzónában jelenik meg. A feliratzóna helye, mérete, betűje, színei és háttere ott állítható.")
                }

                Section("Időzítés") {
                    Stepper(value: $store.style.holdSeconds, in: -1...5) {
                        HStack {
                            Text("Felirat kint maradása")
                            Spacer()
                            Text(store.style.holdSeconds == 0 ? "alap" : String(format: "%+d mp", store.style.holdSeconds))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if tv.status == .connected {
                    Section {
                        Button(tv.testRunning ? "Próbafelirat leállítása" : "Kipróbálás a tévén (1 perc)") {
                            if tv.testRunning { tv.stopTest() } else { tv.sendTest(style: store.style, areas: store.areas) }
                        }
                    } footer: {
                        Text("Amíg a próbafelirat kint van, minden zónabeállítás azonnal látszik a tévén.")
                    }
                }
            }
            .listRowBackground(GlassRowBackground())
        }
        .navigationTitle("Felirat")
        .gsubForm()
        .onChange(of: store.style) { tv.refreshTest(style: $0, areas: store.areas) }
        .onChange(of: store.areas) { tv.refreshTest(style: store.style, areas: $0) }
        .fullScreenCover(isPresented: $showAreas) {
            AreaEditorView(areas: $store.areas, liveImage: liveImage,
                           reset: {
                               let name = library.games.first { $0.id == store.selectedGameId }?.name
                               store.resetAreas(gameName: name)
                           },
                           done: { showAreas = false })
        }
    }
}
