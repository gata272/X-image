import Foundation

/// X（Twitter）のWeb版が使う内部GraphQL APIに、ログインCookieでアクセスするクライアント
/// 公式APIではないため、X側の仕様変更で動かなくなる場合がある（その際はクエリID等の更新が必要）
enum XClientError: LocalizedError {
    case notConfigured
    case unauthorized
    case rateLimited
    case userNotFound
    case httpError(Int)
    case parseFailed(String)
    case network(String)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Cookieが未設定です。「設定」タブで auth_token と ct0 を登録してください。"
        case .unauthorized:
            return "認証に失敗しました（401/403）。Cookieが無効か、期限切れの可能性があります。サブアカウントのCookieを取り直してください。"
        case .rateLimited:
            return "アクセス制限中です（429）。しばらく待ってから再試行してください。"
        case .userNotFound:
            return "ユーザーが見つかりませんでした。ユーザー名を確認してください（鍵アカウントのメディアは、フォローしているアカウントのCookieでないと見られません）。"
        case .httpError(let code):
            return "サーバーエラー（HTTP \(code)）"
        case .parseFailed(let detail):
            return "応答の解析に失敗しました。\(detail)" 
        case .server(let message):
            return "Xからの応答：\(message)"
        case .network(let message):
            return "通信エラー：\(message)"
        }
    }
}

enum XClient {
    // MARK: - 定数（twscrape等の公開実装に合わせた、Web版Xの公開値）

    /// Web版Xが使う公開Bearerトークン
    private static let bearer = "AAAAAAAAAAAAAAAAAAAAANRILgAAAAAAnNwIzUejRCOuH5E6I8xnZz4puTs=1Zv7ttfk8LF81IUq16cHjhLTvJu4FA33AGWWjCpTnA"
    private static let gqlBase = "https://x.com/i/api/graphql"

    /// GraphQLクエリID（Xのデプロイで変わることがある）
    private static let opUserByScreenName = "AMIBMjtxEEATh4z8V9GtRg/UserByScreenName"
    private static let opUserMedia = "iTSlWbsmD00dAE7Sk9xvIw/UserMedia"
    private static let opFollowing = "eDqlbOS46zda8jDT8dEQ_Q/Following"

    /// UserByScreenName で使う feature フラグの上書き
    private static let userFeatures: [String: Bool] = [
        "highlights_tweets_tab_ui_enabled": true,
        "hidden_profile_likes_enabled": true,
        "creator_subscriptions_tweet_preview_api_enabled": true,
        "hidden_profile_subscriptions_enabled": true,
        "subscriptions_verification_info_verified_since_enabled": true,
        "subscriptions_verification_info_is_identity_verified_enabled": false,
        "responsive_web_twitter_article_notes_tab_enabled": false,
        "subscriptions_feature_can_gift_premium": false,
        "profile_label_improvements_pcf_label_in_post_enabled": false,
    ]

    /// Web版Xのリクエストに付く feature フラグ一式
    private static let features: [String: Bool] = [
        "articles_preview_enabled": true,
        "c9s_tweet_anatomy_moderator_badge_enabled": true,
        "communities_web_enable_tweet_community_results_fetch": true,
        "creator_subscriptions_quote_tweet_preview_enabled": false,
        "creator_subscriptions_tweet_preview_api_enabled": true,
        "freedom_of_speech_not_reach_fetch_enabled": true,
        "graphql_is_translatable_rweb_tweet_is_translatable_enabled": true,
        "longform_notetweets_consumption_enabled": true,
        "longform_notetweets_inline_media_enabled": true,
        "longform_notetweets_rich_text_read_enabled": true,
        "responsive_web_edit_tweet_api_enabled": true,
        "responsive_web_enhance_cards_enabled": false,
        "responsive_web_graphql_exclude_directive_enabled": true,
        "responsive_web_graphql_skip_user_profile_image_extensions_enabled": false,
        "responsive_web_graphql_timeline_navigation_enabled": true,
        "responsive_web_media_download_video_enabled": false,
        "responsive_web_profile_redirect_enabled": true,
        "responsive_web_twitter_article_tweet_consumption_enabled": true,
        "rweb_tipjar_consumption_enabled": true,
        "rweb_video_timestamps_enabled": true,
        "standardized_nudges_misinfo": true,
        "tweet_awards_web_tipping_enabled": false,
        "tweet_with_visibility_results_prefer_gql_limited_actions_policy_enabled": true,
        "tweet_with_visibility_results_prefer_gql_media_interstitial_enabled": false,
        "tweetypie_unmention_optimization_enabled": true,
        "verified_phone_label_enabled": false,
        "view_counts_everywhere_api_enabled": true,
        "responsive_web_grok_analyze_button_fetch_trends_enabled": false,
        "premium_content_api_read_enabled": false,
        "profile_label_improvements_pcf_label_in_post_enabled": false,
        "responsive_web_grok_share_attachment_enabled": false,
        "responsive_web_grok_analyze_post_followups_enabled": false,
        "responsive_web_grok_image_annotation_enabled": false,
        "responsive_web_grok_analysis_button_from_backend": false,
        "responsive_web_jetfuel_frame": false,
        "rweb_video_screen_enabled": true,
        "responsive_web_grok_show_grok_translated_post": true,
        "responsive_web_grok_community_note_auto_translation_is_enabled": false,
        "responsive_web_grok_imagine_annotation_enabled": false,
    ]

    // MARK: - Cookie

    static var isConfigured: Bool {
        !(KeychainHelper.get("auth_token") ?? "").isEmpty && !(KeychainHelper.get("ct0") ?? "").isEmpty
    }

    private static func makeRequest(op: String, variables: [String: Any], fieldToggles: [String: Any]? = nil, featureOverrides: [String: Bool]? = nil) throws -> URLRequest {
        guard let authToken = KeychainHelper.get("auth_token"), !authToken.isEmpty,
              let ct0 = KeychainHelper.get("ct0"), !ct0.isEmpty else {
            throw XClientError.notConfigured
        }
        var mergedFeatures = features
        if let featureOverrides {
            for (key, value) in featureOverrides { mergedFeatures[key] = value }
        }
        var params: [String: Any] = ["variables": variables, "features": mergedFeatures]
        if let fieldToggles { params["fieldToggles"] = fieldToggles }

        var components = URLComponents(string: "\(gqlBase)/\(op)")!
        components.queryItems = try params.map { key, value in
            let data = try JSONSerialization.data(withJSONObject: value)
            return URLQueryItem(name: key, value: String(data: data, encoding: .utf8))
        }
        guard let url = components.url else { throw XClientError.parseFailed("URLの組み立てに失敗しました") }

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "authorization")
        request.setValue("auth_token=\(authToken); ct0=\(ct0)", forHTTPHeaderField: "cookie")
        request.setValue(ct0, forHTTPHeaderField: "x-csrf-token")
        request.setValue("yes", forHTTPHeaderField: "x-twitter-active-user")
        request.setValue("OAuth2Session", forHTTPHeaderField: "x-twitter-auth-type")
        request.setValue("ja", forHTTPHeaderField: "x-twitter-client-language")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "user-agent")
        return request
    }

    private static func fetchJSON(op: String, variables: [String: Any], fieldToggles: [String: Any]? = nil, featureOverrides: [String: Bool]? = nil) async throws -> [String: Any] {
        let request = try makeRequest(op: op, variables: variables, fieldToggles: fieldToggles, featureOverrides: featureOverrides)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw XClientError.network(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse {
            switch http.statusCode {
            case 200: break
            case 401, 403: throw XClientError.unauthorized
            case 404: throw XClientError.userNotFound
            case 429: throw XClientError.rateLimited
            default: throw XClientError.httpError(http.statusCode)
            }
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw XClientError.parseFailed("応答がJSONオブジェクトではありませんでした")
        }
        // GraphQLレベルのエラーが返ってきた場合は、その文面をそのまま出す
        if let errors = json["errors"] as? [[String: Any]],
           let first = errors.first,
           let message = first["message"] as? String,
           json["data"] == nil {
            throw XClientError.server(message)
        }
        return json
    }

    // MARK: - ユーザー解決

    static func fetchUser(screenName: String) async throws -> XUser {
        let name = screenName.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        let json = try await fetchJSON(
            op: opUserByScreenName,
            variables: ["screen_name": name, "withSafetyModeUserFields": true],
            featureOverrides: userFeatures
        )
        guard let data = json["data"] as? [String: Any],
              let user = data["user"] as? [String: Any],
              let result = user["result"] as? [String: Any],
              (result["__typename"] as? String) == "User",
              result["rest_id"] is String else {
            throw XClientError.userNotFound
        }
        guard let user = parseUserObject(result) else {
            throw XClientError.userNotFound
        }
        return user
    }

    /// ユーザーオブジェクト（新旧両スキーマ）を XUser に変換する
    static func parseUserObject(_ result: [String: Any]) -> XUser? {
        guard let restId = result["rest_id"] as? String else { return nil }
        // 現在のXは legacy が null で、項目が core / avatar / tweet_counts 等に分かれている
        let legacy = result["legacy"] as? [String: Any] ?? [:]
        let core = result["core"] as? [String: Any] ?? [:]
        let displayName = (core["name"] as? String) ?? (legacy["name"] as? String) ?? ""
        let resolvedScreenName = (core["screen_name"] as? String) ?? (legacy["screen_name"] as? String) ?? ""
        var avatar: URL?
        if let avatarString = legacy["profile_image_url_https"] as? String {
            avatar = URL(string: avatarString.replacingOccurrences(of: "_normal", with: "_bigger"))
        } else if let avatarDict = result["avatar"] as? [String: Any],
                  let avatarString = avatarDict["image_url"] as? String {
            avatar = URL(string: avatarString.replacingOccurrences(of: "_normal", with: "_bigger"))
        }
        var mediaCount = legacy["media_count"] as? Int ?? 0
        if mediaCount == 0,
           let tweetCounts = result["tweet_counts"] as? [String: Any],
           let count = tweetCounts["media_tweets"] as? Int {
            mediaCount = count
        }
        return XUser(
            restId: restId,
            name: displayName,
            screenName: resolvedScreenName,
            avatarURL: avatar,
            mediaCount: mediaCount
        )
    }

    // MARK: - フォロー中取得

    struct FollowingPage {
        var users: [XUser]
        var nextCursor: String?
    }

    static func fetchFollowing(userId: String, cursor: String?) async throws -> FollowingPage {
        var variables: [String: Any] = [
            "userId": userId,
            "count": 50,
            "includePromotedContent": false,
        ]
        if let cursor { variables["cursor"] = cursor }
        let json = try await fetchJSON(op: opFollowing, variables: variables)
        guard let instructions = findInstructions(in: json) else {
            throw XClientError.parseFailed("フォロー一覧のタイムラインが見つかりませんでした")
        }
        var users: [XUser] = []
        var nextCursor: String?
        var entries: [[String: Any]] = []
        for instruction in instructions {
            if let list = instruction["entries"] as? [[String: Any]] {
                entries.append(contentsOf: list)
            }
            if let single = instruction["entry"] as? [String: Any] {
                entries.append(single)
            }
        }
        for entry in entries {
            let entryId = entry["entryId"] as? String ?? ""
            guard let content = entry["content"] as? [String: Any] else { continue }
            if entryId.hasPrefix("cursor-bottom") || (content["cursorType"] as? String) == "Bottom" {
                nextCursor = content["value"] as? String
                continue
            }
            guard let itemContent = content["itemContent"] as? [String: Any],
                  let userResults = itemContent["user_results"] as? [String: Any],
                  let result = userResults["result"] as? [String: Any],
                  (result["__typename"] as? String) == "User",
                  let user = parseUserObject(result) else { continue }
            users.append(user)
        }
        return FollowingPage(users: users, nextCursor: nextCursor)
    }

    // MARK: - メディア取得

    struct MediaPage {
        var items: [MediaItem]
        var nextCursor: String?
    }

    /// JSON内の "instructions" 配列を、場所を問わず再帰的に探す
    private static func findInstructions(in object: Any) -> [[String: Any]]? {
        if let dict = object as? [String: Any] {
            if let instructions = dict["instructions"] as? [[String: Any]] {
                return instructions
            }
            for value in dict.values {
                if let found = findInstructions(in: value) { return found }
            }
        } else if let array = object as? [Any] {
            for value in array {
                if let found = findInstructions(in: value) { return found }
            }
        }
        return nil
    }

    static func fetchMedia(userId: String, cursor: String?) async throws -> MediaPage {
        var variables: [String: Any] = [
            "userId": userId,
            "count": 40,
            "includePromotedContent": false,
            "withClientEventToken": false,
            "withBirdwatchNotes": false,
            "withVoice": true,
            "withV2Timeline": true,
        ]
        if let cursor { variables["cursor"] = cursor }
        let json = try await fetchJSON(
            op: opUserMedia,
            variables: variables,
            fieldToggles: ["withArticlePlainText": false]
        )
        guard let instructions = findInstructions(in: json) else {
            let resultKeys = (((json["data"] as? [String: Any])?["user"] as? [String: Any])?["result"] as? [String: Any])?
                .keys.sorted().joined(separator: ",") ?? "なし"
            throw XClientError.parseFailed("UserMediaのタイムラインが見つかりませんでした（resultのキー：\(resultKeys)）")
        }

        var items: [MediaItem] = []
        var nextCursor: String?
        var entries: [[String: Any]] = []
        for instruction in instructions {
            if let list = instruction["entries"] as? [[String: Any]] {
                entries.append(contentsOf: list)
            }
            if let single = instruction["entry"] as? [String: Any] {
                entries.append(single)
            }
            if let moduleItems = instruction["moduleItems"] as? [[String: Any]] {
                for moduleItem in moduleItems {
                    if let item = moduleItem["item"] as? [String: Any] {
                        entries.append(["content": item])
                    }
                }
            }
        }
        for entry in entries {
            let entryId = entry["entryId"] as? String ?? ""
            guard let content = entry["content"] as? [String: Any] else { continue }
            if entryId.hasPrefix("cursor-bottom") || (content["cursorType"] as? String) == "Bottom" {
                nextCursor = content["value"] as? String
                continue
            }
            guard entryId.hasPrefix("tweet-") || entryId.isEmpty,
                  let itemContent = content["itemContent"] as? [String: Any],
                  let tweetResults = itemContent["tweet_results"] as? [String: Any],
                  var tweet = tweetResults["result"] as? [String: Any] else { continue }
            if (tweet["__typename"] as? String) == "TweetWithVisibilityResults",
               let inner = tweet["tweet"] as? [String: Any] {
                tweet = inner
            }
            // 現在のXは legacy が null のことがあるため、最上位と legacy をマージして読む
            var legacy = tweet["legacy"] as? [String: Any] ?? [:]
            for (key, value) in tweet where legacy[key] == nil {
                legacy[key] = value
            }
            let tweetId = (legacy["id_str"] as? String) ?? (tweet["rest_id"] as? String) ?? ""
            let createdAt = parseCreatedAt(legacy["created_at"] as? String)
            let mediaList = (legacy["extended_entities"] as? [String: Any])?["media"] as? [[String: Any]]
                ?? (legacy["entities"] as? [String: Any])?["media"] as? [[String: Any]]
                ?? []
            for (index, media) in mediaList.enumerated() {
                guard (media["type"] as? String) == "photo",
                      let mediaURL = media["media_url_https"] as? String else { continue }
                let sizes = media["sizes"] as? [String: Any]
                let large = sizes?["large"] as? [String: Any]
                items.append(MediaItem(
                    id: "\(tweetId)-\(index)",
                    tweetId: tweetId,
                    baseURL: mediaURL,
                    width: large?["w"] as? Int ?? 0,
                    height: large?["h"] as? Int ?? 0,
                    createdAt: createdAt
                ))
            }
        }
        return MediaPage(items: items, nextCursor: nextCursor)
    }

    private static let createdAtFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE MMM dd HH:mm:ss Z yyyy"
        return f
    }()

    private static func parseCreatedAt(_ string: String?) -> Date? {
        guard let string else { return nil }
        return createdAtFormatter.date(from: string)
    }
}
