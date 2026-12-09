import SwiftUI
import UIKit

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
                if !showEnglish {
                    ForEach(channels) { channel in
                        EnglishCover(channel: channel, video: video, box: style.box)
                    }
                }
                ForEach(channels) { channel in
                    ChannelLayer(channel: channel, video: video, style: style, showEnglish: showEnglish,
                                 canRetranslate: canRetranslate, edit: edit.map { e in { e(channel) } }) { retranslate(channel) }
                }
            }
        }
    }
}

private struct EnglishCover: View {
    @ObservedObject var channel: SubtitleChannel
    let video: CGRect
    let box: SubtitleStyle.Box

    var body: some View {
        if channel.area.enabled, !channel.hungarian.isEmpty {
            Path { path in
                for rect in channel.area.coverRects(for: channel.rows) {
                    path.addRect(CGRect(x: video.minX + rect.minX * video.width,
                                        y: video.minY + rect.minY * video.height,
                                        width: rect.width * video.width, height: rect.height * video.height))
                }
            }
            // A takarás a doboz színével, teljesen fedve (hogy az angol ne üssön át).
            .fill(box == .white ? Color.white : box == .gray ? Color(white: 0.3) : Color.black)
            .allowsHitTesting(false)
        }
    }
}

/// Egy terület magyar szövege.
private struct ChannelLayer: View {
    @ObservedObject var channel: SubtitleChannel
    let video: CGRect
    let style: SubtitleStyle
    let showEnglish: Bool
    let canRetranslate: Bool
    let edit: (() -> Void)?
    let retranslate: () -> Void

    var body: some View {
        if channel.area.enabled, !channel.hungarian.isEmpty || channel.error != nil
            || (showEnglish && !channel.english.isEmpty)
            || (style.showPrevious && !channel.previous.isEmpty && !channel.english.isEmpty) {
            let scale = channel.kind == .dialogue || channel.kind == .objective ? 1.0 : 0.8
            let place = layout()
            let fallback: CGFloat = max(1, video.height * 0.038 * CGFloat(style.fontScale) * CGFloat(scale) * CGFloat(channel.area.fontScale ?? 1))
            let fontSize: CGFloat = place.font ?? fallback
            let dw = CGFloat(style.boxWidthAdjust) * video.width, dh = CGFloat(style.boxHeightAdjust) * video.height
            let minSize = place.cover.map { CGSize(width: max(0, $0.width + dw), height: max(0, $0.height + dh)) }
            ChannelBubble(channel: channel, color: hexColor(channel.area.color), fontSize: fontSize, style: style,
                          showEnglish: showEnglish, canRetranslate: canRetranslate,
                          minSize: minSize, extraPad: minSize == nil ? CGSize(width: dw / 2, height: dh / 2) : .zero,
                          retranslate: retranslate)
                .onTapGesture { if !channel.handled.isEmpty { edit?() } }
                .frame(width: max(10, place.frame.width + dw), height: max(place.frame.maxY + dh / 2, 1), alignment: .bottom)
                .offset(x: place.frame.minX - dw / 2 + CGFloat(style.boxOffsetX) * video.width,
                        y: CGFloat(style.boxOffsetY) * video.height)
        }
    }

    /// Hová kerüljön a doboz: a tároló (szélesség, alsó él) és a letakarandó angol szöveg helye.
    private func layout() -> (frame: CGRect, cover: CGRect?, font: CGFloat?) {
        let fitted = fittedLayout()
        if let fitted { return fitted }
        let plain = plainLayout()
        return (plain.frame, plain.cover, nil)
    }

    /// Az eredeti angol felirathoz igazított elrendezés: a magyar szöveg ugyanakkora betűkkel, ugyanabban a sávban,
    /// legfeljebb eggyel több sorban, és ha így sem fér el, a betű kicsit kisebb lesz (legfeljebb 60%-ig).
    private func fittedLayout() -> (frame: CGRect, cover: CGRect?, font: CGFloat?)? {
        guard style.matchOriginal, !channel.area.usesCustomPlace(style),
              let box = channel.box, let lineHeight = channel.lineHeight, lineHeight > 0, !channel.hungarian.isEmpty else { return nil }
        let area = channel.area.region.rect
        let cover = CGRect(x: video.minX + (box.minX - 0.006) * video.width,
                           y: video.minY + (box.minY - 0.005) * video.height,
                           width: (box.width + 0.012) * video.width,
                           height: (box.height + 0.010) * video.height)
        let base: CGFloat = max(1, CGFloat(lineHeight) * video.height * 0.92 * CGFloat(style.fontScale) * CGFloat(channel.area.fontScale ?? 1))
        let pad = max(3, base * 0.4)
        // Kicsit szélesebb is lehet az angolnál (a magyar általában hosszabb), de a területen belül marad.
        let textWidth = max(10, min(max(cover.width, min(cover.width * 1.25, area.width * video.width)), video.width) - pad * 2)
        let font = Self.fit(channel.hungarian, base: base, width: textWidth, maxLines: channel.lineCount + 1, bold: style.bold)
        let width = textWidth + pad * 2
        let left = min(max(cover.midX - width / 2, video.minX), video.maxX - width)
        return (CGRect(x: left, y: 0, width: width, height: min(cover.maxY, video.maxY)), showEnglish ? nil : cover, font)
    }

    static func fit(_ text: String, base: CGFloat, width: CGFloat, maxLines: Int, bold: Bool) -> CGFloat {
        let minimum = base * 0.6
        var size = base
        while size > minimum {
            let font = UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular)
            let height = (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                         options: [.usesLineFragmentOrigin], attributes: [.font: font], context: nil).height
            if height <= font.lineHeight * CGFloat(maxLines) + 1 { break }
            size *= 0.95
        }
        return max(size, minimum)
    }

    private func plainLayout() -> (frame: CGRect, cover: CGRect?) {
        if channel.area.displayMode(style) == "area" {
            // Pontosan az olvasási dobozban: a doboz kitölti a területet, a szöveg benne középen.
            let r = channel.area.region.rect
            let cover = CGRect(x: video.minX + r.minX * video.width, y: video.minY + r.minY * video.height,
                               width: r.width * video.width, height: r.height * video.height)
            return (CGRect(x: cover.minX, y: 0, width: cover.width, height: cover.maxY), cover)
        }
        if let place = channel.area.customPlace(style) {
            let width = video.width * place.width
            let bottom = video.minY + video.height * place.y + video.height * 0.04
            let center = video.minX + video.width * place.x
            let left = min(max(center - width / 2, video.minX), video.maxX - width)
            return (CGRect(x: left, y: 0, width: width, height: bottom), nil)
        }
        let area = channel.area.region.rect
        let box = channel.box ?? CGRect(x: area.minX + area.width * 0.2, y: area.maxY - 0.05, width: area.width * 0.6, height: 0.04)
        // Szoros takarás: csak egy hajszállal nagyobb az angol szövegnél.
        let cover = CGRect(x: video.minX + (box.minX - 0.006) * video.width,
                           y: video.minY + (box.minY - 0.005) * video.height,
                           width: (box.width + 0.012) * video.width,
                           height: (box.height + 0.010) * video.height)
        // A magyar szöveg általában hosszabb: a doboz szélesedhet, de nem lóg ki a képből.
        let width = min(max(cover.width * 1.6, area.width * video.width, cover.width), video.width)
        let left = min(max(cover.midX - width / 2, video.minX), video.maxX - width)
        return (CGRect(x: left, y: 0, width: width, height: min(cover.maxY, video.maxY)), showEnglish ? nil : cover)
    }
}

struct ChannelBubble: View {
    @ObservedObject var channel: SubtitleChannel
    let color: Color
    let fontSize: CGFloat
    let style: SubtitleStyle
    let showEnglish: Bool
    let canRetranslate: Bool
    /// Ekkora legyen legalább a doboz (hogy letakarja az angol szöveget).
    var minSize: CGSize? = nil
    /// A dobozhoz adott plusz belső margó (ha nem az angolt takarja).
    var extraPad: CGSize = .zero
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
        guard !speaker.isEmpty else { return Text(line) }
        // A játékban látott szín (pl. Lucia neve kékkel), ha van; különben a kapcsolható saját színek.
        if let original = channel.speakerColor { return Text(speaker).foregroundColor(hexColor(original)) + Text(rest) }
        guard style.speakerColors else { return Text(line) }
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
                        .lineSpacing(max(0, CGFloat(style.lineSpacing - 1) * fontSize))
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
        .padding(.horizontal, max(0, max(3, fontSize * 0.4) * CGFloat(style.paddingScale) + extraPad.width))
        .padding(.vertical, max(0, max(1, fontSize * 0.15) * CGFloat(style.paddingScale) + extraPad.height))
        .frame(minWidth: minSize?.width, minHeight: minSize?.height)
        .background(boxColor.opacity(style.backgroundOpacity),
                    in: RoundedRectangle(cornerRadius: CGFloat(style.cornerRadius)))
        .animation(.easeOut(duration: 0.12), value: channel.hungarian)
    }
}

