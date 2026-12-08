import SwiftUI
import WebKit

/// Bejelentkezés a PlayStation-fiókba; a végén kiolvassuk a fiókazonosítót.
struct LoginView: View {
    var onAccountId: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack {
                LoginWebView { code in
                    guard !working else { return }
                    working = true
                    Task {
                        do {
                            let id = try await PSNLogin.accountId(code: code)
                            onAccountId(id)
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                            working = false
                        }
                    }
                }
                if working { ProgressView("Fiókazonosító lekérése…").padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12)) }
            }
            .navigationTitle("PlayStation-fiók")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Mégse") { dismiss() } } }
            .alert("Nem sikerült", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("Rendben", role: .cancel) {}
            } message: { Text(error ?? "") }
        }
    }
}

private struct LoginWebView: UIViewRepresentable {
    var onCode: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.load(URLRequest(url: PSNLogin.loginURL))
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCode: (String) -> Void
        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let url = action.request.url, url.absoluteString.hasPrefix(PSNLogin.redirectPrefix) {
                decisionHandler(.cancel)
                if let code = PSNLogin.code(from: url) { onCode(code) }
                return
            }
            decisionHandler(.allow)
        }
    }
}
