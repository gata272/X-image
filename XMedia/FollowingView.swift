import SwiftUI

/// 自分がフォローしているアカウントの一覧（タップでその人のギャラリーへ）
@MainActor
final class FollowingViewModel: ObservableObject {
    @Published var users: [XUser] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var errorMessage: String?
    @Published var myUserId: String?

    private var cursor: String?
    private var hasMore = false

    func prepare() async {
        if let saved = KeychainHelper.get("my_user_id"), !saved.isEmpty {
            myUserId = saved
            if users.isEmpty { await reload() }
            return
        }
        myUserId = nil
    }

    func setMyUsername(_ username: String) async {
        let name = username.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        guard !name.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        do {
            let me = try await XClient.fetchUser(screenName: name)
            KeychainHelper.set(me.restId, for: "my_user_id")
            myUserId = me.restId
            users = []
            await reload()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    func resetAccount() {
        KeychainHelper.remove("my_user_id")
        myUserId = nil
        users = []
        cursor = nil
        hasMore = false
    }

    func reload() async {
        guard let myUserId else { return }
        isLoading = true
        errorMessage = nil
        cursor = nil
        hasMore = false
        do {
            let page = try await XClient.fetchFollowing(userId: myUserId, cursor: nil)
            users = page.users
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil && page.nextCursor != ""
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    func loadMore() async {
        guard let myUserId, hasMore, !isLoading, !isLoadingMore else { return }
        isLoadingMore = true
        do {
            let page = try await XClient.fetchFollowing(userId: myUserId, cursor: cursor)
            let known = Set(users.map(\.restId))
            users.append(contentsOf: page.users.filter { !known.contains($0.restId) })
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil && page.nextCursor != ""
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoadingMore = false
    }
}

struct FollowingView: View {
    @StateObject private var model = FollowingViewModel()
    @EnvironmentObject private var favorites: FavoritesStore
    @State private var myUsername = ""

    var body: some View {
        NavigationStack {
            Group {
                if !XClient.isConfigured {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "key.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("まず「設定」タブでCookieを登録してください")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else if model.myUserId == nil {
                    Form {
                        Section {
                            TextField("自分のユーザー名（@なし）", text: $myUsername)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                            Button("フォロー中を読み込む") {
                                Task { await model.setMyUsername(myUsername) }
                            }
                            .disabled(myUsername.trimmingCharacters(in: .whitespaces).isEmpty || model.isLoading)
                            if model.isLoading {
                                HStack {
                                    ProgressView()
                                    Text("読み込み中…")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } header: {
                            Text("自分のアカウント")
                        } footer: {
                            Text("自分のフォロー一覧を取得するために必要です。「設定」タブの自動ログインを使った場合は、自動で設定されます。")
                        }
                    }
                } else if model.isLoading && model.users.isEmpty {
                    VStack {
                        Spacer()
                        ProgressView("読み込み中…")
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    List {
                        ForEach(Array(model.users.enumerated()), id: \.element.restId) { index, user in
                            NavigationLink {
                                UserGalleryScreen(username: user.screenName)
                            } label: {
                                HStack(spacing: 12) {
                                    AsyncImage(url: user.avatarURL) { image in
                                        image.resizable().scaledToFill()
                                    } placeholder: {
                                        Color.gray.opacity(0.3)
                                    }
                                    .frame(width: 44, height: 44)
                                    .clipShape(Circle())
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(user.name)
                                            .font(.body)
                                            .fontWeight(.medium)
                                            .lineLimit(1)
                                        Text("@\(user.screenName)")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .swipeActions(edge: .leading) {
                                if favorites.contains(restId: user.restId) {
                                    Button {
                                        favorites.remove(restId: user.restId)
                                    } label: {
                                        Label("お気に入り解除", systemImage: "star.slash")
                                    }
                                    .tint(.gray)
                                } else {
                                    Button {
                                        favorites.add(user)
                                    } label: {
                                        Label("お気に入り", systemImage: "star")
                                    }
                                    .tint(.yellow)
                                }
                            }
                            .onAppear {
                                if index >= model.users.count - 8 {
                                    Task { await model.loadMore() }
                                }
                            }
                        }
                        if model.isLoadingMore {
                            HStack {
                                Spacer()
                                ProgressView()
                                Spacer()
                            }
                        }
                    }
                    .listStyle(.plain)
                    .refreshable {
                        await model.reload()
                    }
                }
            }
            .navigationTitle("フォロー中")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if model.myUserId != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("再読み込み") {
                                Task { await model.reload() }
                            }
                            Button("自分のアカウントを設定し直す", role: .destructive) {
                                model.resetAccount()
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .alert("エラー", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "")
            }
            .task {
                await model.prepare()
            }
        }
    }
}
