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

/// ビューアの1ページ（原寸画像を読み込んで拡大表示）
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
            guard let url = item.origURL else {
                failed = true
                return
            }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                if let loaded = UIImage(data: data) {
                    image = loaded
                } else {
                    failed = true
                }
            } catch {
                failed = true
            }
        }
    }
}

/// 拡大ビューア：左右スワイプで画像を移動、ピンチで拡大・スクロール
struct MediaPagerView: View {
    var items: [MediaItem]
    @Environment(\.dismiss) private var dismiss
    @State private var currentId: String
    @State private var isSaving = false
    @State private var savedMessage: String?

    init(items: [MediaItem], initialId: String) {
        self.items = items
        _currentId = State(initialValue: initialId)
    }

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
            let (data, _) = try await URLSession.shared.data(from: url)
            let ok = await PhotoSaver.save(data: data)
            savedMessage = ok ? "写真ライブラリに保存しました" : "保存に失敗しました（写真へのアクセス許可を確認してください）"
        } catch {
            savedMessage = "保存に失敗しました：\(error.localizedDescription)"
        }
        isSaving = false
    }
}
