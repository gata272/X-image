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
    private var currentName = ""

    func search(username: String) async {
        let name = username.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        guard !name.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        user = nil
        items = []
        cursor = nil
        hasMore = false
        currentName = name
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

struct GalleryView: View {
    @StateObject private var model = GalleryViewModel()
    @State private var username = ""
    @State private var selected: MediaItem?
    @FocusState private var inputFocused: Bool

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
    ]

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
                } else if let user = model.user {
                    ScrollView {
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
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)

                        if model.items.isEmpty {
                            Text("画像が見つかりませんでした")
                                .foregroundStyle(.secondary)
                                .padding(.top, 40)
                        }
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                                Button {
                                    selected = item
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
            .alert("エラー", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "")
            }
            .sheet(item: $selected) { item in
                MediaViewer(item: item)
            }
        }
    }
}

/// 画像ビューア（原寸表示・保存・共有）
struct MediaViewer: View {
    var item: MediaItem
    @Environment(\.dismiss) private var dismiss
    @State private var isSaving = false
    @State private var savedMessage: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                AsyncImage(url: item.origURL) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFit()
                    case .failure:
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                    default:
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)

                VStack(spacing: 10) {
                    if let date = item.createdAt {
                        Text(date, style: .date)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        Button {
                            Task { await save() }
                        } label: {
                            Label(isSaving ? "保存中…" : "写真に保存", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isSaving)
                        if let url = item.origURL {
                            ShareLink(item: url) {
                                Label("共有", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)
                        }
                        if let url = item.tweetURL {
                            Link(destination: url) {
                                Label("ポスト", systemImage: "link")
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    if let savedMessage {
                        Text(savedMessage)
                            .font(.caption)
                            .foregroundStyle(savedMessage.contains("失敗") ? .red : .green)
                    }
                }
                .padding()
            }
            .navigationTitle("画像")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    private func save() async {
        guard let url = item.origURL else { return }
        isSaving = true
        savedMessage = nil
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let ok = await PhotoSaver.save(data: data)
            savedMessage = ok ? "写真ライブラリに保存しました" : "保存に失敗しました（写真へのアクセス許可を確認してください）"
        } catch {
            savedMessage = "保存に失敗しました：\(error.localizedDescription)"
        }
        isSaving = false
    }
}
