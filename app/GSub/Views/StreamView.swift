import SwiftUI
import AVFoundation

/// A játék képe és alatta a kiolvasott felirat.
struct StreamView: View {
    let console: SavedConsole
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var library: GameLibrary
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = StreamController()
    @State private var loginPin = ""
    @State private var editingRegions = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoLayerView(layer: controller.displayLayer).ignoresSafeArea()

            if !editingRegions {
                SubtitleOverlay(dialogue: controller.dialogue, objective: controller.objective,
                                style: store.style, showEnglish: store.showEnglish,
                                objectiveEnabled: store.objectiveEnabled, objectiveRegion: store.objectiveRegion,
                                canRetranslate: controller.canUseAI) { controller.retranslate($0) }
                    .ignoresSafeArea()
            }

            VStack {
                HStack {
                    statusBadge
                    Spacer()
                    Button {
                        editingRegions.toggle()
                    } label: {
                        Image(systemName: editingRegions ? "checkmark.circle.fill" : "rectangle.dashed")
                            .font(.title2)
                    }
                    .tint(.white)
                    .accessibilityLabel(editingRegions ? "Sávok beállítása kész" : "Sávok beállítása")
                    Button {
                        controller.stop()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.title).symbolRenderingMode(.hierarchical)
                    }
                    .tint(.white)
                    .accessibilityLabel("Kapcsolat bontása")
                }
                .padding()
                Spacer()
            }

            if editingRegions {
                RegionEditor(dialogue: $store.dialogueRegion, objective: $store.objectiveRegion,
                             objectiveEnabled: $store.objectiveEnabled, autoTrack: $store.autoTrack,
                             dialogueText: controller.dialogue, objectiveText: controller.objective,
                             detect: { await controller.detectRegionsNow() },
                             reset: {
                                 let name = library.games.first { $0.id == store.selectedGameId }?.name
                                 store.resetRegions(gameName: name)
                             },
                             done: { editingRegions = false })
                    .ignoresSafeArea()
            }

            if controller.phase == .ended {
                VStack(spacing: 16) {
                    Text(controller.message ?? "A kapcsolat megszakadt.")
                        .foregroundStyle(.white).multilineTextAlignment(.center)
                    HStack {
                        Button("Újra") { connect() }.buttonStyle(.borderedProminent)
                        Button("Bezárás") { dismiss() }.buttonStyle(.bordered).tint(.white)
                    }
                }
                .padding(24)
                .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 16))
                .padding()
            }
        }
        .statusBarHidden()
        .onAppear(perform: connect)
        .onChange(of: store.dialogueRegion) { controller.dialogueRegion = $0 }
        .onChange(of: store.objectiveRegion) { controller.objectiveRegion = $0 }
        .onChange(of: store.objectiveEnabled) { controller.objectiveEnabled = $0 }
        .onChange(of: store.autoTrack) { controller.autoTrack = $0 }
        .onChange(of: store.style.holdSeconds) { controller.holdSeconds = $0 }
        .onChange(of: editingRegions) { editing in
            // Beállítás közben ne mozgassa a sávot az automatikus követés.
            controller.autoTrack = !editing && store.autoTrack
        }
        .onDisappear { controller.stop() }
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
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.black.opacity(0.6), in: Capsule())
    }

    private func connect() {
        guard let account = store.accountId else { return }
        let game = library.games.first { $0.id == store.selectedGameId }
        controller.dialogueRegion = store.dialogueRegion
        controller.objectiveRegion = store.objectiveRegion
        controller.objectiveEnabled = store.objectiveEnabled
        controller.autoTrack = store.autoTrack
        controller.holdSeconds = store.style.holdSeconds
        controller.onRegionsChanged = { dialogue, _ in
            if let dialogue { store.dialogueRegion = dialogue }
        }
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
