import SwiftUI

@main
struct ClipShelfNativeApp: App {
    @StateObject private var store = ClipStore()
    @AppStorage("settings.appearanceMode") private var appearanceModeRaw = AppearanceMode.system.rawValue

    var body: some Scene {
        WindowGroup("ClipShelf", id: "main") {
            ContentView(store: store)
                .frame(minWidth: 1160, minHeight: 760)
                .preferredColorScheme(AppearanceMode(rawValue: appearanceModeRaw)?.colorScheme)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Chụp màn hình") {
                    store.captureInteractiveScreenshot()
                }
                .keyboardShortcut("4", modifiers: [.command, .shift])
            }
        }

        MenuBarExtra("ClipShelf", systemImage: "paperclip.circle.fill") {
            Button("Mở ClipShelf") {
                store.openMainWindow()
            }

            Divider()

            if !store.recentEntriesForQuickPaste.isEmpty {
                Text("Dán nhanh")
                ForEach(store.recentEntriesForQuickPaste.prefix(6)) { entry in
                    Button(entry.title) {
                        store.quickPaste(entry)
                    }
                }
                Divider()
            }

            Toggle("Theo dõi clipboard", isOn: $store.clipboardMonitoringEnabled)
            Toggle("Theo dõi screenshot Desktop", isOn: $store.screenshotMonitoringEnabled)

            Divider()

            Button("Chụp màn hình ngay") {
                store.captureInteractiveScreenshot()
            }

            Button("Thoát") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}
