import Foundation

/// Xのユーザー情報
struct XUser: Equatable {
    var restId: String
    var name: String
    var screenName: String
    var avatarURL: URL?
    var mediaCount: Int
}

/// 投稿画像1枚
struct MediaItem: Identifiable, Equatable {
    var id: String          // ツイートID + インデックス
    var tweetId: String
    var baseURL: String     // media_url_https（パラメータなし）
    var width: Int
    var height: Int
    var createdAt: Date?

    var thumbURL: URL? { URL(string: baseURL + "?format=jpg&name=small") }
    var largeURL: URL? { URL(string: baseURL + "?format=jpg&name=large") }
    var origURL: URL? { URL(string: baseURL + "?format=jpg&name=orig") }
    var tweetURL: URL? { URL(string: "https://x.com/i/status/\(tweetId)") }
}
