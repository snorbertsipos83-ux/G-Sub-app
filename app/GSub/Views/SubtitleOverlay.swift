import SwiftUI

/// A 16:9-es játékkép helye a képernyőn (a videó „aspect fit” módban jelenik meg).
func videoRect(in size: CGSize) -> CGRect {
    guard size.width > 0, size.height > 0 else { return .zero }
    let aspect: CGFloat = 16 / 9
    if size.width / size.height > aspect {
        let w = size.height * aspect
        return CGRect(x: (size.width - w) / 2, y: 0, width: w, height: size.height)
    }
    let h = size.width / aspect
    return CGRect(x: 0, y: (size.height - h) / 2, width: size.width, height: h)
}

func hexColor(_ value: String) -> Color {
    let rgb = UInt32(value, radix: 16) ?? 0xffffff
    return Color(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
}

/// A magyar feliratok a képen: az eredeti angol szöveg helyén (vagy a beállított helyen).
struct SubtitleOverlay: View {
    @ObservedObject var dialogue: SubtitleChannel
    @ObservedObject var objective: SubtitleChannel
    let style: SubtitleStyle
    let showEnglish: Bool
    let objectiveEnabled: Bool
    let objectiveRegion: ScreenRegion
    let canRetranslate: Bool
    let retranslate: (SubtitleChannel) -> Void

    var body: some View {
        GeometryReader { geometry in
            let video = videoRect(in: geometry.size)
            ZStack(alignment: .topLeading) {
                cover(dialogue, in: video)
                if objectiveEnabled { cover(objective, in: video) }
                place(dialogue, in: video, color: hexColor(style.dialogueColor), custom: style.placement == .custom)
                if objectiveEnabled {
                    place(objective, in: video, color: hexColor(style.objectiveColor), custom: false)
                }
            }
        }
        .allowsHitTesting(true)
    }

    /// Letakarja az eredeti angol szöveget, amíg a magyar látszik.
    @ViewBuilder
    private func cover(_ channel: SubtitleChannel, in video: CGRect) -> some View {
        if let box = channel.box, !channel.hungarian.isEmpty, !showEnglish {
            let r = CGRect(x: video.minX + (box.minX - 0.01) * video.width,
                           y: video.minY + (box.minY - 0.008) * video.height,
                           width: (box.width + 0.02) * video.width,
                           height: (box.height + 0.016) * video.height)
            Rectangle()
                .fill(.black.opacity(max(style.backgroundOpacity, 0.85)))
                .frame(width: r.width, height: r.height)
                .offset(x: r.minX, y: r.minY)
        }
    }

    @ViewBuilder
    private func place(_ channel: SubtitleChannel, in video: CGRect, color: Color, custom: Bool) -> some View {
        if !channel.isEmpty {
            let fontSize = max(11, video.height * 0.038 * style.fontScale)
            let frame = layout(channel, in: video, custom: custom)
            ChannelBubble(channel: channel, color: color, fontSize: fontSize, style: style,
                          showEnglish: showEnglish, canRetranslate: canRetranslate) { retranslate(channel) }
                .frame(width: frame.width, height: max(frame.maxY, 1), alignment: .bottom)
                .offset(x: frame.minX, y: 0)
        }
    }

    /// Hová kerüljön a felirat: szélesség és az alsó széle (a felirat felfelé nő).
    private func layout(_ channel: SubtitleChannel, in video: CGRect, custom: Bool) -> CGRect {
        if custom {
            let width = video.width * style.width
            let bottom = video.minY + video.height * style.verticalPosition + video.height * 0.04
            let center = video.minX + video.width * style.horizontalPosition
            let left = min(max(center - width / 2, video.minX), video.maxX - width)
            return CGRect(x: left, y: 0, width: width, height: bottom)
        }
        let fallback: CGRect = {
            let r = channel.kind == .objective ? objectiveRegion.clamped : ScreenRegion.dialogueDefault
            return CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
        }()
        let box = channel.box ?? fallback
        // A magyar szöveg általában hosszabb: legyen bőven hely.
        let widthRatio = min(max(box.width * 1.25 + 0.06, 0.5), 0.96)
        let width = video.width * widthRatio
        let centerX = video.minX + box.midX * video.width
        let left = min(max(centerX - width / 2, video.minX), video.maxX - width)
        let bottom = video.minY + (box.maxY + 0.012) * video.height
        return CGRect(x: left, y: 0, width: width, height: bottom)
    }
}

/// Egy sáv magyar szövege, újrafordító gombbal.
struct ChannelBubble: View {
    @ObservedObject var channel: SubtitleChannel
    let color: Color
    let fontSize: CGFloat
    let style: SubtitleStyle
    let showEnglish: Bool
    let canRetranslate: Bool
    let retranslate: () -> Void

    private var textColor: Color { style.box == .white && style.backgroundOpacity > 0.3 ? .black : color }
    private var boxColor: Color {
        switch style.box {
        case .black: return .black
        case .gray: return Color(white: 0.3)
        case .white: return .white
        }
    }

    /// A beszélő neve ("Lucia: ...") mindig ugyanazzal a színnel, ha be van kapcsolva.
    private func styled(_ line: String) -> Text {
        let (speaker, rest) = TextMatch.splitSpeaker(line)
        guard style.speakerColors, !speaker.isEmpty else { return Text(line) }
        let palette: [Color] = [.cyan, .orange, .green, .pink, .mint, .purple, .yellow, .teal]
        let hash = speaker.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
        return Text(speaker).foregroundColor(palette[hash % palette.count]) + Text(rest)
    }

    var body: some View {
        VStack(spacing: 3) {
            if style.showPrevious, !channel.previous.isEmpty, channel.previous != channel.hungarian {
                styled(channel.previous)
                    .font(.system(size: max(10, fontSize * 0.8)))
                    .foregroundColor(textColor.opacity(0.5))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            if !channel.hungarian.isEmpty {
                HStack(alignment: .center, spacing: 8) {
                    styled(channel.hungarian)
                        .font(.system(size: fontSize, weight: style.bold ? .semibold : .regular))
                        .foregroundColor(textColor)
                        .shadow(color: style.box == .white ? .clear : .black, radius: 1, y: 1)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if canRetranslate {
                        Button(action: retranslate) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: max(12, fontSize * 0.7), weight: .semibold))
                        }
                        .tint(.white.opacity(0.75))
                        .disabled(channel.translating)
                        .accessibilityLabel("Újrafordítás MI-vel")
                    }
                }
            } else if channel.translating {
                HStack(spacing: 6) {
                    ProgressView().tint(.white).scaleEffect(0.8)
                    Text("Fordítás…").font(.system(size: max(11, fontSize * 0.7))).foregroundStyle(.white.opacity(0.85))
                }
            }
            if !channel.english.isEmpty && (showEnglish || (channel.hungarian.isEmpty && !channel.translating)) {
                Text(channel.english)
                    .font(.system(size: channel.hungarian.isEmpty ? fontSize : max(10, fontSize * 0.6)))
                    .foregroundStyle(.white.opacity(channel.hungarian.isEmpty ? 1 : 0.7))
                    .multilineTextAlignment(.center)
            }
            if let error = channel.error {
                Text(error).font(.caption2).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(boxColor.opacity(channel.hungarian.isEmpty && !channel.translating ? 0 : style.backgroundOpacity),
                    in: RoundedRectangle(cornerRadius: 6))
        .animation(.easeOut(duration: 0.12), value: channel.hungarian)
    }
}

/// A két sáv beállítása ujjal: húzással mozgatod, a jobb alsó saroknál átméretezed.
struct RegionEditor: View {
    @Binding var dialogue: ScreenRegion
    @Binding var objective: ScreenRegion
    @Binding var objectiveEnabled: Bool
    @Binding var autoTrack: Bool
    @ObservedObject var dialogueText: SubtitleChannel
    @ObservedObject var objectiveText: SubtitleChannel
    let detect: () async -> RegionDetector.Result
    let reset: () -> Void
    let done: () -> Void
    @State private var detecting = false
    @State private var note: String?

    var body: some View {
        GeometryReader { geometry in
            let video = videoRect(in: geometry.size)
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.25).allowsHitTesting(false)
                RegionBox(region: $dialogue, video: video, color: .cyan, title: "Felirat", preview: dialogueText.english)
                if objectiveEnabled {
                    RegionBox(region: $objective, video: video, color: .yellow, title: "Feladat (fix)", preview: objectiveText.english)
                }
                toolbar
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
            }
        }
    }

    private var toolbar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    runDetection()
                } label: {
                    Label(detecting ? "Keresés…" : "Automatikus", systemImage: "viewfinder")
                }
                .disabled(detecting)
                Button(action: reset) {
                    Label("Alap", systemImage: "arrow.counterclockwise")
                }
                Button("Kész", action: done).bold()
            }
            .buttonStyle(.borderedProminent)
            .tint(.black.opacity(0.7))
            HStack(spacing: 14) {
                Toggle("Feladat sáv", isOn: $objectiveEnabled)
                Toggle("Felirat követése", isOn: $autoTrack)
            }
            .toggleStyle(.button)
            .tint(.cyan)
            .font(.footnote)
            Text(note ?? "Húzd a sávot oda, ahol a játék kiírja a szöveget. A jobb alsó sarkánál méretezed. Az „Automatikus” megkeresi, amíg felirat látszik.")
                .font(.caption)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(8)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 40)
        }
    }

    private func runDetection() {
        detecting = true
        note = "Keresem a szöveget, tartsd a képen a feliratot…"
        Task {
            let result = await detect()
            detecting = false
            if let d = result.dialogue { dialogue = d }
            if let o = result.objective, objectiveEnabled { objective = o }
            note = result.dialogue == nil
                ? "Nem találtam feliratot. Próbáld újra, amikor szöveg látszik a képen."
                : (result.objective == nil ? "Megvan a felirat sávja." : "Megvan a felirat és a feladat sávja.")
        }
    }
}

private struct RegionBox: View {
    @Binding var region: ScreenRegion
    let video: CGRect
    let color: Color
    let title: String
    let preview: String
    @State private var start: ScreenRegion?

    var body: some View {
        let r = region.clamped
        let frame = CGRect(x: video.minX + r.x * video.width, y: video.minY + r.y * video.height,
                           width: r.width * video.width, height: r.height * video.height)
        ZStack(alignment: .topLeading) {
            Rectangle()
                .strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .background(color.opacity(0.12))
                .contentShape(Rectangle())
                .gesture(DragGesture()
                    .onChanged { value in
                        let base = start ?? region
                        if start == nil { start = region }
                        region = ScreenRegion(x: base.x + value.translation.width / video.width,
                                              y: base.y + value.translation.height / video.height,
                                              width: base.width, height: base.height).clamped
                    }
                    .onEnded { _ in start = nil })
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption2.bold()).foregroundStyle(.black)
                    .padding(.horizontal, 4).background(color)
                if !preview.isEmpty {
                    Text(preview).font(.caption2).foregroundStyle(.white).lineLimit(2)
                        .padding(.horizontal, 4).background(.black.opacity(0.6))
                }
            }
            .offset(y: -2)
            .allowsHitTesting(false)
            Circle()
                .fill(color)
                .frame(width: 26, height: 26)
                .overlay(Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption2.bold()).foregroundStyle(.black))
                .position(x: frame.width, y: frame.height)
                .gesture(DragGesture()
                    .onChanged { value in
                        let base = start ?? region
                        if start == nil { start = region }
                        region = ScreenRegion(x: base.x, y: base.y,
                                              width: base.width + value.translation.width / video.width,
                                              height: base.height + value.translation.height / video.height).clamped
                    }
                    .onEnded { _ in start = nil })
        }
        .frame(width: frame.width, height: frame.height)
        .offset(x: frame.minX, y: frame.minY)
    }
}
