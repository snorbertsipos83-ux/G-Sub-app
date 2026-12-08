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

extension ScreenRegion {
    var rect: CGRect { let r = clamped; return CGRect(x: r.x, y: r.y, width: r.width, height: r.height) }
}

/// A magyar szövegek a képen: minden terület a saját eredeti szövegének helyén
/// (a párbeszéd kérésre a beállított helyen).
struct SubtitleOverlay: View {
    let channels: [SubtitleChannel]
    let style: SubtitleStyle
    let showEnglish: Bool
    let canRetranslate: Bool
    var edit: ((SubtitleChannel) -> Void)? = nil
    let retranslate: (SubtitleChannel) -> Void

    var body: some View {
        GeometryReader { geometry in
            let video = videoRect(in: geometry.size)
            ZStack(alignment: .topLeading) {
                ForEach(channels) { channel in
                    ChannelLayer(channel: channel, video: video, style: style, showEnglish: showEnglish,
                                 canRetranslate: canRetranslate, edit: edit.map { e in { e(channel) } }) { retranslate(channel) }
                }
            }
        }
    }
}

/// Egy terület magyar szövege a megfelelő helyen, alatta az eredeti angol letakarásával.
private struct ChannelLayer: View {
    @ObservedObject var channel: SubtitleChannel
    let video: CGRect
    let style: SubtitleStyle
    let showEnglish: Bool
    let canRetranslate: Bool
    let edit: (() -> Void)?
    let retranslate: () -> Void

    var body: some View {
        if channel.area.enabled {
            ZStack(alignment: .topLeading) {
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
                if !channel.isEmpty || (style.showPrevious && !channel.previous.isEmpty) {
                    let scale = channel.kind == .dialogue || channel.kind == .objective ? 1.0 : 0.8
                    let fontSize = max(1, video.height * 0.038 * style.fontScale * scale)
                    let frame = layout()
                    ChannelBubble(channel: channel, color: hexColor(channel.area.color), fontSize: fontSize, style: style,
                                  showEnglish: showEnglish, canRetranslate: canRetranslate, retranslate: retranslate)
                        .onTapGesture { if !channel.handled.isEmpty { edit?() } }
                        .frame(width: frame.width, height: max(frame.maxY, 1), alignment: .bottom)
                        .offset(x: frame.minX, y: 0)
                }
            }
        }
    }

    /// Szélesség és az alsó él helye (a szöveg felfelé nő).
    private func layout() -> CGRect {
        if channel.kind == .dialogue && style.placement == .custom {
            let width = video.width * style.width
            let bottom = video.minY + video.height * style.verticalPosition + video.height * 0.04
            let center = video.minX + video.width * style.horizontalPosition
            let left = min(max(center - width / 2, video.minX), video.maxX - width)
            return CGRect(x: left, y: 0, width: width, height: bottom)
        }
        let area = channel.area.region.rect
        let box = channel.box ?? CGRect(x: area.minX, y: area.maxY - 0.05, width: area.width, height: 0.05)
        // A magyar szöveg általában hosszabb: legyen hely, de a területnél ne nagyon legyen szélesebb.
        let widthRatio = min(max(box.width * 1.25 + 0.06, min(area.width, 0.5)), max(area.width + 0.1, 0.3), 0.96)
        let width = video.width * widthRatio
        let centerX = video.minX + box.midX * video.width
        let left = min(max(centerX - width / 2, video.minX), video.maxX - width)
        let bottom = video.minY + (box.maxY + 0.012) * video.height
        return CGRect(x: left, y: 0, width: width, height: bottom)
    }
}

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
                    .font(.system(size: max(1, fontSize * 0.8)))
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
                                .font(.system(size: max(8, fontSize * 0.7), weight: .semibold))
                        }
                        .tint(.white.opacity(0.75))
                        .disabled(channel.translating)
                        .accessibilityLabel("Újrafordítás MI-vel")
                    }
                }
            } else if channel.translating {
                HStack(spacing: 6) {
                    ProgressView().tint(textColor).scaleEffect(0.8)
                    Text("Fordítás…").font(.system(size: max(6, fontSize * 0.7))).foregroundColor(textColor.opacity(0.85))
                }
            }
            if !channel.english.isEmpty && (showEnglish || (channel.hungarian.isEmpty && !channel.translating)) {
                Text(channel.english)
                    .font(.system(size: channel.hungarian.isEmpty ? fontSize : max(1, fontSize * 0.6)))
                    .foregroundColor(textColor.opacity(channel.hungarian.isEmpty ? 1 : 0.7))
                    .multilineTextAlignment(.center)
            }
            if let error = channel.error {
                Text(error).font(.caption2).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, max(3, fontSize * 0.5)).padding(.vertical, max(1, fontSize * 0.25))
        // A doboz minden kiírt szöveg mögött ott van (akkor is, ha még csak az angol látszik).
        .background(boxColor.opacity(style.backgroundOpacity), in: RoundedRectangle(cornerRadius: 6))
        .animation(.easeOut(duration: 0.12), value: channel.hungarian)
    }
}

