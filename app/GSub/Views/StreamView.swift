import SwiftUI
import AVFoundation

/// A játék képe és alatta a kiolvasott felirat.
struct StreamView: View {
    let console: SavedConsole
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: GameLibrary
    @EnvironmentObject private var tv: TVLink
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = StreamController()
    @State private var loginPin = ""
    @State private var editingAreas = false
    @State private var editingStyle = false
    @State private var showCorrections = false
    @State private var correctionStart: StreamController.HistoryItem?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoLayerView(layer: controller.displayLayer).ignoresSafeArea()

            SubtitleOverlay(channels: controller.channels, style: store.style, showEnglish: store.showEnglish,
                            canRetranslate: controller.canUseAI,
                            edit: { channel in
                                correctionStart = controller.history.last { $0.en == channel.handled }
                                    ?? StreamController.HistoryItem(en: channel.handled, hu: channel.hungarian,
                                                                    kind: channel.kind, source: channel.source)
                                showCorrections = true
                            }) { controller.retranslate($0) }
                .ignoresSafeArea()

            VStack {
                HStack(spacing: 14) {
                    statusBadge
                    Spacer()
                    Button {
                        editingAreas = true
                    } label: {
                        Image(systemName: "rectangle.dashed").font(.title3).frame(width: 26, height: 26).glassCircle()
                    }
                    .accessibilityLabel("Olvasási területek")
                    if store.backgroundEnabled && controller.pictureInPictureSupported {
                        Button {
                            controller.startPictureInPicture()
                        } label: {
                            Image(systemName: "pip.enter").font(.title3).frame(width: 26, height: 26).glassCircle()
                        }
                        .accessibilityLabel("Kép a képben")
                    }
                    Button {
                        correctionStart = nil
                        showCorrections = true
                    } label: {
                        Image(systemName: "pencil.line").font(.title3).frame(width: 26, height: 26).glassCircle()
                    }
                    .accessibilityLabel("Fordítás javítása")
                    Button {
                        editingStyle = true
                    } label: {
                        Image(systemName: "textformat.size").font(.title3).frame(width: 26, height: 26).glassCircle()
                    }
                    .accessibilityLabel("Felirat megjelenése")
                    Button {
                        controller.stop()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark").font(.title3.weight(.semibold)).frame(width: 26, height: 26).glassCircle()
                    }
                    .accessibilityLabel("Kapcsolat bontása")
                }
                .tint(.white)
                .padding()
                Spacer()
            }

            if controller.phase == .ended {
                VStack(spacing: 16) {
                    Text(controller.message ?? "A kapcsolat megszakadt.")
                        .foregroundStyle(.white).multilineTextAlignment(.center)
                    HStack {
                        Button("Újra") { connect() }.glassProminentButton()
                        Button("Bezárás") { dismiss() }.glassButton()
                    }
                }
                .padding(24)
                .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 16))
                .padding()
            }
        }
        .statusBarHidden()
        .onAppear(perform: connect)
        .onChange(of: store.areas) { controller.setAreas($0) }
        .onChange(of: store.style.holdSeconds) { controller.holdSeconds = $0 }
        .onChange(of: store.showEnglish) { controller.showEnglish = $0 }
        .onChange(of: store.style) { style in
            controller.tvStyle = style
            controller.sendToTV()
        }
        .onChange(of: editingAreas) { controller.followPaused = $0 }
        .onDisappear { controller.stop() }
        // Területek beállítása élő képen; a fordítás közben is fut, így azonnal látszik a hatása.
        .fullScreenCover(isPresented: $editingAreas) {
            AreaEditorView(areas: $store.areas,
                           liveImage: { await controller.latestImage() },
                           preview: { id in controller.channels.first { $0.id == id }?.english ?? "" },
                           detect: { await controller.detectRegion(excluding: $0) },
                           reset: {
                               let name = library.games.first { $0.id == store.selectedGameId }?.name
                               store.resetAreas(gameName: name)
                           },
                           done: { editingAreas = false })
        }
        .sheet(isPresented: $showCorrections) {
            CorrectionView(controller: controller, initial: correctionStart)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $editingStyle) {
            NavigationStack {
                SubtitleStyleView(liveImage: { await controller.latestImage() })
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Kész") { editingStyle = false } } }
            }
            .environmentObject(store)
            .environmentObject(library)
            .environmentObject(tv)
            .presentationDetents([.medium, .large])
        }
        .alert("A konzol PIN-kódot kér", isPresented: Binding(get: { controller.phase == .needsPin }, set: { _ in })) {
            TextField("PIN-kód", text: $loginPin).keyboardType(.numberPad)
            Button("Küldés") { controller.sendPin(loginPin); loginPin = "" }
            Button("Mégse", role: .cancel) { controller.stop(); dismiss() }
        } message: {
            Text(controller.message ?? "Add meg a Remote Play bejelentkezési PIN-kódot.")
        }
    }

    private var statusBadge: some View {
        let text: String
        switch controller.phase {
        case .idle, .connecting: text = "Kapcsolódás…"
        case .connected: text = "Kapcsolódva, kép betöltése…"
        case .streaming:
            let game = library.games.first { $0.id == store.selectedGameId }?.name
            text = game.map { "\($0) · \(controller.knowledgeCount) felirat" } ?? console.name
        case .needsPin: text = "PIN-kód szükséges"
        case .ended: text = "Leállt"
        }
        return Text(text)
            .font(.footnote.weight(.medium))
            .foregroundStyle(.white)
            .glassCapsule()
    }

    private func connect() {
        guard let account = store.accountId else { return }
        let game = library.games.first { $0.id == store.selectedGameId }
        if let game { store.applyPresetIfNeeded(for: game) }
        controller.setAreas(store.areas)
        controller.holdSeconds = store.style.holdSeconds
        controller.backgroundEnabled = store.backgroundEnabled
        controller.tv = tv
        controller.tvStyle = store.style
        controller.showEnglish = store.showEnglish
        controller.onAreaMoved = { moved in
            if let i = store.areas.firstIndex(where: { $0.id == moved.id }) { store.areas[i] = moved }
        }
        let voiceKey = Keychain.get("elevenlabs")
        controller.narrator = store.voiceEnabled && !voiceKey.isEmpty && !store.voiceId.isEmpty
            ? Narrator(apiKey: voiceKey, voice: store.voiceId, voices: store.voiceList.map(\.id), perSpeaker: store.voicePerSpeaker)
            : nil
        controller.start(console: console, accountId: account, fullHD: store.fullHD,
                         game: game, library: library, ai: store.aiEnabled ? store.aiSettings : nil)
    }
}

/// UIView, amelynek a rétege maga a videóréteg.
struct VideoLayerView: UIViewRepresentable {
    let layer: AVSampleBufferDisplayLayer

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.backgroundColor = .black
        view.videoLayer = layer
        return view
    }

    func updateUIView(_ uiView: HostView, context: Context) {}

    final class HostView: UIView {
        var videoLayer: AVSampleBufferDisplayLayer? {
            didSet {
                oldValue?.removeFromSuperlayer()
                if let videoLayer { layer.addSublayer(videoLayer) }
                setNeedsLayout()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            videoLayer?.frame = bounds
            CATransaction.commit()
        }
    }
}
