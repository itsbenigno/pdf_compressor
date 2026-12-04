import SwiftUI
import AppKit
import PDFCompressorCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        // Ensure no temporary Undo backups of user PDFs remain on disk after quitting.
        PDFImageCompressor.purgeAllBackups()
    }
}

@main
struct PDFImageCompressorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var viewModel = CompressorViewModel()

    init() {
        // Ensure the app activates properly as a standard foreground macOS GUI app.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("PDF Image Compressor") {
            ContentView(viewModel: viewModel)
                .onAppear {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open PDFs…") {
                    viewModel.openFilePicker()
                }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(viewModel.remainingSlots == 0 || viewModel.isCompressing)

                Divider()

                Button("Compress Listed PDFs") {
                    viewModel.compressAll()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!viewModel.canCompress)

                Toggle("Replace Original Files", isOn: $viewModel.replaceOriginal)
                    .disabled(viewModel.isCompressing)

                Button("Clear List") {
                    viewModel.clearAll()
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(viewModel.items.isEmpty || viewModel.isCompressing)
            }

            CommandGroup(replacing: .help) {
                Button("PDF Image Compressor Quick Guide") {
                    viewModel.showHelpGuide = true
                }
                .keyboardShortcut("?", modifiers: .command)
            }
        }
    }
}
