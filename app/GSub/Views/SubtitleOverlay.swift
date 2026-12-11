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

/// Egy zóna betűtípusa.
func zoneFont(_ design: String, size: CGFloat, bold: Bool) -> Font {
    let d: Font.Design
    switch design {
    case "rounded": d = .rounded
    case "serif": d = .serif
    case "mono": d = .monospaced
    default: d = .default
    }
    return .system(size: size, weight: bold ? .bold : .regular, design: d)
}

/// Ugyanez UIKit-betűként (méréshez és a kép-a-képben ráégetéshez).
func zoneUIFont(_ design: String, size: CGFloat, bold: Bool) -> UIFont {
    var descriptor = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular).fontDescriptor
    switch design {
    case "rounded": descriptor = descriptor.withDesign(.rounded) ?? descriptor
    case "serif": descriptor = descriptor.withDesign(.serif) ?? descriptor
    case "mono": descriptor = descriptor.withDesign(.monospaced) ?? descriptor
    default: break
    }
    return UIFont(descriptor: descriptor, size: size)
}

/// A betűtípusok a választóhoz.
let zoneFontChoices: [(id: String, title: String)] = [("default", "Alap"), ("rounded", "Kerek"), ("serif", "Talpas"), ("mono", "Írógép")]
let zoneEffectChoices: [(id: String, title: String)] = [("none", "Semmi"), ("shadow", "Árnyék"), ("outline", "Körvonal")]

/// A magyar szövegek a képen: minden olvasási zóna fordítása a hozzá tartozó feliratzónában.
struct SubtitleOverlay: View {
    let channels: [SubtitleChannel]
    let canRetranslate: Bool
    var edit: ((SubtitleChannel) -> Void)? = nil
    var retranslate: (SubtitleChannel) -> Void = { _ in }

    var body: some View {
        GeometryReader { geometry in
            let video = videoRect(in: geometry.size)
            ZStack(alignment: .topLeading) {
                ForEach(channels) { channel in
                    ZoneLayer(channel: channel, video: video, canRetranslate: canRetranslate,
                              edit: edit.map { e in { e(channel) } }) { retranslate(channel) }
                }
            }
        }
    }
}

/// Takarás: a magyar szöveg az angol felirat helyén, akkora betűvel, mint az angol, és legalább akkora dobozzal,
/// hogy az angolt teljesen eltakarja. Ha a magyar hosszabb, a doboz felfelé és oldalra nő (az alja helyben marad).
struct CoverGeometry {
    /// A letakarandó terület (az angol szöveg és egy kis szegély), képpontban.
    let cover: CGRect
    /// A magyar szöveg legnagyobb szélessége.
    let maxWidth: CGFloat
    /// Az angol szöveg sormagasságához igazított betűméret.
    let fontBase: CGFloat

    init(box: CGRect, lineHeight: Double?, lineCount: Int, video: CGRect, scale: Double) {
        let rect = CGRect(x: video.minX + box.minX * video.width, y: video.minY + box.minY * video.height,
                          width: box.width * video.width, height: box.height * video.height)
        let lh = max(4, CGFloat(lineHeight ?? Double(box.height) / Double(max(1, lineCount))) * video.height)
        let pad = lh * 0.35
        cover = rect.insetBy(dx: -pad * 1.3, dy: -pad)
        fontBase = max(6, lh * 0.95 * CGFloat(scale))
        maxWidth = min(video.width * 0.94, max(cover.width, video.width * 0.6))
    }
}

/// Egy feliratzóna: a háttér elsötétítése, benne középen a magyar szöveg a dobozával.
private struct ZoneLayer: View {
    @ObservedObject var channel: SubtitleChannel
    let video: CGRect
    let canRetranslate: Bool
    let edit: (() -> Void)?
    let retranslate: () -> Void

    var body: some View {
        let area = channel.area
        let z = area.zone.rect
        let frame = CGRect(x: video.minX + z.minX * video.width, y: video.minY + z.minY * video.height,
                           width: z.width * video.width, height: z.height * video.height)
        let visible = area.enabled && (!channel.hungarian.isEmpty || channel.translating || channel.error != nil)
        if visible, area.zoneFollow, let box = channel.box {
            // Az angol felirat helyén, azt követve.
            let g = CoverGeometry(box: box, lineHeight: channel.lineHeight, lineCount: channel.lineCount, video: video, scale: area.zoneFontScale)
            let height = video.height * 0.5
            ZoneText(channel: channel, zoneSize: CGSize(width: g.maxWidth, height: height), videoHeight: video.height,
                     canRetranslate: canRetranslate, retranslate: retranslate, fontBase: g.fontBase, minBox: g.cover.size)
                .onTapGesture { if !channel.handled.isEmpty { edit?() } }
                .frame(width: g.maxWidth, height: height, alignment: .bottom)
                .offset(x: g.cover.midX - g.maxWidth / 2, y: g.cover.maxY - height)
        } else {
        ZStack {
            if visible {
                if area.zoneDim > 0 {
                    Rectangle().fill(Color.black.opacity(area.zoneDim)).allowsHitTesting(false)
                }
                ZoneText(channel: channel, zoneSize: frame.size, videoHeight: video.height,
                         canRetranslate: canRetranslate, retranslate: retranslate)
                    .onTapGesture { if !channel.handled.isEmpty { edit?() } }
            }
        }
        .frame(width: max(1, frame.width), height: max(1, frame.height))
        .offset(x: frame.minX, y: frame.minY)
        }
    }
}

/// A zóna szövege a zóna beállításaival (betűtípus, méret, szín, kiemelés, doboz).
struct ZoneText: View {
    @ObservedObject var channel: SubtitleChannel
    let zoneSize: CGSize
    let videoHeight: CGFloat
    var canRetranslate = false
    var retranslate: () -> Void = {}
    /// Takarásnál: az angolhoz igazított betűméret és a legkisebb doboz (az angol teljes letakarásához).
    var fontBase: CGFloat? = nil
    var minBox: CGSize? = nil

    var body: some View {
        let area = channel.area
        let base = fontBase ?? max(4, videoHeight * 0.04 * CGFloat(area.zoneFontScale))
        // Takarásnál a doboz nem lehet átlátszó, különben átlátszik alatta az angol.
        let opacity = minBox != nil ? max(area.zoneBoxOpacity, 0.96) : area.zoneBoxOpacity
        let size = Self.fit(channel.hungarian, design: area.zoneFontDesign, bold: area.zoneBold, base: base,
                            width: zoneSize.width * 0.96, height: zoneSize.height)
        let pad = size * 0.3
        VStack(spacing: 2) {
            if area.zoneShowPrevious, !channel.previous.isEmpty, channel.previous != channel.hungarian {
                line(channel.previous, size: size * 0.8).opacity(0.5).lineLimit(2)
            }
            if !channel.hungarian.isEmpty {
                HStack(spacing: 6) {
                    line(channel.hungarian, size: size)
                    if canRetranslate {
                        Button(action: retranslate) {
                            Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: max(10, size * 0.6)))
                        }
                        .tint(.white).opacity(channel.translating ? 0.3 : 0.7).disabled(channel.translating)
                    }
                }
            } else if channel.translating {
                ProgressView().tint(.white).scaleEffect(max(0.5, size / 30))
            }
            if let error = channel.error {
                Text(error).font(.caption2).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, pad).padding(.vertical, pad * 0.4)
        .frame(minWidth: minBox?.width, minHeight: minBox?.height)
        .background(hexColor(area.zoneBoxColor).opacity(opacity), in: RoundedRectangle(cornerRadius: minBox != nil ? 3 : pad * 0.6))
        .frame(maxWidth: zoneSize.width)
        .animation(.easeOut(duration: 0.12), value: channel.hungarian)
    }

    /// Egy sor a zóna stílusával; a beszélő neve a játékban látott színnel.
    @ViewBuilder
    private func line(_ text: String, size: CGFloat) -> some View {
        let area = channel.area
        let font = zoneFont(area.zoneFontDesign, size: size, bold: area.zoneBold)
        let content = styled(text, base: hexColor(area.color), font: font)
        switch area.zoneEffect {
        case "outline":
            let outline = Text(text).font(font).foregroundColor(.black)
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    let angle = Double(i) * .pi / 4
                    let d = max(1, size * 0.06)
                    outline.multilineTextAlignment(.center).offset(x: cos(angle) * d, y: sin(angle) * d)
                }
                content.multilineTextAlignment(.center)
            }
        case "shadow":
            content.multilineTextAlignment(.center).shadow(color: .black.opacity(0.9), radius: max(1, size * 0.08), x: 0, y: max(1, size * 0.05))
        default:
            content.multilineTextAlignment(.center)
        }
    }

    private func styled(_ text: String, base: Color, font: Font) -> Text {
        let (speaker, rest) = TextMatch.splitSpeaker(text)
        if channel.area.zoneSpeakerColor, !speaker.isEmpty, let original = channel.speakerColor {
            return Text(speaker).font(font).foregroundColor(hexColor(original)) + Text(rest).font(font).foregroundColor(base)
        }
        return Text(text).font(font).foregroundColor(base)
    }

    /// A betűméret: a beállított, de ha a szöveg nem fér el a zónában, kisebb (legfeljebb a felére).
    static func fit(_ text: String, design: String, bold: Bool, base: CGFloat, width: CGFloat, height: CGFloat) -> CGFloat {
        guard !text.isEmpty, width > 10, height > 4 else { return base }
        var size = base
        let minimum = base * 0.5
        while size > minimum {
            let font = zoneUIFont(design, size: size, bold: bold)
            let h = (text as NSString).boundingRect(with: CGSize(width: width - size * 0.6, height: .greatestFiniteMagnitude),
                                                    options: [.usesLineFragmentOrigin], attributes: [.font: font], context: nil).height
            if h + size * 0.4 <= height { break }
            size *= 0.94
        }
        return max(size, minimum)
    }
}
