import SwiftUI
import UIKit

/// ピンチ拡大・縮小と、拡大時のスクロール（パン）ができる画像表示
struct ZoomableImageView: UIViewRepresentable {
    var image: UIImage?

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 4.0
        scrollView.delegate = context.coordinator
        scrollView.backgroundColor = .black
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false

        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFit
        imageView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            imageView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            imageView.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            imageView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])
        context.coordinator.imageView = imageView
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        if context.coordinator.imageView?.image !== image {
            scrollView.setZoomScale(1.0, animated: false)
            context.coordinator.imageView?.image = image
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }
    }
}

/// ビューアの1ページ（表示用サイズを読み込んで拡大表示）
/// 表示は large サイズをキャッシュ経由で読み込み、原寸は保存・共有のときだけ取得する。
struct MediaPageView: View {
    var item: MediaItem
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black
            if let image {
                ZoomableImageView(image: image)
            } else if failed {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .task(id: item.id) {
            image = nil
            failed = false
            if let url = item.largeURL, let hit = ImageCache.cachedImage(for: url) {
                image = hit
                return
            }
            do {
                if let url = item.largeURL {
                    image = try await ImageCache.loadImage(url)
                } else if let url = item.origURL {
                    image = try await ImageCache.loadImage(url)
                } else {
                    failed = true
                }
            } catch {
                // large が取得できない場合は原寸で再試行する
                if let url = item.origURL, let loaded = try? await ImageCache.loadImage(url) {
                    image = loaded
                } else {
                    failed = true
                }
            }
        }
    }
}

/// 拡大ビューア：左右スワイプで画像を移動、ピンチで拡大・スクロール
/// ViewModelを直接参照するので、末尾近くでは自動で追加読み込みされ、続きを見ることができる。
struct MediaPagerView: View {
    @ObservedObject var model: GalleryViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var currentId: String
    @State private var isSaving = false
    @State private var savedMessage: String?

    init(model: GalleryViewModel, initialId: String) {
        _model = ObservedObject(wrappedValue: model)
        _currentId = State(initialValue: initialId)
    }

    private var items: [MediaItem] { model.items }

    private var current: MediaItem? {
        items.first { $0.id == currentId } ?? items.first
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                TabView(selection: $currentId) {
                    ForEach(items) { item in
                        MediaPageView(item: item)
                            .tag(item.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .background(Color.black)
                .onChange(of: currentId) { _ in
                    savedMessage = nil
                    if let idx = items.firstIndex(where: { $0.id == currentId }),
                       idx >= items.count - 3 {
                        Task { await model.loadMore() }
                    }
                }

                if let item = current {
                    VStack(spacing: 10) {
                        HStack {
                            if let date = item.createdAt {
                                Text(date, style: .date)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if items.count > 1, let index = items.firstIndex(of: item) {
                                Text("\(index + 1) / \(items.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        HStack(spacing: 12) {
                            Button {
                                Task { await save(item) }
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

    private func save(_ item: MediaItem) async {
        guard let url = item.origURL else { return }
        isSaving = true
        savedMessage = nil
        do {
            let data = try await ImageCache.loadData(url)
            let ok = await PhotoSaver.save(data: data)
            savedMessage = ok ? "写真ライブラリに保存しました" : "保存に失敗しました（写真へのアクセス許可を確認してください）"
        } catch {
            savedMessage = "保存に失敗しました：\(error.localizedDescription)"
        }
        isSaving = false
    }
}
