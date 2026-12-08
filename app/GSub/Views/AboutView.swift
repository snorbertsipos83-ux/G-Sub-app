import SwiftUI

/// Névjegy: a licenc és a felhasznált nyílt forrású munkák feltüntetése.
struct AboutView: View {
    private let source = URL(string: "https://github.com/snorbertsipos83-ux/G-Sub-app")!

    var body: some View {
        Form {
 Group {
            Section {
                Text("A G-Sub szabad szoftver, a GNU Affero General Public License 3.0 (AGPL-3.0) alatt. A teljes forráskód nyilvánosan elérhető:")
                Link(source.absoluteString, destination: source)
            } header: {
                Text("Licenc")
            }

            Section("Felhasznált nyílt forrású munkák") {
                credit("Chiaki", "Florian Märkl és közreműködői · AGPL-3.0 (OpenSSL-kivétellel)", "A PlayStation Remote Play kapcsolat alapja.")
                credit("chiaki-ng", "A chiaki-ng közreműködői · AGPL-3.0", "A Chiaki továbbfejlesztett változata.")
                credit("Pylux", "ForWard Technologies LLC · AGPL-3.0", "A chiaki-ng iOS-re igazított változata; a G-Sub ennek a motorját használja.")
                credit("Beépített könyvtárak", "Mbed TLS, curl, nanopb, Jerasure, GF-Complete, Opus, json-c, miniupnpc", "A saját licencük szerint.")
            }

            Section {
                Text("A PlayStation, a PS5 és a DualSense a Sony Interactive Entertainment védjegyei. A G-Sub nem kapcsolódik hozzájuk, és nem általuk jóváhagyott termék.")
                Text("A betöltött feliratfájlok (pl. rajongói magyarítások) a fordítóik munkái, csak saját használatra.")
            } header: {
                Text("Egyéb")
            }
        }.listRowBackground(GlassRowBackground())
}
        .font(.callout)
        .navigationTitle("Névjegy")
        .gsubForm()
    }

    private func credit(_ name: String, _ who: String, _ what: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.headline)
            Text(who).font(.caption).foregroundStyle(.secondary)
            Text(what).font(.caption)
        }
    }
}
