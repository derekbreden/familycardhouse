import SwiftUI
import WebKit

struct HouseWebView: UIViewRepresentable {
    let controller: HouseWebViewController

    func makeUIView(context: Context) -> WKWebView {
        controller.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // State updates are pushed directly through `HouseWebViewController`.
    }
}
