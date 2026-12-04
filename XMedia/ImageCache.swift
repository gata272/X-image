import SwiftUI
import UIKit

/// URLをキーにした画像・データのメモリキャッシュ。
/// グリッド・ビューア・保存で共用し、同じ画像の再ダウンロードを防ぐ。
enum ImageCache {
    private static let images = NSCache<NSURL, UIImage>()
    private static let datas = NSCache<NSURL, NSData>()

    static func cachedImage(for url: URL) -> UIImage? {
        images.object(forKey: url as NSURL)
    }

    /// 画像を返す。キャッシュに無ければダウンロードして両方のキャッシュに入れる。
    static func loadImage(_ url: URL) async throws -> UIImage {
        if let hit = cachedImage(for: url) {
            return hit
        }
        let data = try await loadData(url)
        guard let image = UIImage(data: data) else {
            throw URLError(.cannotDecodeContentData)
        }
        images.setObject(image, forKey: url as NSURL, cost: data.count)
        return image
    }

    /// 生データを返す（保存用）。一度取得したURLは再ダウンロードしない。
    static func loadData(_ url: URL) async throws -> Data {
        if let hit = datas.object(forKey: url as NSURL) {
            return hit as Data
        }
        let (data, _) = try await URLSession.shared.data(from: url)
        datas.setObject(data as NSData, forKey: url as NSURL, cost: data.count)
        return data
    }
}

/// キャッシュ経由で画像を表示するビュー（グリッドやアバター用）
struct CachedImage: View {
    var url: URL?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.gray.opacity(0.25)
            }
        }
        .task(id: url) {
            image = nil
            guard let url else { return }
            if let hit = ImageCache.cachedImage(for: url) {
                image = hit
                return
            }
            image = try? await ImageCache.loadImage(url)
        }
    }
}
