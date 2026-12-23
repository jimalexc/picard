import ServiceManagement
import SwiftUI

// A class rather than @State for the reason given in FoldersTab.swift.
final class GeneralTabState: ObservableObject {
    @Published var opensAtLogin = false
    @Published var loginMessage = ""
    @Published var didReset = false
}

struct GeneralTab: View {
    @ObservedObject var prefs: Preferences
    let resetRanking: () -> Void
    @StateObject private var state = GeneralTabState()

    var body: some View {
        Form {
            Section("Shortcut") {
                Picker("Open Picard with", selection: $prefs.shortcut) {
                    ForEach(Shortcut.allCases) { Text($0.title).tag($0) }
                }
                if prefs.shortcut.doubleTapKey != nil {
                    Slider(value: $prefs.tapTime, in: 0.15...0.6) {
                        Text("Double-tap speed")
                    } minimumValueLabel: {
                        Text("Fast")
                    } maximumValueLabel: {
                        Text("Slow")
                    }
                }
                if prefs.shortcut == .commandSpace {
                    Text("Turn off Spotlight's shortcut first, in System Settings > Keyboard > Keyboard Shortcuts.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Section("Results") {
                Stepper("Most apps to show: \(prefs.maxApps)", value: $prefs.maxApps, in: 1...20)
                Stepper("Most files to show: \(prefs.maxFiles)", value: $prefs.maxFiles, in: 5...100, step: 5)
                Stepper("Rows before scrolling: \(prefs.visibleRows)", value: $prefs.visibleRows, in: 3...12)
                HStack {
                    Text("Apps you open often move up")
                    Spacer()
                    Button(state.didReset ? "Ranking Reset" : "Reset Ranking") {
                        resetRanking()
                        state.didReset = true
                    }
                    .disabled(state.didReset)
                }
            }
            Section("Search box") {
                TextField("Prompt", text: $prefs.prompt)
                Toggle("Show the cup and saucer", isOn: $prefs.showPicture)
            }
            Section("Startup") {
                Toggle("Open at login", isOn: Binding(
                    get: { state.opensAtLogin },
                    set: { setLogin($0) }))
                if !state.loginMessage.isEmpty {
                    Text(state.loginMessage).font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            state.opensAtLogin = SMAppService.mainApp.status == .enabled
            state.didReset = false
        }
    }

    private func setLogin(_ on: Bool) {
        state.loginMessage = ""
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            state.loginMessage = error.localizedDescription
        }
        let status = SMAppService.mainApp.status
        state.opensAtLogin = status == .enabled
        if on && status == .requiresApproval {
            state.loginMessage = "Allow Picard in System Settings > General > Login Items."
        }
    }
}
