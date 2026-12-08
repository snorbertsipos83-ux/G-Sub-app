import SwiftUI
import AVFoundation

/// A játék képe és alatta a kiolvasott felirat.
struct StreamView: View {
    let console: SavedConsole
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = StreamController()
    @State private var loginPin = ""

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoLayerView(layer: controller.displayLayer).ignoresSafeArea()

            VStack {
                HStack {
                    statusBadge
                    Spacer()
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
                if !controller.englishText.isEmpty {
                    Text(controller.englishText)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
                        .padding(.bottom, 24).padding(.horizontal)
                }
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
        case .streaming: text = console.name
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
        controller.start(console: console, accountId: account, fullHD: store.fullHD)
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
