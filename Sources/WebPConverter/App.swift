import AppKit
import SwiftUI

@main
struct WebPConverterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let model = ConverterModel.shared

    var body: some Scene {
        Window("WebP Конвертер", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1040, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Добавить файлы…") { model.pickFiles() }
                    .keyboardShortcut("o")
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Файлы, перетащенные на иконку в Dock или открытые через «Открыть в программе».
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in ConverterModel.shared.add(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
