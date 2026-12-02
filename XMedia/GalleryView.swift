import SwiftUI
import Photos

/// 写真ライブラリへの保存
enum PhotoSaver {
    static func save(data: Data) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return false }
        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            } completionHandler: { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}

@MainActor
final class GalleryViewModel: ObservableObject {
    @Published var user: XUser?
    @Published var items: [MediaItem] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var errorMessage: String?

    private var cursor: String?
    private var hasMore = false

    func search(username: String) async {
        let name = username.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        guard !name.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        user = nil
        items = []
        cursor = nil
        hasMore = false
        do {
            let fetchedUser = try await XClient.fetchUser(screenName: name)
            user = fetchedUser
            let page = try await XClient.fetchMedia(userId: fetchedUser.restId, cursor: nil)
            items = page.items
            cursor = page.nextCursor
            hasMore = page.nextCursor != nil
            // 画像が0件でもカーソルがあれば先へ進む（最大3ページ連続で）
            var extra = 0
            while items.isEmpty && hasMore && extra < 3 {
                extra += 1
                try await loadMoreInternal()
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoading = false
    }

    func loadMore() async {
        guard hasMore, !isLoading, !isLoadingMore, user != nil else { return }
        isLoadingMore = true
        do {
            try await loadMoreInternal()
            var extra = 0
            while hasMore && extra < 3 {
                // 直近ページで新規画像が増えなかった場合は続けて読み込む
                let before = items.count
                try await loadMoreInternal()
                if items.count > before { break }
                extra += 1
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        isLoadingMore = false
    }

    private func loadMoreInternal() async throws {
        guard let user else { return }
        let page = try await XClient.fetchMedia(userId: user.restId, cursor: cursor)
        let known = Set(items.map(\.id))
        items.append(contentsOf: page.items.filter { !known.contains($0.id) })
        cursor = page.nextCursor
        hasMore = page.nextCursor != nil && page.nextCursor != ""
    }
}

/// ビューア表示用（タップした画像のID）
struct GallerySelection: Identifiable {
    var id: String
}

/// ユーザーヘッダー＋画像グリッド（ギャラリータブとフォロー中タブで共用）
struct MediaGridView: View {
    @ObservedObject var model: GalleryViewModel
    @EnvironmentObject private var favorites: FavoritesStore
    @State private var selection: GallerySelection?

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
    ]

    var body: some View {
        ScrollView {
            if let user = model.user {
                HStack(spacing: 12) {
                    AsyncImage(url: user.avatarURL) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Color.gray.opacity(0.3)
                    }
                    .frame(width: 48, height: 48)
                    .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(user.name)
                            .font(.headline)
                        Text("@\(user.screenName) ・ メディア \(user.mediaCount)件")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        favorites.toggle(user)
                    } label: {
                        Image(systemName: favorites.contains(restId: user.restId) ? "star.fill" : "star")
                            .font(.title3)
                            .foregroundStyle(favorites.contains(restId: user.restId) ? .yellow : .secondary)
                    }
                    .accessibilityLabel("お気に入り")
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }

            if model.items.isEmpty && !model.isLoading {
                Text("画像が見つかりませんでした")
                    .foregroundStyle(.secondary)
                    .padding(.top, 40)
            }
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    Button {
                        selection = GallerySelection(id: item.id)
                    } label: {
                        AsyncImage(url: item.thumbURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.gray.opacity(0.25)
                        }
                        .frame(minWidth: 0, maxWidth: .infinity)
                        .aspectRatio(1, contentMode: .fill)
                        .clipped()
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if index >= model.items.count - 6 {
                            Task { await model.loadMore() }
                        }
                    }
                }
            }
            if model.isLoadingMore {
                ProgressView()
                    .padding()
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
        .fullScreenCover(item: $selection) { sel in
            MediaPagerView(items: model.items, initialId: sel.id)
        }
    }
}

/// フォロー中タブから開く、特定ユーザーのギャラリー画面
struct UserGalleryScreen: View {
    var username: String
    @StateObject private var model = GalleryViewModel()

    var body: some View {
        Group {
            if model.user == nil && model.errorMessage == nil {
                VStack {
                    Spacer()
                    ProgressView("読み込み中…")
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                MediaGridView(model: model)
            }
        }
        .navigationTitle("@\(username)")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.search(username: username)
        }
    }
}

struct GalleryView: View {
    @StateObject private var model = GalleryViewModel()
    @State private var username = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("ユーザー名（@なし）", text: $username)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($inputFocused)
                        .onSubmit { Task { await model.search(username: username) } }
                    Button("取得") {
                        inputFocused = false
                        Task { await model.search(username: username) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(username.trimmingCharacters(in: .whitespaces).isEmpty || model.isLoading)
                }
                .padding(12)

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
                } else if model.isLoading {
                    VStack {
                        Spacer()
                        ProgressView("読み込み中…")
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else if model.user != nil {
                    MediaGridView(model: model)
                } else {
                    VStack(spacing: 8) {
                        Spacer()
                        Image(systemName: "photo.stack")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("ユーザー名を入力して「取得」を押すと、\nそのアカウントの投稿画像が一覧表示されます")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("X画像ダウンローダ")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
