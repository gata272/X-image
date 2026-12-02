import SwiftUI

struct ContentView: View {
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
            SettingsView()
                .tabItem {
                    Label("設定", systemImage: "gearshape")
                }
        }
    }
}
