import AppKit
import Foundation
import UniformTypeIdentifiers
import WebKit

private struct PanelStateResponse: Decodable {
    struct Engine: Decodable {
        let state: String?
        let budget: String?
        let config: Config?
    }
    struct Config: Decodable {
        let port: Int?
        let model: String?
    }
    struct Status: Decodable {
        let live_tps: Double?
        let rss_bytes: Double?
        let metal_peak_bytes: Double?
        let slots: Int?
        let experts: Int?
        let thermal: String?
    }
    struct Download: Decodable {
        let active: Bool?
        let percent: Double?
        let repo: String?
    }
    struct Update: Decodable {
        let state: String?
        let has_update: Bool?
        let is_skipped: Bool?
        let latest_version: String?
        let downloaded: Bool?
    }
    let version: String?
    let model: String?
    let api_model: String?
    let engine: Engine?
    let status: Status?
    let download: Download?
    let update: Update?
}

@MainActor
@main
final class SparrowAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, WKScriptMessageHandler {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!
    private var menuHeaderItem: NSMenuItem!
    private var menuMetricsItem: NSMenuItem!
    private var menuToggleLoadItem: NSMenuItem!
    private var menuCopyApiItem: NSMenuItem!
    private var menuUpdateItem: NSMenuItem!

    private var panelProcess: Process?
    private var panelPort: Int = 8787
    private var apiPort: Int = 8000
    private var currentEngineState: String = "unloaded"
    private var pollTimer: Timer?
    private var isQuitting = false
    private var pendingDownloadDestination: URL?
    private var lastMouseDownEvent: NSEvent?
    private var mouseMonitor: Any?

    static func main() {
        let app = NSApplication.shared
        let delegate = SparrowAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupStatusBar()
        setupWindow()
        startEmbeddedPanel()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isQuitting { return .terminateNow }
        isQuitting = true
        pollTimer?.invalidate()
        pollTimer = nil
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
        terminateEmbeddedPanel()
        return .terminateNow
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Hide into menu bar when clicking the red close button (standard macOS utility behavior).
        window.orderOut(nil)
        return false
    }

    // MARK: - Main Menu (enables Cmd+C/V/X/A/Z/W/Q natively inside WKWebView)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Sparrow")
        appMenu.addItem(withTitle: "About Sparrow", action: #selector(openSettingsTab), keyEquivalent: "")
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Sparrow", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Sparrow", action: #selector(quitApp), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Reload Interface", action: #selector(reloadWebView), keyEquivalent: "r")
        viewMenu.addItem(withTitle: "Open in Default Browser", action: #selector(openInBrowser), keyEquivalent: "b")
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Menu Bar (Strata minimal style)

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = makeMenuBarTemplateIcon()
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.title = ""
        }

        statusMenu = NSMenu()
        menuHeaderItem = NSMenuItem(title: "Sparrow · Unloaded", action: nil, keyEquivalent: "")
        menuHeaderItem.isEnabled = false
        menuMetricsItem = NSMenuItem(title: "16GB Low-Memory Local Engine", action: nil, keyEquivalent: "")
        menuMetricsItem.isEnabled = false
        statusMenu.addItem(menuHeaderItem)
        statusMenu.addItem(menuMetricsItem)
        statusMenu.addItem(.separator())

        statusMenu.addItem(withTitle: "Open Sparrow", action: #selector(showWindow), keyEquivalent: "")
        menuToggleLoadItem = NSMenuItem(title: "Load Model", action: #selector(toggleLoadModel), keyEquivalent: "")
        statusMenu.addItem(menuToggleLoadItem)
        statusMenu.addItem(.separator())

        menuCopyApiItem = NSMenuItem(title: "Copy OpenAI API URL", action: #selector(copyApiUrl), keyEquivalent: "")
        statusMenu.addItem(menuCopyApiItem)
        statusMenu.addItem(withTitle: "Open in Browser", action: #selector(openInBrowser), keyEquivalent: "")
        menuUpdateItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        statusMenu.addItem(menuUpdateItem)
        statusMenu.addItem(.separator())
        statusMenu.addItem(withTitle: "Quit Sparrow", action: #selector(quitApp), keyEquivalent: "q")

        statusItem.menu = statusMenu
    }

    private func makeMenuBarTemplateIcon() -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.labelColor.setFill()
            // Minimalist geometric sparrow silhouette
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 2.0, y: 3.5))
            path.curve(to: NSPoint(x: 9.8, y: 12.2),
                       controlPoint1: NSPoint(x: 4.4, y: 9.0),
                       controlPoint2: NSPoint(x: 7.0, y: 11.8))
            path.curve(to: NSPoint(x: 14.5, y: 11.0),
                       controlPoint1: NSPoint(x: 11.8, y: 12.4),
                       controlPoint2: NSPoint(x: 13.4, y: 11.6))
            path.line(to: NSPoint(x: 12.4, y: 9.6))
            path.curve(to: NSPoint(x: 7.8, y: 4.0),
                       controlPoint1: NSPoint(x: 12.2, y: 6.6),
                       controlPoint2: NSPoint(x: 10.3, y: 4.4))
            path.curve(to: NSPoint(x: 2.0, y: 3.5),
                       controlPoint1: NSPoint(x: 5.8, y: 3.6),
                       controlPoint2: NSPoint(x: 3.6, y: 3.3))
            path.close()
            path.fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    // MARK: - Main Window & WKWebView

    private func setupWindow() {
        let rect = NSRect(x: 0, y: 0, width: 1160, height: 780)
        window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Sparrow"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 860, height: 600)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.userContentController.add(self, name: "windowDrag")
        config.userContentController.add(self, name: "appControl")
        config.userContentController.add(self, name: "nativePicker")
        // Inject macos-app class (traffic-light inset) and native header drag / double-click zoom bridge.
        let dragJS = """
        document.documentElement.classList.add('macos-app');
        document.addEventListener('mousedown', function(e) {
          if (e.button !== 0) return;
          var t = e.target;
          if (!t || !t.closest) return;
          if (t.closest('button, a, input, select, textarea, label, summary, [role="button"]')) return;
          var inHeader = Boolean(t.closest('header.top'));
          var inBoot = Boolean(document.body && document.body.dataset.bootSplash === '1');
          var inObBackdrop = Boolean(t.classList && (t.classList.contains('ob-wrap') || t.classList.contains('upd-wrap')));
          var inTopStrip = e.clientY <= 38 && !t.closest('.ob-card, .upd-card, .drawer');
          if (!inHeader && !inBoot && !inObBackdrop && !inTopStrip) return;
          e.preventDefault();
          try {
            window.webkit.messageHandlers.windowDrag.postMessage(e.detail === 2 ? 'zoom' : 'drag');
          } catch (_) {}
        }, true);
        """
        let script = WKUserScript(
            source: dragJS,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(script)

        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            if let self, event.window === self.window {
                self.lastMouseDownEvent = event
            }
            return event
        }

        webView = WKWebView(frame: rect, configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.setValue(false, forKey: "drawsBackground")
        window.contentView = webView

        loadBootSplashHTML()
    }

    private func loadBootSplashHTML() {
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        :root{color-scheme:light dark;--bg:#f7f8fa;--text:#16181d;--muted:#6b7180;--accent:#1aa874}
        @media(prefers-color-scheme:dark){:root{--bg:#0f1114;--text:#eceef2;--muted:#9399a6;--accent:#2fc28a}}
        body{margin:0;height:100vh;display:grid;place-items:center;background:var(--bg);color:var(--text);
             font:14px/1.5 -apple-system,BlinkMacSystemFont,"SF Pro Text","PingFang SC",sans-serif}
        .box{text-align:center}
        .dot{width:10px;height:10px;border-radius:50%;background:var(--accent);display:inline-block;margin-right:8px;
             animation:p 1.1s ease-in-out infinite}
        h1{margin:0 0 8px;font-size:26px;font-weight:800;letter-spacing:-.5px}
        p{margin:0;color:var(--muted);font-size:13.5px}
        @keyframes p{0%,100%{opacity:.35;transform:scale(.9)}50%{opacity:1;transform:scale(1.15)}}
        </style></head><body data-boot-splash="1"><div class="box"><h1><span class="dot"></span>Sparrow</h1><p>Starting local control panel…</p></div></body></html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    // MARK: - Embedded Panel Server Lifecycle

    private func locateRuntimeDir() -> URL? {
        if let res = Bundle.main.resourceURL {
            let bundled = res.appendingPathComponent("runtime")
            if FileManager.default.fileExists(atPath: bundled.appendingPathComponent("panel/server.py").path) {
                return bundled
            }
        }
        // Development fallback: repo root when running binary directly
        let devRoot = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        if FileManager.default.fileExists(atPath: devRoot.appendingPathComponent("panel/server.py").path) {
            return devRoot
        }
        return nil
    }

    private func findAvailablePort(startingAt start: Int) -> Int {
        for candidate in start..<(start + 25) {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            if fd < 0 { continue }
            defer { close(fd) }
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = in_port_t(candidate).bigEndian
            addr.sin_addr.s_addr = inet_addr("127.0.0.1")
            var yes: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
            let bindResult = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if bindResult == 0 { return candidate }
        }
        return start
    }

    private func startEmbeddedPanel() {
        guard let runtimeDir = locateRuntimeDir() else {
            showFatalError("Sparrow runtime directory not found inside app bundle.")
            return
        }
        panelPort = findAvailablePort(startingAt: 8787)

        let bundledPy = runtimeDir.appendingPathComponent("python/bin/python3").path
        let pythonPath = FileManager.default.isExecutableFile(atPath: bundledPy) ? bundledPy : "/usr/bin/python3"
        let serverScript = runtimeDir.appendingPathComponent("panel/server.py").path
        let sparrowExe = runtimeDir.appendingPathComponent("sparrow").path

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Sparrow", isDirectory: true)
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: pythonPath)
        proc.arguments = ["-I", "-B", serverScript, "--port", String(panelPort)]
        proc.currentDirectoryURL = runtimeDir

        var env = ProcessInfo.processInfo.environment
        env["SPARROW_DATA_DIR"] = appSupport.path
        env["SPARROW_EXE"] = sparrowExe
        env["SPARROW_APP_BUNDLE"] = Bundle.main.bundlePath
        env["SPARROW_APP_PID"] = String(ProcessInfo.processInfo.processIdentifier)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        // Ensure standard Homebrew & system PATHs are visible if needed.
        let basePath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (env["PATH"].map { "\($0):\(basePath)" }) ?? basePath
        proc.environment = env

        let logURL = appSupport.appendingPathComponent("desktop-panel.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        if let fh = try? FileHandle(forWritingTo: logURL) {
            fh.seekToEndOfFile()
            proc.standardOutput = fh
            proc.standardError = fh
        }

        do {
            try proc.run()
            panelProcess = proc
            waitForPanelAndLoad(attemptsLeft: 40)
        } catch {
            showFatalError("Failed to start Sparrow panel server: \(error.localizedDescription)")
        }
    }

    private func waitForPanelAndLoad(attemptsLeft: Int) {
        guard !isQuitting else { return }
        guard let url = URL(string: "http://127.0.0.1:\(panelPort)/api/state") else { return }

        var req = URLRequest(url: url)
        req.timeoutInterval = 0.8
        URLSession.shared.dataTask(with: req) { [weak self] _, response, _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isQuitting else { return }
                if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                    if let pageURL = URL(string: "http://127.0.0.1:\(self.panelPort)/") {
                        self.webView.load(URLRequest(url: pageURL))
                    }
                    self.startPollingStatus()
                    return
                }
                if attemptsLeft <= 1 {
                    self.showFatalError("Sparrow panel did not respond on port \(self.panelPort). Check ~/Library/Application Support/Sparrow/desktop-panel.log.")
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    self.waitForPanelAndLoad(attemptsLeft: attemptsLeft - 1)
                }
            }
        }.resume()
    }

    private func terminateEmbeddedPanel() {
        guard let proc = panelProcess, proc.isRunning else { return }
        proc.terminate()
        let deadline = Date().addingTimeInterval(4.0)
        while proc.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if proc.isRunning {
            kill(proc.processIdentifier, SIGKILL)
        }
        panelProcess = nil
    }

    private func showFatalError(_ message: String) {
        let escaped = message
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        let html = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        body{margin:0;height:100vh;display:grid;place-items:center;background:#0f1114;color:#eceef2;
             font:14px/1.6 -apple-system,sans-serif;padding:24px}
        .card{max-width:460px;background:#171a1f;border:1px solid #262a31;border-radius:16px;padding:22px}
        h2{margin:0 0 8px;color:#ff6b6b;font-size:18px}p{margin:0;color:#9399a6}
        </style></head><body><div class="card"><h2>Sparrow Startup Error</h2><p>\(escaped)</p></div></body></html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    // MARK: - Live Menu Bar Telemetry

    private func startPollingStatus() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshMenuBarState()
            }
        }
        refreshMenuBarState()
    }

    private func refreshMenuBarState() {
        guard let url = URL(string: "http://127.0.0.1:\(panelPort)/api/state") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let parsed = try? JSONDecoder().decode(PanelStateResponse.self, from: data) else { return }
            Task { @MainActor [weak self] in
                self?.applyMenuBarState(parsed)
            }
        }.resume()
    }

    private func applyMenuBarState(_ s: PanelStateResponse) {
        let state = s.engine?.state ?? "unloaded"
        currentEngineState = state
        if let p = s.engine?.config?.port { apiPort = p }
        let modelShort = (s.api_model ?? s.model ?? "Qwen4-35B-A3B").split(separator: "/").last.map(String.init) ?? "Qwen4-35B-A3B"
        let tps = s.status?.live_tps
        let peakBytes = s.status?.metal_peak_bytes ?? s.status?.rss_bytes
        let ramStr = peakBytes.map { String(format: "%.1fG", $0 / 1e9) }

        if let button = statusItem.button {
            if s.download?.active == true {
                let pct = Int(round(s.download?.percent ?? 0))
                button.title = " DL \(pct)%"
            } else {
                switch state {
                case "loading":
                    button.title = " Loading…"
                case "ready":
                    if let tps, tps > 0.5 {
                        button.title = String(format: " %.1f t/s", tps)
                    } else if let ramStr {
                        button.title = " \(ramStr)"
                    } else {
                        button.title = " Ready"
                    }
                case "error":
                    button.title = " !"
                default:
                    button.title = ""
                }
            }
        }

        let stateLabel: String
        switch state {
        case "ready": stateLabel = "Running"
        case "loading": stateLabel = "Loading…"
        case "unloading": stateLabel = "Unloading…"
        case "error": stateLabel = "Error"
        default: stateLabel = "Unloaded"
        }
        menuHeaderItem.title = "Sparrow · \(stateLabel) · \(modelShort)"

        var details: [String] = []
        if let slots = s.status?.slots, let experts = s.status?.experts, experts > 0 {
            let pct = Int(round(Double(slots) * 100.0 / Double(experts)))
            details.append("Experts \(pct)%")
        }
        if let ramStr { details.append("RAM \(ramStr)") }
        if let tps, tps > 0.5 { details.append(String(format: "%.1f tok/s", tps)) }
        menuMetricsItem.title = details.isEmpty ? "16GB Low-Memory Local Engine" : details.joined(separator: " · ")

        let isActive = (state == "ready" || state == "loading" || state == "error")
        menuToggleLoadItem.title = isActive ? "Unload Model" : "Load Model"
        menuCopyApiItem.title = "Copy API URL (127.0.0.1:\(apiPort)/v1)"
        if let upd = s.update, upd.has_update == true, upd.is_skipped != true, let ver = upd.latest_version, !ver.isEmpty {
            menuUpdateItem.title = upd.downloaded == true ? "Install Update (v\(ver))…" : "Update Available (v\(ver))…"
        } else {
            menuUpdateItem.title = "Check for Updates…"
        }
    }

    // MARK: - Menu Actions

    @objc private func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openSettingsTab() {
        showWindow()
        webView.evaluateJavaScript("if (typeof show === 'function') show('about');", completionHandler: nil)
    }

    @objc private func checkForUpdates() {
        showWindow()
        webView.evaluateJavaScript("if (typeof window.checkUpdatesFromMenu === 'function') window.checkUpdatesFromMenu();", completionHandler: nil)
    }

    @objc private func reloadWebView() {
        webView.reload()
    }

    @objc private func openInBrowser() {
        if let url = URL(string: "http://127.0.0.1:\(panelPort)/") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func copyApiUrl() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString("http://127.0.0.1:\(apiPort)/v1", forType: .string)
    }

    @objc private func toggleLoadModel() {
        let endpoint = (currentEngineState == "ready" || currentEngineState == "loading" || currentEngineState == "error")
            ? "/api/unload"
            : "/api/load"
        guard let url = URL(string: "http://127.0.0.1:\(panelPort)\(endpoint)") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = "{}".data(using: .utf8)
        URLSession.shared.dataTask(with: req) { [weak self] _, _, _ in
            Task { @MainActor [weak self] in
                self?.refreshMenuBarState()
            }
        }.resume()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - WKScriptMessageHandler (Native Window Drag & Double-Click Zoom)

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "appControl", let action = message.body as? String {
            if action == "relaunchForUpdate" {
                NSApp.terminate(nil)
            }
            return
        }
        if message.name == "nativePicker", let body = message.body as? [String: Any] {
            handleNativePicker(body)
            return
        }
        guard message.name == "windowDrag", let action = message.body as? String else { return }
        if action == "zoom" {
            window.performZoom(nil)
            return
        }
        if action == "drag" {
            guard (NSEvent.pressedMouseButtons & 1) != 0 else { return }
            if let ev = lastMouseDownEvent ?? NSApp.currentEvent {
                window.performDrag(with: ev)
            }
        }
    }

    private func handleNativePicker(_ body: [String: Any]) {
        let reqId = body["reqId"] as? String ?? ""
        let kind = body["kind"] as? String ?? "model_dir"
        let initial = (body["initial"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        let isDir = (kind == "model_dir" || kind == "draft_dir")
        panel.canChooseDirectories = isDir
        panel.canChooseFiles = !isDir
        panel.resolvesAliases = true
        switch kind {
        case "model_dir":
            panel.prompt = "Select"
            panel.message = "Select local model folder (containing .gguf shards or safetensors)"
        case "draft_dir":
            panel.prompt = "Select"
            panel.message = "Select local DFlash2 draft folder (containing config.json & model.safetensors)"
        case "mmproj_file":
            panel.prompt = "Select"
            panel.message = "Select local mmproj-*.gguf file for vision"
            if let ggufType = UTType(filenameExtension: "gguf") {
                panel.allowedContentTypes = [ggufType]
            }
        default:
            panel.prompt = "Select"
            panel.message = "Select local .gguf model file (shard 00001 for split GGUF)"
            if let ggufType = UTType(filenameExtension: "gguf") {
                panel.allowedContentTypes = [ggufType]
            }
        }
        if !initial.isEmpty {
            let expanded = (initial as NSString).expandingTildeInPath
            var isD: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isD) {
                let u = URL(fileURLWithPath: expanded)
                panel.directoryURL = isD.boolValue ? u : u.deletingLastPathComponent()
            }
        }
        panel.beginSheetModal(for: window) { [weak self] result in
            guard let self else { return }
            let pickedPath: String? = (result == .OK) ? panel.url?.path : nil
            let payload: [String: Any] = [
                "reqId": reqId,
                "cancelled": result != .OK,
                "path": pickedPath ?? ""
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload),
               let json = String(data: data, encoding: .utf8) {
                self.webView.evaluateJavaScript("if (typeof window.__onNativePick === 'function') window.__onNativePick(\(json));", completionHandler: nil)
            }
        }
    }

    // MARK: - WKNavigationDelegate & WKUIDelegate (External links + Markdown Export)

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url {
            if url.scheme == "http" || url.scheme == "https" {
                let isLocal = (url.host == "127.0.0.1" || url.host == "localhost") && (url.port == panelPort)
                if !isLocal && navigationAction.navigationType == .linkActivated {
                    NSWorkspace.shared.open(url)
                    decisionHandler(.cancel)
                    return
                }
            }
            if navigationAction.shouldPerformDownload {
                decisionHandler(.download)
                return
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView,
                 runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.beginSheetModal(for: window) { result in
            completionHandler(result == .OK ? panel.urls : nil)
        }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload,
                  decideDestinationUsing response: URLResponse,
                  suggestedFilename: String,
                  completionHandler: @escaping @MainActor (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedFilename.isEmpty ? "sparrow-chat.md" : suggestedFilename
        panel.beginSheetModal(for: window) { result in
            completionHandler(result == .OK ? panel.url : nil)
        }
    }
}
