import SwiftUI
import TuxBoxCore

@main
struct TuxBoxApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 920, minHeight: 620)
        }
        .commands {
            CommandGroup(replacing: .saveItem) {
                Button(appLocalized("Save")) { model.save() }
                    .keyboardShortcut("s")
            }
        }
        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}
