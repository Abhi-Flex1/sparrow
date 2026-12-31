import AppKit
import Foundation
import UniformTypeIdentifiers

enum RunPhase: String {
    case unloaded, loading, unloading, error, idle, queued, reading, generating, offline

    var title: String {
        switch self {
        case .unloaded: return "Unloaded"
        case .loading: return "Loading…"
        case .unloading: return "Unloading…"
        case .error: return "Error"
        case .idle: return "Ready"
        case .queued: return "Queued"
        case .reading: return "Prefilling…"
        case .generating: return "Generating…"
        case .offline: return "Panel offline"
        }
    }
}

struct ContextInfo {
    var used: Double
    var limit: Double
    var fraction: Double
    var exact: Bool
    var cached: Int
}

@MainActor
final class SparrowModel: ObservableObject {
    static let shared = SparrowModel()

    // Panel connection
    @Published var state: PanelState?
    @Published var panelReady = false
    @Published var panelOnline = false
    @Published var panelError: String?
    @Published var logs: [String] = []
    @Published var toast: String?

    // Chat
    @Published var conversations: [Conversation] = []
    @Published var activeConversationID: String?
    @Published var section: SidebarSection = .chat
    @Published var draftText = ""
    @Published var composeRequest = UUID()
    @Published var pendingAttachments: [ChatAttachment] = []
    @Published var isSending = false
    @Published var streamingMessageID: String?
    @Published var chatSettings: ChatSettings
    @Published var onboardingDismissed = false
    @Published var showingUpdate = false
    @Published var updateError: String?
    @Published var updating = false

    private(set) var panelClient: PanelClient?
    private(set) var panelPort = 8787
    private var panelProcess: Process?
    private var panelLogHandle: FileHandle?
    private var runtimeDir: URL?
    private var pollTask: Task<Void, Never>?
    private var chatTask: Task<Void, Never>?
    private var drafts: [String: (String, [ChatAttachment])] = [:]
    private var streamingConversationID: String?
    private var bootstrapped = false
    private var toastToken = 0

    private var appSupportURL: URL {
        if Bundle.main.bundleIdentifier == nil,
           let path = ProcessInfo.processInfo.environment["SPARROW_DATA_DIR"] {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("Sparrow", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var conversationsURL: URL {
        appSupportURL.appendingPathComponent("native-conversations.json")
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: "sparrowNativeChatSettings"),
           let decoded = try? JSONDecoder().decode(ChatSettings.self, from: data) {
            chatSettings = decoded
        } else {
            chatSettings = ChatSettings()
        }
        loadConversations()
    }

    // MARK: - Panel lifecycle

    func bootstrap() {
        guard !bootstrapped else { return }
        bootstrapped = true
        guard locateRuntimeDir() else {
            panelError = "Sparrow runtime directory not found inside the app bundle."
            return
        }
        startPanelProcess()
        Task { [weak self] in
            await self?.waitForPanel()
        }
    }

    func retryStartup() {
        pollTask?.cancel()
        pollTask = nil
        if let proc = panelProcess, proc.isRunning {
            proc.terminate()
        }
        panelProcess = nil
        panelClient = nil
        panelReady = false
        panelOnline = false
        panelError = nil
        bootstrapped = false
        bootstrap()
    }

    func shutdown() {
        if isSending { saveConversations() }
        pollTask?.cancel()
        pollTask = nil
        chatTask?.cancel()
        chatTask = nil
        if let proc = panelProcess, proc.isRunning {
            proc.terminate()
            let deadline = Date().addingTimeInterval(4.0)
            while proc.isRunning && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            if proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
        }
        panelProcess = nil
        try? panelLogHandle?.close()
        panelLogHandle = nil
    }

    private func locateRuntimeDir() -> Bool {
        if let res = Bundle.main.resourceURL {
            let bundled = res.appendingPathComponent("runtime", isDirectory: true)
            if FileManager.default.fileExists(atPath: bundled.appendingPathComponent("panel/server.py").path) {
                runtimeDir = bundled
                return true
            }
        }
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        if FileManager.default.fileExists(atPath: cwd.appendingPathComponent("panel/server.py").path) {
            runtimeDir = cwd
            return true
        }
        return false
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
            let result = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if result == 0 { return candidate }
        }
        return start
    }

    private func startPanelProcess() {
        guard let runtimeDir else { return }
        panelPort = findAvailablePort(startingAt: 8787)

        let bundledPy = runtimeDir.appendingPathComponent("python/bin/python3").path
        let pythonPath = FileManager.default.isExecutableFile(atPath: bundledPy) ? bundledPy : "/usr/bin/python3"
        let serverScript = runtimeDir.appendingPathComponent("panel/server.py").path
        let sparrowExe = runtimeDir.appendingPathComponent("sparrow").path

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: pythonPath)
        proc.arguments = ["-I", "-B", serverScript, "--port", String(panelPort)]
        proc.currentDirectoryURL = runtimeDir

        var env = ProcessInfo.processInfo.environment
        env["SPARROW_DATA_DIR"] = appSupportURL.path
        env["SPARROW_EXE"] = sparrowExe
        env["SPARROW_APP_BUNDLE"] = Bundle.main.bundlePath
        env["SPARROW_APP_PID"] = String(ProcessInfo.processInfo.processIdentifier)
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        let basePath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = (env["PATH"].map { "\($0):\(basePath)" }) ?? basePath
        proc.environment = env

        let logURL = appSupportURL.appendingPathComponent("desktop-panel.log")
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        if let fh = try? FileHandle(forWritingTo: logURL) {
            fh.seekToEndOfFile()
            proc.standardOutput = fh
            proc.standardError = fh
            panelLogHandle = fh
        }

        do {
            try proc.run()
            panelProcess = proc
        } catch {
            panelError = "Failed to start Sparrow panel server: \(error.localizedDescription)"
        }
    }

    private func waitForPanel() async {
        let base = URL(string: "http://127.0.0.1:\(panelPort)/")!
        var request = URLRequest(url: base.appendingPathComponent("api/state"))
        request.timeoutInterval = 0.8
        request.cachePolicy = .reloadIgnoringLocalCacheData

        for _ in 0..<80 {
            if panelProcess?.isRunning == false {
                break
            }
            if let (data, response) = try? await URLSession.shared.data(for: request),
               let http = response as? HTTPURLResponse, http.statusCode == 200,
               let initial = try? PanelClient.decoder.decode(PanelState.self, from: data) {
                panelClient = PanelClient(baseURL: base)
                state = initial
                panelReady = true
                panelOnline = true
                startPolling()
                return
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        if panelError == nil {
            panelError = "Sparrow panel did not respond on port \(panelPort). Check ~/Library/Application Support/Sparrow/desktop-panel.log."
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                if let self { await self.refreshStateOnce() }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func refreshStateOnce() async {
        guard let client = panelClient else { return }
        do {
            let newState = try await client.fetchState()
            state = newState
            panelOnline = true
            panelError = nil
        } catch {
            panelOnline = false
            if panelProcess?.isRunning == false {
                panelError = "The local service stopped unexpectedly."
                pollTask?.cancel()
                panelReady = false
            }
        }
    }

    func refreshLogs() async {
        guard let client = panelClient else { return }
        if let lines = try? await client.fetchLogs() {
            logs = lines
        }
    }

    // MARK: - Derived state

    var phase: RunPhase {
        guard let state else { return .offline }
        if !panelReady || !panelOnline { return .offline }
        let engine = state.engine
        switch engine?.state ?? "" {
        case "loading": return .loading
        case "unloading": return .unloading
        case "error": return .error
        case "unloaded" where state.external != true: return .unloaded
        default: break
        }
        if let queued = state.status?.queued, queued > 0 { return .queued }
        if let active = engine?.active {
            return active.phase == "generating" ? .generating : .reading
        }
        if state.external == true, let active = state.status?.active, active > 0 { return .generating }
        return .idle
    }

    var externalEngine: Bool { state?.external == true }

    var canUnload: Bool {
        let s = state?.engine?.state
        return s == "loading" || s == "ready" || s == "error"
    }

    var canToggleLoad: Bool {
        guard panelReady, panelOnline else { return false }
        if state?.engine?.state == "unloading" { return false }
        if externalEngine && !canUnload { return false }
        return true
    }

    var isUsable: Bool {
        guard panelReady, panelOnline else { return false }
        return state?.engine?.state == "ready" || externalEngine
    }

    var shortModelName: String {
        let raw = state?.apiModel ?? state?.model ?? "Qwen4-35B-A3B"
        return raw.split(separator: "/").last.map(String.init) ?? raw
    }

    var apiPort: Int {
        state?.engine?.config?.port ?? state?.settings?.port ?? 8000
    }

    var apiBaseURLString: String { "http://127.0.0.1:\(apiPort)/v1" }
    var apiRootURLString: String { "http://127.0.0.1:\(apiPort)" }

    var menuBarTitle: String {
        guard let state else { return "" }
        if state.download?.active == true {
            return "\(Int((state.download?.percent ?? 0).rounded()))%"
        }
        switch phase {
        case .loading: return "Loading…"
        case .unloading: return "Unloading"
        case .error: return "Error"
        case .reading: return "Prefill"
        case .generating: return "Generating"
        case .queued: return "Queued"
        case .idle: return "Ready"
        default: return ""
        }
    }

    var statusSummary: String {
        guard let state else { return "Starting local panel…" }
        switch phase {
        case .unloaded: return "Engine is not loaded."
        case .loading:
            if let a = state.engine?.attempts?.last {
                return "Starting: attempt \(state.engine?.attempts?.count ?? 1), budget \(a.budget ?? "—"), reclaimable \(Fmt.mib(a.reclaimableBefore ?? 0)) MiB"
            }
            return "Starting engine…"
        case .unloading: return "Unloading engine…"
        case .error: return state.engine?.error ?? "Engine error"
        case .reading:
            if let a = state.engine?.active {
                let cached = (a.cached ?? 0) > 0 ? " (\(Fmt.number(a.cached ?? 0)) cached)" : ""
                let secs = Date().timeIntervalSince1970 - (a.since ?? Date().timeIntervalSince1970)
                return "Prefilling \(Fmt.number(a.input ?? 0)) tokens\(cached) · \(Int(max(0, secs)))s elapsed"
            }
            return "Prefilling…"
        case .generating:
            if let a = state.engine?.active {
                return "Generating · \(Fmt.number(a.input ?? 0)) token prompt"
            }
            return "Generating response…"
        case .queued:
            return "\(Int(state.status?.queued ?? 0)) queued"
        case .idle:
            return externalEngine ? "Connected to an external Sparrow engine." : "Ready for requests."
        case .offline:
            return "Local panel is offline."
        }
    }

    // MARK: - Engine actions

    func updateAction(_ action: String, payload: [String: Any] = [:]) {
        guard let client = panelClient, !updating else { return }
        updating = true
        updateError = nil
        Task {
            defer { updating = false }
            do {
                let result = try await client.post("/api/update/\(action)", json: payload)
                guard result.ok == true else {
                    updateError = result.message ?? "Couldn’t complete the update."
                    return
                }
                if action == "install" { NSApp.terminate(nil); return }
                if action == "skip" { showingUpdate = false }
                await refreshStateOnce()
            } catch { updateError = error.localizedDescription }
        }
    }

    func showToast(_ message: String) {
        toastToken += 1
        let token = toastToken
        toast = message
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if let self, self.toastToken == token {
                self.toast = nil
            }
        }
    }

    func toggleLoad() {
        guard panelClient != nil, canToggleLoad else { return }
        let unload = canUnload
        Task {
            do {
                let result = try await panelClient!.post(unload ? "/api/unload" : "/api/load")
                if let message = result.message { showToast(message) }
            } catch {
                showToast(error.localizedDescription)
            }
            await refreshStateOnce()
        }
    }

    func cancelDownload() {
        guard let client = panelClient else { return }
        Task {
            do {
                let result = try await client.post("/api/cancel-download")
                if let message = result.message { showToast(message) }
            } catch {
                showToast(error.localizedDescription)
            }
            await refreshStateOnce()
        }
    }

    func saveSettings(_ draft: SettingsDraft) async -> APIResult {
        guard let client = panelClient else {
            return APIResult(ok: false, message: "Panel is not ready.", cleanedBytes: nil, checks: nil, path: nil, cancelled: nil, summaryEn: nil, warn: nil, mmproj: nil)
        }
        do {
            let result = try await client.post("/api/settings", json: draft.payload())
            await refreshStateOnce()
            return result
        } catch {
            return failedResult(error)
        }
    }

    func loadWithDraft(_ draft: SettingsDraft) async -> APIResult {
        guard let client = panelClient else { return failedResultMessage("Panel is not ready.") }
        let endpoint = canUnload ? "/api/reload" : "/api/load"
        do {
            let result = try await client.post(endpoint, json: draft.payload(), timeout: 180)
            await refreshStateOnce()
            return result
        } catch {
            return failedResult(error)
        }
    }

    func completeOnboarding(payload: [String: Any], loadNow: Bool) async -> APIResult {
        guard let client = panelClient else { return failedResultMessage("Panel is not ready.") }
        do {
            let result = try await client.post(loadNow ? "/api/load" : "/api/settings", json: payload, timeout: 180)
            if result.ok == true { onboardingDismissed = true }
            await refreshStateOnce()
            return result
        } catch {
            return failedResult(error)
        }
    }

    func setupAgentDsh() async -> APIResult {
        guard let client = panelClient else { return failedResultMessage("Panel is not ready.") }
        do {
            return try await client.post("/api/setup-agent", json: ["agent": "dsh"], timeout: 30)
        } catch {
            return failedResult(error)
        }
    }

    func testAgent() async -> APIResult {
        guard let client = panelClient else { return failedResultMessage("Panel is not ready.") }
        do {
            return try await client.post("/api/test-agent", timeout: 150)
        } catch {
            return failedResult(error)
        }
    }

    private func failedResult(_ error: Error) -> APIResult {
        failedResultMessage(error.localizedDescription)
    }

    private func failedResultMessage(_ message: String) -> APIResult {
        APIResult(ok: false, message: message, cleanedBytes: nil, checks: nil, path: nil, cancelled: nil, summaryEn: nil, warn: nil, mmproj: nil)
    }

    func copyToPasteboard(_ value: String, label: String = "Copied") {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(value, forType: .string)
        showToast(label)
    }

    // MARK: - Conversations

    private func loadConversations() {
        if let data = try? Data(contentsOf: conversationsURL),
           let decoded = try? JSONDecoder().decode([Conversation].self, from: data) {
            conversations = decoded
        }
        if let saved = UserDefaults.standard.string(forKey: "sparrowNativeActiveConv"),
           conversations.contains(where: { $0.id == saved }) {
            activeConversationID = saved
        } else if let first = conversations.first {
            activeConversationID = first.id
        }
    }

    func saveConversations() {
        let slim = conversations.sorted { $0.updatedAt > $1.updatedAt }.map { conv -> Conversation in
            var copy = conv
            copy.messages = conv.messages.map { msg in
                var m = msg
                m.attachments = msg.attachments?.map { att in
                    var a = att
                    if a.kind == "image" || a.kind == "pdf" { a.dataUrl = nil }
                    if let text = a.text, text.count > 24000 { a.text = String(text.prefix(24000)) }
                    return a
                }
                return m
            }
            return copy
        }
        do {
            try JSONEncoder().encode(slim).write(to: conversationsURL, options: .atomic)
        } catch {
            showToast("Couldn’t save conversations: \(error.localizedDescription)")
        }
        if let id = activeConversationID {
            UserDefaults.standard.set(id, forKey: "sparrowNativeActiveConv")
        } else {
            UserDefaults.standard.removeObject(forKey: "sparrowNativeActiveConv")
        }
    }

    var activeConversation: Conversation? {
        guard let id = activeConversationID else { return nil }
        return conversations.first(where: { $0.id == id })
    }

    var activeMessages: [ChatMessage] {
        activeConversation?.messages ?? []
    }

    func saveChatSettings() {
        if let data = try? JSONEncoder().encode(chatSettings) {
            UserDefaults.standard.set(data, forKey: "sparrowNativeChatSettings")
        }
    }

    func resetChatSettings() {
        chatSettings = ChatSettings()
        saveChatSettings()
    }

    private func deriveTitle(from messages: [ChatMessage]) -> String {
        guard let first = messages.first(where: { $0.role == "user" }) else { return "" }
        var raw = first.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty, let atts = first.attachments {
            raw = atts.map(\.name).joined(separator: ", ")
        }
        let collapsed = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return String(collapsed.prefix(38))
    }

    private func switchDraft(to id: String?) {
        let current = activeConversationID ?? "new"
        let next = id ?? "new"
        guard current != next else { return }
        drafts[current] = (draftText, pendingAttachments)
        (draftText, pendingAttachments) = drafts.removeValue(forKey: next) ?? ("", [])
        activeConversationID = id
    }

    func newChat() {
        section = .chat
        composeRequest = UUID()
        switchDraft(to: nil)
        saveConversations()
    }

    func selectConversation(_ id: String) {
        section = .chat
        if id == activeConversationID { return }
        switchDraft(to: id)
        saveConversations()
    }

    func deleteConversation(_ id: String) {
        if streamingConversationID == id && isSending { stopGeneration() }
        conversations.removeAll { $0.id == id }
        if activeConversationID == id {
            switchDraft(to: conversations.first?.id)
        }
        drafts[id] = nil
        saveConversations()
    }

    private func ensureActiveConversation() -> String {
        if let id = activeConversationID, conversations.contains(where: { $0.id == id }) {
            return id
        }
        var conv = Conversation()
        conv.id = "c_" + UUID().uuidString
        conversations.insert(conv, at: 0)
        activeConversationID = conv.id
        return conv.id
    }

    // MARK: - Attachments

    func addAttachments(urls: [URL]) {
        for url in urls {
            let name = url.lastPathComponent
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            let size = Double(values?.fileSize ?? 0)
            if size > 20 * 1024 * 1024 {
                showToast("\(name): file exceeds 20 MB")
                continue
            }
            guard let data = try? Data(contentsOf: url) else {
                showToast("\(name): cannot read file")
                continue
            }
            let ext = url.pathExtension.lowercased()
            let type = UTType(filenameExtension: ext)
            let isImage = type?.conforms(to: .image) == true || ["png", "jpg", "jpeg", "webp", "gif", "bmp", "heic", "tiff"].contains(ext)
            let isPDF = type?.conforms(to: .pdf) == true || ext == "pdf"
            if isImage {
                let mime = type?.preferredMIMEType ?? "image/png"
                let dataUrl = "data:\(mime);base64,\(data.base64EncodedString())"
                pendingAttachments.append(ChatAttachment(name: name, kind: "image", mime: mime, size: size, text: nil, dataUrl: dataUrl))
            } else if isPDF {
                let dataUrl = "data:application/pdf;base64,\(data.base64EncodedString())"
                pendingAttachments.append(ChatAttachment(name: name, kind: "pdf", mime: "application/pdf", size: size, text: nil, dataUrl: dataUrl))
            } else {
                let isText = type?.conforms(to: .text) == true || Self.textExtensions.contains(ext)
                let hasNUL = data.prefix(8192).contains(0)
                if isText || (size <= 2 * 1024 * 1024 && !hasNUL) {
                    if hasNUL {
                        showToast("\(name): unsupported file type")
                        continue
                    }
                    let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
                    pendingAttachments.append(ChatAttachment(name: name, kind: "text", mime: type?.preferredMIMEType ?? "text/plain", size: size, text: text, dataUrl: nil))
                } else {
                    showToast("\(name): unsupported file type")
                }
            }
        }
    }

    func addAttachmentURLs(_ urls: [URL]) {
        addAttachments(urls: urls)
    }

    func removeAttachment(_ id: String) {
        pendingAttachments.removeAll { $0.id == id }
    }

    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "json", "csv", "tsv", "xml", "yaml", "yml", "toml", "ini", "cfg", "conf",
        "log", "py", "js", "mjs", "cjs", "ts", "tsx", "jsx", "html", "htm", "css", "scss", "less", "c", "cc",
        "cpp", "cxx", "h", "hpp", "mm", "m", "swift", "rs", "go", "java", "kt", "kts", "rb", "php", "sh",
        "bash", "zsh", "fish", "sql", "diff", "patch", "cmake", "tex", "bib", "r", "lua", "zig", "metal"
    ]

    // MARK: - Chat streaming

    private func buildApiUserContent(_ message: ChatMessage) -> Any {
        var textBlocks: [String] = []
        var mediaParts: [[String: Any]] = []
        for att in message.attachments ?? [] {
            if att.kind == "text", let text = att.text {
                textBlocks.append("<file name=\"\(att.name)\">\n\(text)\n</file>")
            } else if att.kind == "image", let url = att.dataUrl {
                mediaParts.append(["type": "image_url", "image_url": ["url": url]])
            } else if att.kind == "pdf", let url = att.dataUrl {
                mediaParts.append(["type": "file", "file": ["file_data": url]])
            }
        }
        let combined = [textBlocks.joined(separator: "\n\n"), message.content]
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
        if mediaParts.isEmpty {
            return combined.isEmpty ? " " : combined
        }
        var parts: [[String: Any]] = []
        if !combined.isEmpty {
            parts.append(["type": "text", "text": combined])
        }
        parts.append(contentsOf: mediaParts)
        return parts
    }

    func sendMessage(_ rawText: String) {
        guard !isSending else { return }
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = pendingAttachments
        guard !text.isEmpty || !attachments.isEmpty else { return }
        guard isUsable else {
            showToast("Load the model before chatting.")
            return
        }
        guard panelClient != nil else { return }

        let convID = ensureActiveConversation()
        guard let convIndex = conversations.firstIndex(where: { $0.id == convID }) else { return }

        let userMsg = ChatMessage(role: "user", content: text, attachments: attachments.isEmpty ? nil : attachments)
        let assistantMsg = ChatMessage(role: "assistant", content: "", reasoning: "")
        conversations[convIndex].messages.append(userMsg)
        conversations[convIndex].messages.append(assistantMsg)
        let title = deriveTitle(from: conversations[convIndex].messages)
        if !title.isEmpty { conversations[convIndex].title = title }
        conversations[convIndex].updatedAt = Date().timeIntervalSince1970 * 1000

        let history = conversations[convIndex].messages.dropLast()
        let keepThinking = chatSettings.effort != "none" && chatSettings.preserveThinking
        var apiMessages: [[String: Any]] = []
        for msg in history {
            if msg.error != nil { continue }
            var item: [String: Any] = ["role": msg.role]
            if msg.role == "user" {
                item["content"] = buildApiUserContent(msg)
            } else {
                item["content"] = msg.content
                if keepThinking, let reasoning = msg.reasoning, !reasoning.isEmpty {
                    item["reasoning_content"] = reasoning
                }
            }
            apiMessages.append(item)
        }
        var body: [String: Any] = [
            "messages": apiMessages,
            "reasoning_effort": chatSettings.effort,
            "preserve_thinking": keepThinking,
            "temperature": chatSettings.temperature,
            "top_p": chatSettings.topP,
            "top_k": Int(chatSettings.topK)
        ]
        if let maxTokens = Int(chatSettings.maxTokens), maxTokens > 0 {
            body["max_tokens"] = maxTokens
        }
        if let seed = Int(chatSettings.seed), !chatSettings.seed.isEmpty {
            body["seed"] = seed
        }

        pendingAttachments = []
        streamingMessageID = assistantMsg.id
        streamingConversationID = convID
        isSending = true
        saveConversations()

        chatTask = Task { [weak self] in
            await self?.performStream(body: body, convID: convID, msgID: assistantMsg.id, start: Date())
        }
    }

    func stopGeneration() {
        chatTask?.cancel()
    }

    private func updateAssistant(convID: String, msgID: String, content: String, reasoning: String) {
        guard let ci = conversations.firstIndex(where: { $0.id == convID }),
              let mi = conversations[ci].messages.firstIndex(where: { $0.id == msgID }) else { return }
        conversations[ci].messages[mi].content = content
        conversations[ci].messages[mi].reasoning = reasoning
    }

    private func performStream(body: [String: Any], convID: String, msgID: String, start: Date) async {
        guard let client = panelClient else { return }
        defer {
            isSending = false
            streamingMessageID = nil
            streamingConversationID = nil
            chatTask = nil
            saveConversations()
            Task { [weak self] in await self?.refreshStateOnce() }
        }

        var request = URLRequest(url: client.baseURL.appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 900
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } catch {
            markAssistantError(convID: convID, msgID: msgID, message: error.localizedDescription)
            return
        }

        var assistantContent = ""
        var assistantReasoning = ""
        var usage: ChatUsage?
        var finishReason: String?
        var firstTokenDate: Date?
        var thinkEndDate: Date?
        var cancelled = false
        var errorMessage: String?

        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw PanelClientError.invalidResponse
            }
            if !(200..<300).contains(http.statusCode) {
                var raw = ""
                for try await line in bytes.lines {
                    raw += line
                }
                if let data = raw.data(using: .utf8),
                   let result = try? PanelClient.decoder.decode(APIResult.self, from: data),
                   let message = result.message {
                    throw PanelClientError.server(message)
                }
                throw PanelClientError.badStatus(http.statusCode, raw)
            }
            for try await line in bytes.lines {
                if Task.isCancelled {
                    cancelled = true
                    break
                }
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.hasPrefix("data:") else { continue }
                let payload = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { break }
                if payload.isEmpty { continue }
                guard let data = payload.data(using: .utf8),
                      let chunk = try? PanelClient.decoder.decode(ChatStreamChunk.self, from: data) else { continue }
                if let u = chunk.usage {
                    usage = ChatUsage(
                        promptTokens: u.promptTokens ?? 0,
                        completionTokens: u.completionTokens ?? 0,
                        totalTokens: u.totalTokens ?? ((u.promptTokens ?? 0) + (u.completionTokens ?? 0)),
                        cachedTokens: u.promptTokensDetails?.cachedTokens ?? 0
                    )
                }
                for choice in chunk.choices ?? [] {
                    if let reasoning = choice.delta?.reasoningContent, !reasoning.isEmpty {
                        if firstTokenDate == nil { firstTokenDate = Date() }
                        assistantReasoning += reasoning
                        updateAssistant(convID: convID, msgID: msgID, content: assistantContent, reasoning: assistantReasoning)
                    }
                    if let content = choice.delta?.content, !content.isEmpty {
                        if firstTokenDate == nil { firstTokenDate = Date() }
                        if !assistantReasoning.isEmpty && thinkEndDate == nil { thinkEndDate = Date() }
                        assistantContent += content
                        updateAssistant(convID: convID, msgID: msgID, content: assistantContent, reasoning: assistantReasoning)
                    }
                    if let finish = choice.finishReason, !finish.isEmpty {
                        finishReason = finish
                    }
                }
            }
            if Task.isCancelled { cancelled = true }
        } catch is CancellationError {
            cancelled = true
        } catch let urlError as URLError where urlError.code == .cancelled {
            cancelled = true
        } catch {
            errorMessage = error.localizedDescription
        }

        let endDate = Date()
        if !cancelled && errorMessage == nil && assistantContent.isEmpty && assistantReasoning.isEmpty {
            errorMessage = "The model returned an empty response. Try sending your message again."
        }
        let completionTokens = usage?.completionTokens
        let ttft = firstTokenDate.map { $0.timeIntervalSince(start) }
        let elapsed = firstTokenDate.map { endDate.timeIntervalSince($0) }
        let tps: Double? = {
            guard let n = completionTokens, n > 0, let elapsed, elapsed > 0 else { return nil }
            return Double(n) / elapsed
        }()

        var metaParts: [String] = []
        if let n = completionTokens { metaParts.append("\(n) tok") }
        if let ttft { metaParts.append(String(format: "TTFT %.1fs", ttft)) }
        if let tps { metaParts.append(String(format: "%.1f tok/s", tps)) }
        if cancelled {
            metaParts.append("Stopped")
        } else if finishReason == "length" {
            metaParts.append("Hit limit")
        }

        guard let ci = conversations.firstIndex(where: { $0.id == convID }),
              let mi = conversations[ci].messages.firstIndex(where: { $0.id == msgID }) else { return }
        conversations[ci].messages[mi].content = assistantContent
        conversations[ci].messages[mi].reasoning = assistantReasoning
        if let firstTokenDate, let thinkEndDate {
            conversations[ci].messages[mi].reasoningS = thinkEndDate.timeIntervalSince(firstTokenDate)
        }
        conversations[ci].messages[mi].stopped = cancelled ? true : nil
        conversations[ci].messages[mi].error = errorMessage
        conversations[ci].messages[mi].meta = errorMessage == nil && !metaParts.isEmpty ? metaParts.joined(separator: " · ") : nil
        if let usage {
            conversations[ci].usage = usage
        } else if !assistantContent.isEmpty {
            let roughCompletion = Int(Double(assistantContent.count) / 3.0)
            var u = conversations[ci].usage ?? ChatUsage()
            u.completionTokens = max(u.completionTokens, roughCompletion)
            conversations[ci].usage = u
        }
        conversations[ci].updatedAt = Date().timeIntervalSince1970 * 1000
        if conversations[ci].title.isEmpty {
            conversations[ci].title = deriveTitle(from: conversations[ci].messages)
        }
    }

    private func markAssistantError(convID: String, msgID: String, message: String) {
        guard let ci = conversations.firstIndex(where: { $0.id == convID }),
              let mi = conversations[ci].messages.firstIndex(where: { $0.id == msgID }) else { return }
        conversations[ci].messages[mi].error = message
    }

    // MARK: - Context estimate

    func contextInfo(draft: String) -> ContextInfo {
        let cfg = state?.engine?.config ?? state?.settings
        let limit = state?.status?.contextTokens ?? Fmt.contextTokens(cfg?.context)
        let conv = activeConversation
        var used: Double = 0
        let exact = conv?.usage != nil
        if let usage = conv?.usage, (usage.promptTokens + usage.completionTokens) > 0 {
            used = Double(usage.promptTokens + usage.completionTokens)
        } else if let messages = conv?.messages, !messages.isEmpty {
            used = estimateTokens(messages)
        }
        var draftChars = Double(draft.count)
        var extra = 0.0
        for att in pendingAttachments {
            switch att.kind {
            case "text": draftChars += Double((att.text ?? "").count) + Double(att.name.count) + 32
            case "image": extra += 768
            case "pdf": extra += 1536
            default: break
            }
        }
        used += ceil(draftChars / 3.0) + extra
        let fraction = limit > 0 ? max(0, min(1, used / limit)) : 0
        return ContextInfo(used: used, limit: limit, fraction: fraction, exact: exact, cached: conv?.usage?.cachedTokens ?? 0)
    }

    private func estimateTokens(_ messages: [ChatMessage]) -> Double {
        var chars = 0.0
        var extra = 0.0
        for m in messages {
            if m.error != nil { continue }
            chars += Double(m.content.count + (m.reasoning?.count ?? 0))
            for att in m.attachments ?? [] {
                switch att.kind {
                case "text": chars += Double(att.text?.count ?? 0)
                case "image": extra += 768
                case "pdf": extra += 1536
                default: break
                }
            }
        }
        return ceil(chars / 3.0) + extra
    }

    // MARK: - Export

    func saveChatMarkdown(to url: URL) throws {
        let messages = activeMessages
        var parts: [String] = []
        for m in messages {
            if m.role == "user" {
                parts.append("## User\n\n\(m.content)")
            } else {
                var block = "## Sparrow\n\n\(m.content)"
                if let meta = m.meta, !meta.isEmpty {
                    block += "\n\n_\(meta)_"
                }
                parts.append(block)
            }
        }
        let text = parts.joined(separator: "\n\n") + "\n"
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    func suggestedChatFilename() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd-HH-mm"
        return "sparrow-chat-\(f.string(from: Date())).md"
    }
}
