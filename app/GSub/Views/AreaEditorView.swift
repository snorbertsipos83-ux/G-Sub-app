import SwiftUI

/// Mintaszöveg az előnézethez.
func sampleText(for kind: ReadArea.Kind) -> String {
    switch kind {
    case .dialogue: return "Lucia: Na, gyere már, nincs egész napunk!"
    case .objective: return "Menj az őrrel az ajtóhoz."
    case .info: return "Nyomd meg a gombot a futáshoz."
    case .message: return "Jason: Hol vagy már?"
    case .other: return "Vice City"
    }
}

/// A zónapárok beállítása a játék képén.
/// Minden pár: egy olvasási zóna (ahonnan az angol szöveget olvassa) és egy feliratzóna (ahol a magyar megjelenik).
/// Mindkettő húzással mozgatható, a sarkánál méretezhető; a feliratzóna kinézete itt állítható.
struct AreaEditorView: View {
    @Binding var areas: [ReadArea]
    /// Élő kép forrása (játék közben); ha nincs, az elmentett képkocka látszik.
    var liveImage: (() async -> UIImage?)?
    /// Az olvasási zónákból éppen kiolvasott angol szöveg (játék közben).
    var preview: ((UUID) -> String)?
    let reset: () -> Void
    let done: () -> Void

    @State private var image: UIImage? = FrameSnapshot.load()
    @State private var selected: UUID?
    @State private var confirmDelete = false

    private var selectedIndex: Int? { areas.firstIndex { $0.id == selected } }

    var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height
            Group {
                if landscape {
                    HStack(spacing: 0) {
                        canvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                        panel.frame(width: min(360, geometry.size.width * 0.42))
                    }
                } else {
                    VStack(spacing: 0) {
                        canvas.aspectRatio(16 / 9, contentMode: .fit)
                        panel
                    }
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .task { await refreshImage() }
        .onAppear { if selected == nil { selected = areas.first(where: \.enabled)?.id ?? areas.first?.id } }
        .confirmationDialog("Törlöd ezt a zónapárt?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Törlés", role: .destructive) {
                if let i = selectedIndex { areas.remove(at: i); selected = areas.first?.id }
            }
            Button("Mégse", role: .cancel) {}
        }
    }

    // MARK: - Kép a zónákkal

    private var canvas: some View {
        GeometryReader { geometry in
            let video = videoRect(in: geometry.size)
            ZStack(alignment: .topLeading) {
                Color.black
                if let image {
                    Image(uiImage: image).resizable().frame(width: video.width, height: video.height)
                        .offset(x: video.minX, y: video.minY)
                } else {
                    Text("Még nincs elmentett játékkép. Kapcsolódj egyszer a PS5-höz, és itt is látszani fog.")
                        .font(.footnote).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                        .padding().frame(width: geometry.size.width, height: geometry.size.height)
                }
                // A többi pár olvasási zónája halványan, koppintással kijelölhető.
                ForEach($areas) { $area in
                    if area.enabled && area.id != selected {
                        ZoneBox(region: $area.region, video: video, color: hexColor(area.color), title: area.name,
                                dashed: false, selected: false) { selected = area.id }
                    }
                }
                if let i = selectedIndex, areas[i].enabled {
                    // A kijelölt pár: a feliratzóna a mintaszöveggel, szaggatott kerettel, és az olvasási zóna.
                    let z = areas[i].zone.rect
                    ZStack {
                        if areas[i].zoneDim > 0 { Rectangle().fill(Color.black.opacity(areas[i].zoneDim)) }
                        ZoneText(channel: sampleChannel(areas[i]),
                                 zoneSize: CGSize(width: z.width * video.width, height: z.height * video.height),
                                 videoHeight: video.height)
                    }
                    .frame(width: z.width * video.width, height: z.height * video.height)
                    .offset(x: video.minX + z.minX * video.width, y: video.minY + z.minY * video.height)
                    .allowsHitTesting(false)
                    ZoneBox(region: $areas[i].region, video: video, color: hexColor(areas[i].color),
                            title: "Olvasás: " + areas[i].name, dashed: false, selected: true,
                            note: preview?(areas[i].id) ?? "") {}
                    ZoneBox(region: Binding(get: { areas[i].zone }, set: { areas[i].show = $0 }), video: video,
                            color: .white, title: "Felirat", dashed: true, selected: true) {}
                }
            }
            .clipped()
        }
    }

    private func sampleChannel(_ area: ReadArea) -> SubtitleChannel {
        let channel = SubtitleChannel(area: area)
        channel.hungarian = sampleText(for: area.kind)
        if area.zoneShowPrevious { channel.previous = "Jason: Nyugi, mindjárt megyek." }
        channel.speakerColor = "64d2ff"
        return channel
    }

    private func refreshImage() async {
        guard let liveImage else { return }
        while !Task.isCancelled {
            if let frame = await liveImage() { image = frame }
            try? await Task.sleep(nanoseconds: 400_000_000)
        }
    }

    // MARK: - Beállítópanel

    private var panel: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        ForEach(areas) { area in
                            Button {
                                selected = area.id
                            } label: {
                                HStack {
                                    Circle().fill(hexColor(area.color)).frame(width: 12, height: 12)
                                    Text(area.name).foregroundStyle(.primary)
                                        .fontWeight(area.id == selected ? .bold : .regular)
                                    Spacer()
                                    if !area.enabled { Text("ki").foregroundStyle(.secondary) }
                                    if area.id == selected { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }
                            }
                        }
                        Menu {
                            ForEach(ReadArea.Kind.allCases) { kind in
                                Button { add(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                            }
                        } label: {
                            Label("Új zónapár", systemImage: "plus")
                        }
                    } header: {
                        Text("Zónapárok")
                    } footer: {
                        Text("Minden pár egy olvasási zónából (színes keret: innen olvassa az angolt) és egy feliratzónából (szaggatott fehér keret: itt jelenik meg a magyar) áll. Mindkettőt húzással mozgatod, a jobb alsó sarkánál méretezed.")
                    }

                    if let i = selectedIndex {
                        Section("Olvasási zóna") {
                            TextField("Név", text: $areas[i].name)
                            Picker("Fajta", selection: Binding(get: { areas[i].kind }, set: { kind in
                                if areas[i].color == areas[i].kind.defaultColor { areas[i].color = kind.defaultColor }
                                areas[i].kind = kind
                            })) {
                                ForEach(ReadArea.Kind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                            }
                            Toggle("Bekapcsolva", isOn: $areas[i].enabled)
                            Toggle("Csak fekete hátterű szöveg", isOn: Binding(
                                get: { areas[i].readsDarkOnly }, set: { areas[i].darkBackgroundOnly = $0 }))
                            regionSliders(Binding(get: { areas[i].region }, set: { areas[i].region = $0 }))
                        }

                        Section {
                            Picker("Betűtípus", selection: Binding(get: { areas[i].zoneFontDesign }, set: { areas[i].fontDesign = $0 })) {
                                ForEach(zoneFontChoices, id: \.id) { Text($0.title).tag($0.id) }
                            }
                            .pickerStyle(.segmented)
                            fine("Betűméret", Binding(get: { areas[i].zoneFontScale }, set: { areas[i].fontScale = $0 }), 0.2...5, 0.01)
                            Toggle("Félkövér", isOn: Binding(get: { areas[i].zoneBold }, set: { areas[i].bold = $0 }))
                            ColorPicker("Betűszín", selection: hexBinding(Binding(get: { areas[i].color }, set: { areas[i].color = $0 })),
                                        supportsOpacity: false)
                            Picker("Kiemelés", selection: Binding(get: { areas[i].zoneEffect }, set: { areas[i].effect = $0 })) {
                                ForEach(zoneEffectChoices, id: \.id) { Text($0.title).tag($0.id) }
                            }
                            .pickerStyle(.segmented)
                            ColorPicker("Doboz színe", selection: hexBinding(Binding(get: { areas[i].zoneBoxColor },
                                                                                       set: { areas[i].boxColor = $0 })),
                                        supportsOpacity: false)
                            fine("Doboz láthatósága", Binding(get: { areas[i].zoneBoxOpacity }, set: { areas[i].boxOpacity = $0 }), 0...1, 0.01)
                            fine("Háttér elsötétítése", Binding(get: { areas[i].zoneDim }, set: { areas[i].dim = $0 }), 0...1, 0.01)
                            Toggle("Előző sor halványan", isOn: Binding(get: { areas[i].zoneShowPrevious }, set: { areas[i].showPrevious = $0 }))
                            Toggle("Beszélő neve a játék színével", isOn: Binding(get: { areas[i].zoneSpeakerColor }, set: { areas[i].speakerColor = $0 }))
                            Toggle("Az angol szöveg helyén (követi, eltakarja)", isOn: Binding(get: { areas[i].zoneFollow }, set: { areas[i].followText = $0 }))
                            regionSliders(Binding(get: { areas[i].zone }, set: { areas[i].show = $0 }))
                            Button("Feliratzóna pontosan az olvasási zónára") { areas[i].show = nil }
                        } header: {
                            Text("Feliratzóna (a magyar szöveg)")
                        } footer: {
                            Text("„Az angol szöveg helyén”: a magyar mindig pontosan oda kerül, ahol az angol felirat van, akkora betűvel, és teljesen eltakarja; ha az angol mozog vagy több soros lesz, követi. Ilyenkor a feliratzóna helye csak tartalék. A betűméret itt az angolhoz képest értendő (100% = ugyanakkora). A doboz színét érdemes a játék feliratdobozához igazítani. A háttér elsötétítése a teljes feliratzónát sötétíti. Ha a szöveg nem fér el, a betű magától kisebb lesz.")
                        }

                        Section {
                            Button { duplicate(areas[i].id) } label: { Label("Zónapár duplikálása", systemImage: "plus.square.on.square") }
                            Button("Zónapár törlése", role: .destructive) { confirmDelete = true }
                        }
                    }

                    Section {
                        Button("Visszaállítás alapra", role: .destructive) { reset(); selected = areas.first?.id }
                    }
                }
                .listRowBackground(GlassRowBackground())
            }
            .navigationTitle("Zónák")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kész", action: done) } }
            .gsubForm()
        }
    }

    /// Bal szél, felső szél, szélesség, magasság csúszkával és +/− gombbal.
    @ViewBuilder
    private func regionSliders(_ region: Binding<ScreenRegion>) -> some View {
        fine("Bal szél", Binding(get: { region.wrappedValue.x }, set: { var r = region.wrappedValue; r.x = $0; region.wrappedValue = r.clamped }), 0...1, 0.0025)
        fine("Felső szél", Binding(get: { region.wrappedValue.y }, set: { var r = region.wrappedValue; r.y = $0; region.wrappedValue = r.clamped }), 0...1, 0.0025)
        fine("Szélesség", Binding(get: { region.wrappedValue.width }, set: { var r = region.wrappedValue; r.width = $0; region.wrappedValue = r.clamped }), 0.05...1, 0.0025)
        fine("Magasság", Binding(get: { region.wrappedValue.height }, set: { var r = region.wrappedValue; r.height = $0; region.wrappedValue = r.clamped }), 0.03...1, 0.0025)
    }

    private func fine(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(step < 0.01 ? String(format: "%.1f%%", value.wrappedValue * 100) : "\(Int((value.wrappedValue * 100).rounded()))%")
                    .foregroundStyle(.secondary).monospacedDigit()
                Stepper("", value: value, in: range, step: step).labelsHidden()
            }
            Slider(value: value, in: range)
        }
    }

    private func hexBinding(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { hexColor(hex.wrappedValue) }, set: { selected in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard UIColor(selected).getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
            hex.wrappedValue = String(format: "%02x%02x%02x", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
        })
    }

    private func add(_ kind: ReadArea.Kind) {
        let count = areas.filter { $0.kind == kind }.count
        let area = ReadArea(name: count == 0 ? kind.title : "\(kind.title) \(count + 1)", kind: kind,
                            region: ScreenRegion(x: 0.35, y: 0.4, width: 0.3, height: 0.15))
        areas.append(area)
        selected = area.id
    }

    /// Másolat a zónapárról (minden beállításával), közvetlenül alatta vagy fölötte, hogy máshová húzható legyen.
    private func duplicate(_ id: UUID) {
        guard let i = areas.firstIndex(where: { $0.id == id }) else { return }
        var copy = areas[i]
        copy.id = UUID()
        copy.name = areas[i].name + " (másolat)"
        copy.enabled = true
        func moved(_ r: ScreenRegion) -> ScreenRegion {
            var r = r
            let below = r.y + r.height * 2 + 0.01 <= 1
            r.y = below ? r.y + r.height + 0.01 : max(0, r.y - r.height - 0.01)
            return r.clamped
        }
        copy.region = moved(areas[i].region)
        if let show = areas[i].show { copy.show = moved(show) }
        areas.append(copy)
        selected = copy.id
    }
}

/// Egy zóna a képen: keret a nevével; kijelölve húzással mozgatható, a jobb alsó sarkánál méretezhető.
private struct ZoneBox: View {
    @Binding var region: ScreenRegion
    let video: CGRect
    let color: Color
    let title: String
    let dashed: Bool
    let selected: Bool
    var note: String = ""
    let select: () -> Void
    @State private var start: ScreenRegion?

    var body: some View {
        let r = region.rect
        let frame = CGRect(x: video.minX + r.minX * video.width, y: video.minY + r.minY * video.height,
                           width: r.width * video.width, height: r.height * video.height)
        ZStack(alignment: .topLeading) {
            Rectangle()
                .strokeBorder(color, style: StrokeStyle(lineWidth: selected ? 2.5 : 1.5, dash: dashed ? [6, 4] : []))
                .background(color.opacity(dashed ? 0.04 : (selected ? 0.12 : 0.06)))
                .contentShape(Rectangle())
                .onTapGesture(perform: select)
                .gesture(DragGesture()
                    .onChanged { value in
                        guard selected else { return }
                        let base = start ?? region
                        if start == nil { start = region }
                        var moved = base
                        moved.x = base.x + value.translation.width / video.width
                        moved.y = base.y + value.translation.height / video.height
                        region = moved.clamped
                    }
                    .onEnded { _ in start = nil })
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2.bold()).foregroundStyle(.black)
                    .padding(.horizontal, 4).background(color)
                if !note.isEmpty {
                    Text(note).font(.caption2).foregroundStyle(.white).lineLimit(2)
                        .padding(.horizontal, 4).background(.black.opacity(0.6))
                }
            }
            .allowsHitTesting(false)
            if selected {
                Circle().fill(color).frame(width: 26, height: 26)
                    .overlay(Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.black))
                    .position(x: frame.width, y: frame.height)
                    .gesture(DragGesture()
                        .onChanged { value in
                            let base = start ?? region
                            if start == nil { start = region }
                            var resized = base
                            resized.width = base.width + value.translation.width / video.width
                            resized.height = base.height + value.translation.height / video.height
                            region = resized.clamped
                        }
                        .onEnded { _ in start = nil })
            }
        }
        .frame(width: frame.width, height: frame.height)
        .offset(x: frame.minX, y: frame.minY)
    }
}
