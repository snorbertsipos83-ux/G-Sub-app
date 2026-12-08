import SwiftUI
import UIKit

/// A magyar felirat megjelenésének beállítása, élő előnézettel.
struct SubtitleStyleView: View {
    /// Játék közben az élő kép; egyébként a legutóbb elmentett játékkép látszik az előnézetben.
    var liveImage: (() async -> UIImage?)? = nil
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: GameLibrary
    @EnvironmentObject private var tv: TVLink
    @State private var image: UIImage? = FrameSnapshot.load()
    @State private var showAreas = false

    var body: some View {
        Form {
 Group {
            Section {
                preview
                    .listRowInsets(EdgeInsets())
            } footer: {
                Text(liveImage != nil ? "Élő kép a PS5-ről: minden változás azonnal látszik." : "Háttérben a PS5 legutóbbi játékképe. Játék közben a felső betűméret gombbal élő képen is állíthatod.")
            }

            Section {
                Button {
                    showAreas = true
                } label: {
                    HStack {
                        Label("Olvasási területek", systemImage: "rectangle.dashed")
                        Spacer()
                        Text("\(store.areas.filter(\.enabled).count) bekapcsolva").foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("Itt adhatsz hozzá új területeket (felirat, feladat, tipp, üzenet, egyéb), és állíthatod a helyüket, szélességüket, magasságukat.")
            }

            Section("Elhelyezés") {
                Picker("Hol jelenjen meg", selection: $store.style.placement) {
                    ForEach(SubtitleStyle.Placement.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if store.style.placement == .custom {
                    slider("Magasság a képen", value: $store.style.verticalPosition, range: 0.1...0.95,
                           text: "\(Int(store.style.verticalPosition * 100))%")
                    slider("Szélesség", value: $store.style.width, range: 0.3...1.0,
                           text: "\(Int(store.style.width * 100))%")
                    slider("Vízszintes helyzet", value: $store.style.horizontalPosition, range: 0.15...0.85,
                           text: abs(store.style.horizontalPosition - 0.5) < 0.02 ? "Középen" : "\(Int(store.style.horizontalPosition * 100))%")
                } else {
                    Text("A magyar felirat pontosan ott jelenik meg, ahol a játék az angolt kiírta, és el is takarja azt.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section("Betű és háttér") {
                Toggle("Méret az eredeti angol felirathoz igazítva", isOn: $store.style.matchOriginal)
                slider(store.style.matchOriginal ? "Betűméret (az eredetihez képest)" : "Betűméret", value: $store.style.fontScale, range: 0.0...4.0,
                       text: "\(Int((store.style.fontScale * 100).rounded()))%")
                Stepper("Finomhangolás: \(Int((store.style.fontScale * 100).rounded()))%",
                        value: $store.style.fontScale, in: 0.0...4.0, step: 0.01)
                slider("Háttér sötétsége", value: $store.style.backgroundOpacity, range: 0...1,
                       text: "\(Int(store.style.backgroundOpacity * 100))%")
                Picker("Doboz színe", selection: $store.style.box) {
                    ForEach(SubtitleStyle.Box.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                fine("Sortávolság", value: $store.style.lineSpacing, range: 1.0...2.0, step: 0.05, percent: true)
                Toggle("Félkövér", isOn: $store.style.bold)
                Toggle("Angol szöveg is látszódjon", isOn: $store.showEnglish)
            }

            Section {
                fine("Szélesség", value: $store.style.boxWidthAdjust, range: -0.3...0.4, step: 0.005, signed: true)
                fine("Magasság", value: $store.style.boxHeightAdjust, range: -0.15...0.2, step: 0.0025, signed: true)
                fine("Eltolás jobbra / balra", value: $store.style.boxOffsetX, range: -0.15...0.15, step: 0.0025, signed: true)
                fine("Eltolás le / fel", value: $store.style.boxOffsetY, range: -0.15...0.15, step: 0.0025, signed: true)
                fine("Belső margó a szöveg körül", value: $store.style.paddingScale, range: 0...3, step: 0.05, percent: true)
                fine("Sarkok kerekítése", value: $store.style.cornerRadius, range: 0...24, step: 1, unit: " pt")
                Button("A doboz alapra állítása") {
                    store.style.boxWidthAdjust = 0; store.style.boxHeightAdjust = 0
                    store.style.boxOffsetX = 0; store.style.boxOffsetY = 0
                    store.style.paddingScale = 1; store.style.cornerRadius = 4
                }
            } header: {
                Text("A fekete doboz mérete és helye")
            } footer: {
                Text("A doboz a szövegtől függetlenül állítható: szélesebb/keskenyebb, magasabb/alacsonyabb, és el is tolható. A betűméretet fent, a „Betűméret” résznél állítod. A +/− gombokkal tizedszázalékonként is finomhangolhatsz; a százalék a játékkép szélességéhez/magasságához képest értendő.")
            }

            Section("Időzítés és párbeszéd") {
                Stepper(value: $store.style.holdSeconds, in: -1...5) {
                    HStack {
                        Text("Felirat kint maradása")
                        Spacer()
                        Text(store.style.holdSeconds == 0 ? "alap" : String(format: "%+d mp", store.style.holdSeconds))
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("Előző sor halványan fent marad", isOn: $store.style.showPrevious)
                Toggle("Beszélő neve saját színnel", isOn: $store.style.speakerColors)
            }

            if tv.status == .connected {
                Section {
                    Button(tv.testRunning ? "Próbafelirat leállítása" : "Kipróbálás a tévén (1 perc)") {
                        if tv.testRunning { tv.stopTest() } else { tv.sendTest(style: store.style, areas: store.areas) }
                    }
                } footer: {
                    Text("Amíg a próbafelirat kint van, minden változtatás azonnal látszik a tévén. Játék közben is így van.")
                }
            }

            Section {
                Button("Alapbeállítások visszaállítása") { store.style = SubtitleStyle() }
            } footer: {
                Text("Az egyes területek szövegszínét az Olvasási területeknél állíthatod.")
            }
        }.listRowBackground(GlassRowBackground())
}
        .navigationTitle("Felirat megjelenése")
        .gsubForm()
        .onChange(of: store.style) { tv.refreshTest(style: $0, areas: store.areas) }
        .onChange(of: store.areas) { tv.refreshTest(style: store.style, areas: $0) }
        .task {
            guard let liveImage else { return }
            while !Task.isCancelled {
                if let frame = await liveImage() { image = frame }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        .fullScreenCover(isPresented: $showAreas) {
            AreaEditorView(areas: $store.areas, liveImage: liveImage,
                           reset: {
                               let name = library.games.first { $0.id == store.selectedGameId }?.name
                               store.resetAreas(gameName: name)
                           },
                           done: { showAreas = false })
        }
    }

    /// Előnézet: a játékkép, rajta minden bekapcsolt terület mintaszövege a végleges helyén és stílusában.
    private var preview: some View {
        ZStack {
            GeometryReader { geometry in
                let video = videoRect(in: geometry.size)
                ZStack(alignment: .topLeading) {
                    Color.black
                    if let image {
                        Image(uiImage: image).resizable()
                            .frame(width: video.width, height: video.height)
                            .offset(x: video.minX, y: video.minY)
                    } else {
                        LinearGradient(colors: [Color(red: 0.25, green: 0.35, blue: 0.5), Color(red: 0.55, green: 0.45, blue: 0.35)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
            }
            SubtitleOverlay(channels: sampleChannels, style: store.style, showEnglish: false,
                            canRetranslate: false) { _ in }
                .allowsHitTesting(false)
        }
        .aspectRatio(16 / 9, contentMode: .fit)
    }

    private var sampleChannels: [SubtitleChannel] {
        store.areas.filter(\.enabled).map { area in
            let channel = SubtitleChannel(area: area)
            switch area.kind {
            case .dialogue: channel.hungarian = "Lucia: Na, gyere már, nincs egész napunk!"
            case .objective: channel.hungarian = "Menj az őrrel az ajtóhoz."
            case .info: channel.hungarian = "Nyomd meg a gombot a futáshoz."
            case .message: channel.hungarian = "Jason: Hol vagy már?"
            case .other: channel.hungarian = "Vice City"
            }
            if store.style.showPrevious && area.kind == .dialogue { channel.previous = "Jason: Nyugi, mindjárt megyek." }
            let r = area.region.rect
            let h = min(r.height, 0.06)
            channel.box = CGRect(x: r.minX + r.width * 0.2, y: r.maxY - h - 0.01, width: r.width * 0.6, height: h)
            channel.lineHeight = Double(min(h, 0.036))
            channel.lineCount = 1
            return channel
        }
    }

    /// Csúszka és +/− gomb együtt, a lehető legfinomabb állításhoz.
    private func fine(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double,
                      signed: Bool = false, percent: Bool = false, unit: String = "") -> some View {
        let v = value.wrappedValue
        let text: String
        if percent { text = "\(Int((v * 100).rounded()))%" }
        else if !unit.isEmpty { text = "\(Int(v.rounded()))\(unit)" }
        else { text = String(format: signed ? "%+.2f%%" : "%.2f%%", v * 100) }
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(text).foregroundStyle(.secondary).monospacedDigit()
                Stepper("", value: value, in: range, step: step).labelsHidden()
            }
            Slider(value: value, in: range)
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack { Text(title); Spacer(); Text(text).foregroundStyle(.secondary).monospacedDigit() }
            Slider(value: value, in: range)
        }
    }

    private func color(_ key: WritableKeyPath<SubtitleStyle, String>) -> Binding<Color> {
        Binding(get: { hexColor(store.style[keyPath: key]) }, set: { selected in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard UIColor(selected).getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
            store.style[keyPath: key] = String(format: "%02x%02x%02x",
                Int((max(0, min(1, r)) * 255).rounded()), Int((max(0, min(1, g)) * 255).rounded()),
                Int((max(0, min(1, b)) * 255).rounded()))
        })
    }
}
