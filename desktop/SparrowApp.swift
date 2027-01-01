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
                .preferredColorScheme(model.theme.colorScheme)
                .tint(Strata.accent)
                .frame(minWidth: 900, minHeight: 580)
        }
        .defaultSize(width: 1180, height: 780)
        .windowStyle(.hiddenTitleBar)
        .commands {
            SparrowCommands(model: model)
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
    @ObservedObject var model: SparrowModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button(model.L("New Chat", "新建对话")) {
                openWindow(id: "main")
                model.newChat()
            }
            .keyboardShortcut("n", modifiers: .command)
        }
        CommandGroup(replacing: .appSettings) {
            Button(model.L("Settings…", "设置与关于…")) {
                openWindow(id: "main")
                NSApp.activate()
                model.tab = .settings
            }
            .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(after: .appInfo) {
            UpdateButton(model: model)
            Divider()
            Button(model.L("Copy API URL", "复制 API 地址")) {
                model.copyToPasteboard(model.apiBaseURLString, label: model.L("Copied API URL", "已复制 API 地址"))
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
        guard let state = model.state else { return model.L("Starting local panel…", "正在启动本地面板…") }
        var parts: [String] = []
        if let slots = state.status?.slots, let experts = state.status?.experts, experts > 0 {
            parts.append("\(model.L("Experts", "常驻专家")) \(Int((slots / experts * 100).rounded()))%")
        }
        if let current = state.status?.currentMib {
            parts.append(String(format: "RAM %.1f GB", current / 1024))
        }
        if let hit = state.status?.decodeHit {
            parts.append(String(format: "\(model.L("Hit", "命中")) %.0f%%", hit * 100))
        }
        return parts.isEmpty ? model.statusSummary : parts.joined(separator: " · ")
    }

    var body: some View {
        Label(model.shortModelName, systemImage: model.phase.symbol)
        Text(detailLine)
        Divider()
        Button(model.L("Open Sparrow", "打开 Sparrow")) {
            openWindow(id: "main")
            NSApp.activate()
        }
        Button(model.canUnload ? model.L("Unload Model", "卸载模型") : model.L("Load Model", "加载模型")) {
            model.toggleLoad()
        }
        .disabled(!model.canToggleLoad)
        Divider()
        Button("\(model.L("Copy API URL", "复制 API 地址")) (127.0.0.1:\(model.apiPort)/v1)") {
            model.copyToPasteboard(model.apiBaseURLString, label: model.L("Copied API URL", "已复制 API 地址"))
        }
        Divider()
        Button(model.L("Settings…", "设置与关于…")) {
            openWindow(id: "main")
            NSApp.activate()
            model.tab = .settings
        }
        UpdateButton(model: model)
        Divider()
        Button(model.L("Quit Sparrow", "退出 Sparrow")) {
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
        Button(available ? model.L("Update Available…", "发现新版本…") : model.L("Check for Updates…", "检查更新…")) {
            openWindow(id: "main")
            NSApp.activate()
            model.openUpdateModal(checkIfIdle: !available && update?.state != "downloading")
        }
        .disabled(update == nil || model.updating || model.state?.needsOnboarding == true)
    }
}
