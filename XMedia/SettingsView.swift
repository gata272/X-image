import SwiftUI

/// Cookie（auth_token / ct0）の登録画面
struct SettingsView: View {
    @State private var authToken = ""
    @State private var ct0 = ""
    @State private var showAuthToken = false
    @State private var showCt0 = false
    @State private var statusMessage: String?
    @State private var showingLogin = false
    @State private var configured = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button {
                        showingLogin = true
                    } label: {
                        Label("XにログインしてCookieを自動取得", systemImage: "person.crop.circle.badge.checkmark")
                    }
                    if configured {
                        Text("Cookie登録済みです。ギャラリーで使えます。")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                } footer: {
                    Text("アプリ内の画面でXにログインすると、Cookie（auth_token / ct0）を自動で取り込みます。PCは不要です。ログイン情報は x.com との通信にのみ使われます。")
                }

                Section {
                    cookieField(title: "auth_token", text: $authToken, show: $showAuthToken)
                    cookieField(title: "ct0", text: $ct0, show: $showCt0)
                    Button("保存する") {
                        KeychainHelper.set(authToken.trimmingCharacters(in: .whitespacesAndNewlines), for: "auth_token")
                        KeychainHelper.set(ct0.trimmingCharacters(in: .whitespacesAndNewlines), for: "ct0")
                        statusMessage = XClient.isConfigured ? "保存しました" : "両方の値を入力してください"
                    }
                    if XClient.isConfigured {
                        Button("Cookieを削除", role: .destructive) {
                            KeychainHelper.remove("auth_token")
                            KeychainHelper.remove("ct0")
                            authToken = ""
                            ct0 = ""
                            statusMessage = "削除しました"
                        }
                    }
                    if let statusMessage {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Cookie（Xへのログイン情報）")
                } footer: {
                    Text("Cookieはこの端末のKeychainに保存され、送信先は x.com のみです。アカウント制限のリスクを避けるため、メインアカウントではなくサブアカウントのCookieを推奨します。")
                }

                Section("Cookieの取得方法（手動の場合・PCが必要）") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1. PCのブラウザで x.com にログインする")
                        Text("2. F12キーで開発者ツールを開く")
                        Text("3. 「アプリケーション（Application）」→「Cookie」→「https://x.com」を開く")
                        Text("4. auth_token と ct0 の値をコピーして、この画面に貼り付ける")
                    }
                    .font(.subheadline)
                }

                Section("注意") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("・この方法はXの公式APIではなく、Web版Xが使う内部の仕組みを利用しています。X側の仕様変更で突然動かなくなる場合があります")
                        Text("・鍵アカウントのメディアは、そのアカウントをフォローしているアカウントのCookieでないと取得できません")
                        Text("・取得した画像の権利は各投稿者にあります。私的利用の範囲で使ってください")
                    }
                    .font(.subheadline)
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                authToken = KeychainHelper.get("auth_token") ?? ""
                ct0 = KeychainHelper.get("ct0") ?? ""
                configured = XClient.isConfigured
            }
            .fullScreenCover(isPresented: $showingLogin, onDismiss: {
                authToken = KeychainHelper.get("auth_token") ?? ""
                ct0 = KeychainHelper.get("ct0") ?? ""
                configured = XClient.isConfigured
            }) {
                XLoginView()
            }
        }
    }

    private func cookieField(title: String, text: Binding<String>, show: Binding<Bool>) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .frame(width: 86, alignment: .leading)
            Group {
                if show.wrappedValue {
                    TextField(title, text: text)
                } else {
                    SecureField(title, text: text)
                }
            }
            .font(.caption)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            Button {
                show.wrappedValue.toggle()
            } label: {
                Image(systemName: show.wrappedValue ? "eye.slash" : "eye")
            }
            .buttonStyle(.plain)
        }
    }
}
