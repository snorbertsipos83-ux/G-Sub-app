import SwiftUI

/// Az olvasási területek beállítása a játék képén: hozzáadás, mozgatás, átméretezés, finomhangolás.
/// Játék közben élő képet mutat, egyébként a legutóbb elmentett képkockát.
struct AreaEditorView: View {
    @Binding var areas: [ReadArea]
    @EnvironmentObject private var store: AppStore
    /// Élő kép forrása (játék közben); ha nincs, az elmentett képkocka látszik.
    var liveImage: (() async -> UIImage?)?
    /// A területekből éppen kiolvasott angol szöveg (játék közben).
    var preview: ((UUID) -> String)?
    /// Automatikus feliratkeresés (játék közben).
    var detect: (([ScreenRegion]) async -> ScreenRegion?)?
    let reset: () -> Void
    let done: () -> Void

    @State private var image: UIImage? = FrameSnapshot.load()
    @State private var selected: UUID?
    @State private var detecting = false
    @State private var note: String?
    @State private var confirmDelete = false

    private var selectedIndex: Int? { areas.firstIndex { $0.id == selected } }

    var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height
            Group {
                if landscape {
                    HStack(spacing: 0) {
                        canvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                        panel.frame(width: min(340, geometry.size.width * 0.4))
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
        .confirmationDialog("Törlöd ezt a területet?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Törlés", role: .destructive) {
                if let i = selectedIndex { areas.remove(at: i); selected = areas.first?.id }
            }
            Button("Mégse", role: .cancel) {}
        }
    }

    // MARK: - Kép a területekkel

    private var canvas: some View {
        GeometryReader { geometry in
            let video = videoRect(in: geometry.size)
            ZStack(alignment: .topLeading) {
                Color.black
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: video.width, height: video.height)
                        .offset(x: video.minX, y: video.minY)
                } else {
                    Text("Még nincs elmentett játékkép. Kapcsolódj egyszer a PS5-höz, és itt is látszani fog.")
                        .font(.footnote).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                        .padding().frame(width: geometry.size.width, height: geometry.size.height)
                }
                // A nem kijelölt területek alul, a kijelölt felül, hogy könnyű legyen megfogni.
                ForEach($areas) { $area in
                    if area.enabled && area.id != selected {
                        AreaBox(area: $area, video: video, selected: false, preview: preview?(area.id) ?? "",
                                duplicate: { duplicate(area.id) }) {
                            selected = area.id
                        }
                    }
                }
                if let i = selectedIndex, areas[i].enabled {
                    AreaBox(area: $areas[i], video: video, selected: true, preview: preview?(areas[i].id) ?? "",
                            duplicate: { duplicate(areas[i].id) }) {}
                    if areas[i].displayMode(store.style) == "custom" {
                        PlaceBox(area: $areas[i], video: video, fallback: areas[i].customPlaceDefault(store.style))
                    }
                }
            }
            .clipped()
        }
    }

    /// Hová kerüljön ennek a területnek a fordítása, és a saját hely beállítása.
    @ViewBuilder
    private func displayControls(_ i: Int) -> some View {
        let mode = Binding(get: { areas[i].displayMode(store.style) }, set: { value in
            areas[i].display = value
            if value == "custom" && areas[i].place == nil { areas[i].place = areas[i].customPlaceDefault(store.style) }
        })
        Picker("A fordítás helye", selection: mode) {
            Text("Ahol az angol szöveg van").tag("original")
            Text("Az olvasási dobozban").tag("area")
            Text("Saját helyen").tag("custom")
        }
        if areas[i].displayMode(store.style) == "custom" {
            placeSlider(i, "Vízszintes helyzet (közép)", \.x, 0...1)
            placeSlider(i, "Magasság a képen (alja)", \.y, 0.05...1)
            placeSlider(i, "Szélesség", \.width, 0.05...1)
            Text("A képen a szaggatott „Fordítás helye” dobozt húzással is mozgathatod.").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func placeSlider(_ i: Int, _ title: String, _ key: WritableKeyPath<DisplayPlace, Double>, _ range: ClosedRange<Double>) -> some View {
        let value = Binding(get: { (areas[i].place ?? areas[i].customPlaceDefault(store.style))[keyPath: key] },
                            set: { v in var p = areas[i].place ?? areas[i].customPlaceDefault(store.style); p[keyPath: key] = v; areas[i].place = p })
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(String(format: "%.1f%%", value.wrappedValue * 100)).foregroundStyle(.secondary).monospacedDigit()
                Stepper("", value: value, in: range, step: 0.0025).labelsHidden()
            }
            Slider(value: value, in: range)
        }
    }

    /// Saját betűméret ennél a területnél (a „Felirat megjelenése” betűméretéhez képest).
    private func areaFontScale(_ i: Int) -> some View {
        let value = Binding(get: { areas[i].fontScale ?? 1 }, set: { areas[i].fontScale = $0 })
        return VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Betűméret ennél a területnél")
                Spacer()
                Text("\(Int((value.wrappedValue * 100).rounded()))%").foregroundStyle(.secondary).monospacedDigit()
                Stepper("", value: value, in: 0.1...4, step: 0.01).labelsHidden()
            }
            Slider(value: value, in: 0.1...4)
        }
    }

    /// Másolat a területről (ugyanaz a fajta, méret és szín), közvetlenül alatta vagy fölötte, hogy máshová húzható legyen.
    private func duplicate(_ id: UUID) {
        guard let i = areas.firstIndex(where: { $0.id == id }) else { return }
        let source = areas[i]
        var copy = ReadArea(name: source.name + " (másolat)", kind: source.kind, region: source.region, enabled: true, follow: false)
        copy.color = source.color
        copy.fontScale = source.fontScale
        copy.coverWholeArea = source.coverWholeArea
        copy.darkBackgroundOnly = source.darkBackgroundOnly
        var r = source.region
        let below = r.y + r.height * 2 + 0.01 <= 1
        r.y = below ? r.y + r.height + 0.01 : max(0, r.y - r.height - 0.01)
        if !below && r.y == 0 { r.x = min(1 - r.width, r.x + 0.05) }
        copy.region = r.clamped
        areas.append(copy)
        selected = copy.id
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
                if let i = selectedIndex {
                    Section("Kijelölt terület") {
                        TextField("Név", text: $areas[i].name)
                        Picker("Fajta", selection: Binding(get: { areas[i].kind }, set: { kind in
                            if areas[i].color == areas[i].kind.defaultColor { areas[i].color = kind.defaultColor }
                            areas[i].kind = kind
                            if kind != .dialogue { areas[i].follow = false }
                        })) {
                            ForEach(ReadArea.Kind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                        }
                        Toggle("Bekapcsolva", isOn: $areas[i].enabled)
                        Toggle("Csak fekete hátterű szöveg (feliratháttér)", isOn: Binding(
                            get: { areas[i].darkBackgroundOnly ?? false },
                            set: { areas[i].darkBackgroundOnly = $0 }
                        ))
                        Toggle("Teljes olvasási terület takarása", isOn: Binding(
                            get: { areas[i].coverWholeArea ?? false },
                            set: { areas[i].coverWholeArea = $0 }
                        ))
                        areaFontScale(i)
                        displayControls(i)
                        ColorPicker("Szöveg színe", selection: colorBinding(i), supportsOpacity: false)
                        if areas[i].kind == .dialogue {
                            Toggle("Felirat helyének követése", isOn: $areas[i].follow)
                        }
                        fine("Bal szél", \.x, i)
                        fine("Felső szél", \.y, i)
                        fine("Szélesség", \.width, i)
                        fine("Magasság", \.height, i)
                        if let detect {
                            Button {
                                runDetection(detect, index: i)
                            } label: {
                                Label(detecting ? "Keresés…" : "Felirat automatikus megkeresése", systemImage: "viewfinder")
                            }
                            .disabled(detecting)
                        }
                        if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                        Button {
                            duplicate(areas[i].id)
                        } label: {
                            Label("Terület duplikálása", systemImage: "plus.square.on.square")
                        }
                        Button("Terület törlése", role: .destructive) { confirmDelete = true }
                    }
                }

                Section {
                    ForEach($areas) { $area in
                        HStack {
                            Image(systemName: area.kind.symbol).foregroundStyle(hexColor(area.color))
                            Text(area.name)
                                .fontWeight(area.id == selected ? .semibold : .regular)
                            Spacer()
                            Toggle("", isOn: $area.enabled).labelsHidden()
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { selected = area.id }
                        .listRowBackground(area.id == selected ? Color.accentColor.opacity(0.25) : Color.white.opacity(0.07))
                    }
                    .onMove { areas.move(fromOffsets: $0, toOffset: $1) }
                    Menu {
                        ForEach(ReadArea.Kind.allCases) { kind in
                            Button { add(kind) } label: { Label(kind.title, systemImage: kind.symbol) }
                        }
                    } label: {
                        Label("Új terület", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("Területek")
                } footer: {
                    Text("Koppints egy területre a képen vagy a listában. Húzással mozgatod, a sarkánál méretezed; a csúszkákkal pontosan beállíthatod. Minél szorosabb a terület, annál gyorsabb és pontosabb a felismerés.")
                }

                Section {
                    Button("Visszaállítás alapra", role: .destructive, action: reset)
                }
            }.listRowBackground(GlassRowBackground())
}
            .navigationTitle("Olvasási területek")
        .gsubForm()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kész", action: done).bold() } }
        }
    }

    private func fine(_ title: String, _ key: WritableKeyPath<ScreenRegion, Double>, _ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.footnote)
                Spacer()
                Text(String(format: "%.1f%%", areas[i].region[keyPath: key] * 100)).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { areas[i].region[keyPath: key] }, set: { value in
                var region = areas[i].region
                region[keyPath: key] = value
                areas[i].region = region.clamped
                areas[i].follow = false
            }), in: (key == \ScreenRegion.width ? 0.05 : key == \ScreenRegion.height ? 0.03 : 0)...1)
        }
    }

    private func colorBinding(_ i: Int) -> Binding<Color> {
        Binding(get: { hexColor(areas[i].color) }, set: { selected in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard UIColor(selected).getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
            areas[i].color = String(format: "%02x%02x%02x", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
        })
    }

    private func add(_ kind: ReadArea.Kind) {
        let count = areas.filter { $0.kind == kind }.count
        let area = ReadArea(name: count == 0 ? kind.title : "\(kind.title) \(count + 1)", kind: kind,
                            region: ScreenRegion(x: 0.35, y: 0.4, width: 0.3, height: 0.15))
        areas.append(area)
        selected = area.id
    }

    private func runDetection(_ detect: @escaping ([ScreenRegion]) async -> ScreenRegion?, index i: Int) {
        detecting = true
        note = "Keresem a szöveget, tartsd a képen a feliratot…"
        let id = areas[i].id
        let others = areas.filter { $0.enabled && $0.id != id }.map(\.region)
        Task {
            let found = await detect(others)
            detecting = false
            if let found, let index = areas.firstIndex(where: { $0.id == id }) {
                areas[index].region = found
                note = "Megvan, a terület a talált felirathoz igazodott."
            } else {
                note = "Nem találtam szöveget. Próbáld újra, amikor felirat látszik a képen."
            }
        }
    }
}

/// Egy terület a képen: húzással mozgatható, a jobb alsó sarkánál méretezhető.
private struct AreaBox: View {
    @Binding var area: ReadArea
    let video: CGRect
    let selected: Bool
    let preview: String
    var duplicate: (() -> Void)? = nil
    let select: () -> Void
    @State private var start: ScreenRegion?

    var body: some View {
        let r = area.region.clamped
        let frame = CGRect(x: video.minX + r.x * video.width, y: video.minY + r.y * video.height,
                           width: r.width * video.width, height: r.height * video.height)
        let color = hexColor(area.color)
        ZStack(alignment: .topLeading) {
            Rectangle()
                .strokeBorder(color, style: StrokeStyle(lineWidth: selected ? 2.5 : 1.5, dash: selected ? [] : [6, 4]))
                .background(color.opacity(selected ? 0.18 : 0.08))
                .contentShape(Rectangle())
                .onTapGesture(perform: select)
                // Nyomva tartva: duplikálás (máshová is be lehet tenni ugyanilyen területet).
                .contextMenu {
                    Button { duplicate?() } label: { Label("Duplikálás", systemImage: "plus.square.on.square") }
                }
                .gesture(DragGesture()
                    .onChanged { value in
                        let base = start ?? area.region
                        if start == nil { start = area.region }
                        area.follow = false
                        area.region = ScreenRegion(x: base.x + value.translation.width / video.width,
                                                   y: base.y + value.translation.height / video.height,
                                                   width: base.width, height: base.height).clamped
                    }
                    .onEnded { _ in start = nil }, including: selected ? .all : .subviews)
            HStack(spacing: 3) {
                Image(systemName: area.kind.symbol)
                Text(area.name)
            }
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.black)
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(color)
            .allowsHitTesting(false)
            if selected, !preview.isEmpty {
                Text(preview).font(.system(size: 10)).foregroundStyle(.white).lineLimit(2)
                    .padding(.horizontal, 4).background(.black.opacity(0.7))
                    .offset(y: 16)
                    .allowsHitTesting(false)
            }
            if selected {
                Circle()
                    .fill(color)
                    .frame(width: 28, height: 28)
                    .overlay(Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption2.bold()).foregroundStyle(.black))
                    .position(x: frame.width, y: frame.height)
                    .gesture(DragGesture()
                        .onChanged { value in
                            let base = start ?? area.region
                            if start == nil { start = area.region }
                            area.follow = false
                            area.region = ScreenRegion(x: base.x, y: base.y,
                                                       width: base.width + value.translation.width / video.width,
                                                       height: base.height + value.translation.height / video.height).clamped
                        }
                        .onEnded { _ in start = nil })
            }
        }
        .frame(width: frame.width, height: frame.height)
        .offset(x: frame.minX, y: frame.minY)
    }
}

/// A fordítás saját helye a képen: szaggatott doboz, húzással mozgatható.
private struct PlaceBox: View {
    @Binding var area: ReadArea
    let video: CGRect
    let fallback: DisplayPlace
    @State private var start: DisplayPlace?

    var body: some View {
        let p = area.place ?? fallback
        let height = video.height * 0.08
        let width = video.width * p.width
        let frame = CGRect(x: video.minX + video.width * p.x - width / 2, y: video.minY + video.height * p.y - height,
                           width: width, height: height)
        let color = hexColor(area.color)
        ZStack {
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                .background(Color.black.opacity(0.35))
            Text("Fordítás helye").font(.caption2.bold()).foregroundStyle(color)
        }
        .frame(width: frame.width, height: frame.height)
        .contentShape(Rectangle())
        .gesture(DragGesture()
            .onChanged { value in
                let base = start ?? p
                if start == nil { start = p }
                var moved = base
                moved.x = min(max(base.x + value.translation.width / video.width, 0), 1)
                moved.y = min(max(base.y + value.translation.height / video.height, 0.05), 1)
                area.place = moved
            }
            .onEnded { _ in start = nil })
        .offset(x: frame.minX, y: frame.minY)
    }
}
