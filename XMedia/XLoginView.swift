import SwiftUI
import WebKit
import Combine

/// WebViewの実体を保持して、外からCookie確認を呼べるようにする箱
final class WebViewBox: ObservableObject {
    weak var webView: WKWebView?
}

/// Xのログイン画面をWebViewで開き、ログイン後にCookie（auth_token / ct0）を自動取得する
/// ※WebViewはこのシートを開いたときだけ生成する（起動時には触らない）
struct XLoginView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var box = WebViewBox()
    @State private var captured = false
    @State private var statusText = "Xにログインしてください。ログインが完了すると、Cookieが自動で取得されます。"

    private let timer = Timer.publish(every: 2.0, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: captured ? "checkmark.circle.fill" : "info.circle")
                        .foregroundStyle(captured ? .green : .secondary)
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(10)
                .background(Color(.secondarySystemBackground))

                LoginWebView(box: box) {
                    checkCookies()
                }
            }
            .navigationTitle("Xにログイン")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Cookieを確認") { checkCookies() }
                }
            }
            .onReceive(timer) { _ in
                if !captured { checkCookies() }
            }
        }
    }

    private func checkCookies() {
        guard !captured, let webView = box.webView else { return }
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            var authToken: String?
            var ct0: String?
            for cookie in cookies where cookie.domain.contains("x.com") || cookie.domain.contains("twitter.com") {
                if cookie.name == "auth_token" { authToken = cookie.value }
                if cookie.name == "ct0" { ct0 = cookie.value }
                if cookie.name == "twid" {
                    // twid は "u=<自分のユーザーID>" の形（フォロー中タブで使う）
                    let decoded = cookie.value.removingPercentEncoding ?? cookie.value
                    if decoded.hasPrefix("u=") {
                        KeychainHelper.set(String(decoded.dropFirst(2)), for: "my_user_id")
                    }
                }
            }
            guard let authToken, let ct0 else { return }
            KeychainHelper.set(authToken, for: "auth_token")
            KeychainHelper.set(ct0, for: "ct0")
            DispatchQueue.main.async {
                captured = true
                statusText = "Cookieを取得しました。この画面を閉じて、ギャラリーで使えます。"
            }
        }
    }
}

private struct LoginWebView: UIViewRepresentable {
    var box: WebViewBox
    var onFinish: () -> Void

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        box.webView = webView
        if let url = URL(string: "https://x.com/i/flow/login") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onFinish: onFinish)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onFinish: () -> Void
        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onFinish()
        }
    }
}
