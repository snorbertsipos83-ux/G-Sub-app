import SwiftUI

/// Az app közös megjelenése: sötétlila háttér és iOS 26-os üveghatás (Liquid Glass).
/// Régebbi iOS-en ugyanezek áttetsző anyaggal (material) jelennek meg.
struct GSubBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.08, blue: 0.36), Color(red: 0.05, green: 0.04, blue: 0.14)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(colors: [Color(red: 0.48, green: 0.25, blue: 0.89).opacity(0.45), .clear],
                           center: UnitPoint(x: 0.85, y: 0.05), startRadius: 10, endRadius: 420)
            RadialGradient(colors: [Color(red: 1.0, green: 0.36, blue: 0.66).opacity(0.18), .clear],
                           center: UnitPoint(x: 0.1, y: 0.9), startRadius: 10, endRadius: 380)
        }
        .ignoresSafeArea()
    }
}

extension View {
    /// Űrlap az app hátterével: a sorok üvegesen áttetszők.
    func gsubForm() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(GSubBackground())
    }

    /// Kerek üveggomb (pl. a játékkép fölötti gombokhoz).
    @ViewBuilder func glassCircle() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.padding(10).glassEffect(.regular.interactive(), in: .circle)
        } else {
            self.padding(10).background(.ultraThinMaterial, in: Circle())
        }
        #else
        self.padding(10).background(.ultraThinMaterial, in: Circle())
        #endif
    }

    /// Kapszula alakú üvegfelület (állapotjelző, eszközsor).
    @ViewBuilder func glassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.padding(.horizontal, 12).padding(.vertical, 7).glassEffect(.regular, in: .capsule)
        } else {
            self.padding(.horizontal, 12).padding(.vertical, 7).background(.ultraThinMaterial, in: Capsule())
        }
        #else
        self.padding(.horizontal, 12).padding(.vertical, 7).background(.ultraThinMaterial, in: Capsule())
        #endif
    }

    /// Kiemelt gomb üveges stílusban.
    @ViewBuilder func glassProminentButton() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.borderedProminent) }
        #else
        self.buttonStyle(.borderedProminent)
        #endif
    }

    /// Másodlagos gomb üveges stílusban.
    @ViewBuilder func glassButton() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { self.buttonStyle(.glass) } else { self.buttonStyle(.bordered) }
        #else
        self.buttonStyle(.bordered)
        #endif
    }
}

/// Az űrlapsorok áttetsző, üveges háttere (a sötétlila háttér átlátszik rajta).
struct GlassRowBackground: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .background(.ultraThinMaterial.opacity(0.55))
            .overlay(Rectangle().fill(LinearGradient(colors: [Color.white.opacity(0.10), .clear], startPoint: .top, endPoint: .bottom)))
    }
}
