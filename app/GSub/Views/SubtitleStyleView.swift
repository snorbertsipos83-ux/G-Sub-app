import SwiftUI
import UIKit

/// A magyar felirat megjelenésének beállítása, élő előnézettel.
struct SubtitleStyleView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Form {
            Section {
                preview
                    .listRowInsets(EdgeInsets())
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
                Toggle("Felirat helyének automatikus követése", isOn: $store.autoTrack)
                Toggle("Feladat sáv (fix helyen, legalul)", isOn: $store.objectiveEnabled)
            }

            Section("Betű és háttér") {
                slider("Betűméret", value: $store.style.fontScale, range: 0.6...2.0,
                       text: "\(Int(store.style.fontScale * 100))%")
                slider("Háttér sötétsége", value: $store.style.backgroundOpacity, range: 0...1,
                       text: "\(Int(store.style.backgroundOpacity * 100))%")
                Picker("Doboz színe", selection: $store.style.box) {
                    ForEach(SubtitleStyle.Box.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Félkövér", isOn: $store.style.bold)
                ColorPicker("Felirat színe", selection: color(\.dialogueColor), supportsOpacity: false)
                ColorPicker("Feladat színe", selection: color(\.objectiveColor), supportsOpacity: false)
                Toggle("Angol szöveg is látszódjon", isOn: $store.showEnglish)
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

            Section {
                Button("Alapbeállítások visszaállítása") { store.style = SubtitleStyle() }
            } footer: {
                Text("A felirat és a feladat sávját játék közben, a kép tetején lévő szaggatott téglalap gombbal tudod ujjal beállítani.")
            }
        }
        .navigationTitle("Felirat megjelenése")
    }

    private var preview: some View {
        GeometryReader { geometry in
            let video = videoRect(in: geometry.size)
            let size = max(9, video.height * 0.038 * store.style.fontScale)
            ZStack {
                LinearGradient(colors: [Color(red: 0.25, green: 0.35, blue: 0.5), Color(red: 0.55, green: 0.45, blue: 0.35)],
                               startPoint: .top, endPoint: .bottom)
                VStack(spacing: 4) {
                    Spacer()
                    sample("Lucia: Na, gyere már, nincs egész napunk!", color: hexColor(store.style.dialogueColor), size: size)
                        .frame(width: store.style.placement == .custom ? video.width * store.style.width : nil)
                        .offset(y: store.style.placement == .custom ? -video.height * (0.9 - store.style.verticalPosition) : 0)
                    if store.objectiveEnabled {
                        sample("Menj az őrrel az ajtóhoz.", color: hexColor(store.style.objectiveColor), size: size)
                    }
                }
                .padding(.bottom, video.height * 0.03)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
    }

    private func sample(_ text: String, color: Color, size: CGFloat) -> some View {
        Text(text)
            .font(.system(size: size, weight: store.style.bold ? .semibold : .regular))
            .foregroundStyle(color)
            .shadow(color: .black, radius: 1, y: 1)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.black.opacity(store.style.backgroundOpacity), in: RoundedRectangle(cornerRadius: 5))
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
