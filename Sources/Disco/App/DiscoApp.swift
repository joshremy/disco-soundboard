import SwiftUI
import AppKit

@main
struct DiscoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var controller = DiscoController.shared

    var body: some Scene {
        Window("Disco", id: "main") {
            ContentView()
                .environment(controller)
                .frame(minWidth: 1000, minHeight: 600)
        }
        .defaultSize(width: 1280, height: 800)
        // Disco draws its own single top bar (see AppTopBar), so hide the system one.
        .windowStyle(.hiddenTitleBar)
        .commands { DiscoCommands(controller: controller) }

        Settings {
            SettingsView()
                .environment(controller)
                .preferredColorScheme(.dark)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Set the Dock icon explicitly from the bundle, so it shows even if macOS's icon
        // cache is stale (common for apps rebuilt in place during development).
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = icon
        }
        DiscoController.shared.start()
        Updater.shared.checkOnLaunch()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        DiscoController.shared.shutdown()
    }

    /// Files dropped on the Dock icon or opened with Disco: profiles open, audio is added.
    func application(_ application: NSApplication, open urls: [URL]) {
        DiscoController.shared.openFiles(urls)
    }
}

struct DiscoCommands: Commands {
    let controller: DiscoController

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { Updater.shared.checkForUpdates() }
                .disabled(Updater.shared.isBusy)
        }
        CommandGroup(replacing: .undoRedo) {
            Button(controller.library.undoActionName.map { "Undo \($0)" } ?? "Undo") { controller.undo() }
                .keyboardShortcut("z", modifiers: .command)
            Button(controller.library.redoActionName.map { "Redo \($0)" } ?? "Redo") { controller.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .newItem) {
            Button("Add Sounds…") { controller.presentImporter() }
                .keyboardShortcut("o", modifiers: .command)
        }
        CommandMenu("Sound") {
            Button("Play / Stop Selected") {
                if let id = controller.selectedSoundID {
                    controller.trigger(id)
                } else if let id = controller.selectedLibraryID {
                    controller.toggleLibraryPreview(id)
                }
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(controller.selectedSoundID == nil && controller.selectedLibraryID == nil)
            Button("Copy Button") {
                if let id = controller.selectedSoundID { controller.copyButton(id) }
            }
            .disabled(controller.selectedSoundID == nil)
            .help("Also ⌘C when a button is selected")
            Button("Paste Button") { controller.pasteButton() }
                .disabled(!controller.canPaste)
                .help("Pastes onto the next free pad. Also ⌘V, or right-click an empty pad or key.")
            Button("Duplicate Selected Button") {
                if let id = controller.selectedSoundID { controller.duplicate(id) }
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(controller.selectedSoundID == nil)
            Divider()
            Button(controller.selectedSoundID == nil && controller.selectedLibraryID != nil ? "Remove from Library…" : "Remove Selected Button…") {
                if let id = controller.selectedSoundID {
                    controller.requestRemoval(id)
                } else if let id = controller.selectedLibraryID {
                    controller.requestLibraryRemoval(id)
                }
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(controller.selectedSoundID == nil && controller.selectedLibraryID == nil)
            Divider()
            Button("Stop All Sounds") { controller.stopAll() }
                .keyboardShortcut(".", modifiers: .command)
        }
        CommandMenu("Profile") {
            let names = controller.library.profileNames
            ForEach(Array(names.enumerated()), id: \.element) { index, name in
                Toggle(name, isOn: Binding(get: { controller.library.activeProfile == name },
                                           set: { _ in controller.switchProfile(name) }))
                    .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option]) : nil)
            }
            Divider()
            Button("New Profile…") { controller.beginProfilePrompt(.new) }
            Button("Save Profile As…") { controller.beginProfilePrompt(.saveAs) }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            Button("Rename Profile…") { controller.beginProfilePrompt(.rename(controller.library.activeProfile)) }
            Button("Delete Profile…") { controller.requestProfileDeletion(controller.library.activeProfile) }
                .disabled(names.count < 2)
            Divider()
            Button("Import Profile…") { controller.presentProfileImporter() }
            Button("Export Profile…") { controller.presentProfileExporter(controller.library.activeProfile) }
            Button("Show Profiles in Finder") { controller.revealProfiles() }
        }
        CommandGroup(before: .toolbar) {
            Button("Keyboard Layout") { controller.settings.viewMode = .keyboard }
                .keyboardShortcut("1", modifiers: .command)
            Button("Grid Layout") { controller.settings.viewMode = .grid }
                .keyboardShortcut("2", modifiers: .command)
            Button(controller.settings.showLibrary ? "Hide Library" : "Show Library") { controller.toggleLibrary() }
                .keyboardShortcut("s", modifiers: [.control, .command])
            Button(controller.settings.showEditor ? "Hide Editor" : "Show Editor") { controller.toggleEditor() }
                .keyboardShortcut("e", modifiers: .command)
            Divider()
        }
    }
}
