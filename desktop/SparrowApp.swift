import AppKit
import SwiftUI

@main
struct SparrowApp: App {
    @NSApplicationDelegateAdaptor(SparrowAppDelegate.self) private var appDelegate
    @StateObject private var model = SparrowModel.shared

    var body: some Scene {
        Window("Sparrow", id: "main") {
            MainView()
                .environmentObject(model)
                .frame(minWidth: 840, minHeight: 550)
        }
        .defaultSize(width: 1080, height: 720)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            SparrowCommands(model: model)
        }

        Settings {
            SettingsView()
                .environmentObject(model)
        }

        MenuBarExtra {
            MenuBarContent(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class SparrowAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        SparrowModel.shared.bootstrap()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        SparrowModel.shared.shutdown()
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

struct SparrowCommands: Commands {
    let model: SparrowModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Chat") {
                openWindow(id: "main")
                model.newChat()
            }
            .keyboardShortcut("n", modifiers: .command)
        }
        CommandGroup(after: .appInfo) {
            UpdateButton(model: model)
            Divider()
            Button("Copy API URL") {
                model.copyToPasteboard(model.apiBaseURLString, label: "Copied API URL")
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .help) {
            Button("Sparrow on GitHub") {
                if let url = URL(string: "https://github.com/YanTianlong-01/sparrow") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}

struct MenuBarLabel: View {
    @ObservedObject var model: SparrowModel

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "bird.fill")
            if !model.menuBarTitle.isEmpty {
                Text(model.menuBarTitle)
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
            }
        }
    }
}

struct MenuBarContent: View {
    @ObservedObject var model: SparrowModel
    @Environment(\.openWindow) private var openWindow

    private var detailLine: String {
        guard let state = model.state else { return "Starting local panel…" }
        var parts: [String] = []
        if let slots = state.status?.slots, let experts = state.status?.experts, experts > 0 {
            parts.append("Experts \(Int((slots / experts * 100).rounded()))%")
        }
        if let current = state.status?.currentMib {
            parts.append(String(format: "RAM %.1f GB", current / 1024))
        }
        if let hit = state.status?.decodeHit {
            parts.append(String(format: "Hit %.0f%%", hit * 100))
        }
        return parts.isEmpty ? model.statusSummary : parts.joined(separator: " · ")
    }

    var body: some View {
        Label(model.shortModelName, systemImage: model.phase.symbol)
        Text(detailLine)
        Divider()
        Button("Open Sparrow") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Button(model.canUnload ? "Unload Model" : "Load Model") {
            model.toggleLoad()
        }
        .disabled(!model.canToggleLoad)
        Divider()
        Button("Copy API URL (127.0.0.1:\(model.apiPort)/v1)") {
            model.copyToPasteboard(model.apiBaseURLString, label: "Copied API URL")
        }
        Divider()
        SettingsLink { Text("Settings…") }
        UpdateButton(model: model)
        Divider()
        Button("Quit Sparrow") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

struct UpdateButton: View {
    @ObservedObject var model: SparrowModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let update = model.state?.update
        let available = update?.hasUpdate == true && update?.isSkipped == false
        Button(available ? "Update Available…" : "Check for Updates…") {
            openWindow(id: "main")
            NSApp.activate()
            model.showingUpdate = true
            if !available && update?.state != "downloading" { model.updateAction("check") }
        }
        .disabled(update == nil || model.updating || model.state?.needsOnboarding == true)
    }
}
