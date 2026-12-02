import SwiftUI

struct ContentView: View {
    @StateObject private var favorites = FavoritesStore()

    var body: some View {
        TabView {
            GalleryView()
                .tabItem {
                    Label("ギャラリー", systemImage: "photo.stack")
                }
            FollowingView()
                .tabItem {
                    Label("フォロー中", systemImage: "person.2")
                }
            FavoritesView()
                .tabItem {
                    Label("お気に入り", systemImage: "star")
                }
            SettingsView()
                .tabItem {
                    Label("設定", systemImage: "gearshape")
                }
        }
        .environmentObject(favorites)
    }
}
