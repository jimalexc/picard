import AppKit
import SwiftUI

// These hold each tab's own screen state. They are classes rather than @State so that the
// app builds with only the Command Line Tools: in newer SDKs @State is a macro whose
// plugin comes only with Xcode.
final class FoldersTabState: ObservableObject {
    @Published var selection = Set<String>()
}

struct FoldersTab: View {
    @ObservedObject var prefs: Preferences
    let rescan: () -> Void
    @StateObject private var state = FoldersTabState()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Picard finds files in the ticked folders. An unticked folder is left out, even inside a ticked one.")
                .fixedSize(horizontal: false, vertical: true)

            List(selection: $state.selection) {
                ForEach($prefs.folders) { $folder in
                    HStack {
                        Toggle("", isOn: $folder.isOn).labelsHidden()
                        Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path))
                            .resizable()
                            .frame(width: 18, height: 18)
                        Text((folder.path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        if !FileManager.default.fileExists(atPath: folder.path) {
                            Text("Not found").foregroundColor(.secondary)
                        }
                    }
                }
            }
            .listStyle(.bordered)

            HStack {
                Button("Add Folder...", action: chooseFolders)
                Button("Remove") {
                    prefs.folders.removeAll { state.selection.contains($0.path) }
                    state.selection = []
                }
                .disabled(state.selection.isEmpty)
                Spacer()
                Button("Restore Default Folders") {
                    prefs.addFolders(FolderChoice.defaults.map { $0.path })
                }
                .help("Adds back and ticks the default folders. Your own folders stay.")
            }

            Divider()

            Toggle("In git repositories, skip files that .gitignore ignores", isOn: $prefs.useGitignore)
            HStack {
                Text("Always skip folders named")
                TextField("Names separated by commas", text: $prefs.skippedNames)
            }
            Text("This list doesn't apply in git repositories while .gitignore is being used.")
                .font(.caption)
                .foregroundColor(.secondary)

            HStack {
                Text(prefs.indexStatus).foregroundColor(.secondary)
                Spacer()
                Button("Rescan Now", action: rescan)
            }
        }
        .padding(16)
    }

    private func chooseFolders() {
        let chooser = NSOpenPanel()
        chooser.canChooseDirectories = true
        chooser.canChooseFiles = false
        chooser.allowsMultipleSelection = true
        chooser.prompt = "Add"
        chooser.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        if chooser.runModal() == .OK {
            prefs.addFolders(chooser.urls.map { $0.path })
        }
    }
}
