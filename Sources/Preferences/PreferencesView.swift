import SwiftUI

struct PreferencesView: View {
    @ObservedObject var prefs: Preferences
    let rescan: () -> Void
    let resetRanking: () -> Void

    var body: some View {
        TabView {
            FoldersTab(prefs: prefs, rescan: rescan)
                .tabItem { Text("Folders") }
            GeneralTab(prefs: prefs, resetRanking: resetRanking)
                .tabItem { Text("General") }
        }
        .padding(16)
        .frame(width: 560, height: 540)
    }
}
