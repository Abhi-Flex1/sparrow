import Foundation

// MARK: - Panel API models (decoded with .convertFromSnakeCase)

struct PanelState: Decodable {
    let update: SoftwareUpdate?
    let version: String?
    let engine: EngineState?
    let settings: EngineSettings?
    let host: HostInfo?
    let autoBudget: AutoBudget?
    let status: EngineStatus?
    let external: Bool?
    let statusPort: Int?
    let history: [HistoryPoint]?
    let requests: [RequestRecord]?
    let contexts: [String]?
    let model: String?
    let apiModel: String?
    let apiModelAliases: [String]?
    let apiKeyEnabled: Bool?
    let agentSnippets: [String: AgentSnippet]?
    let efforts: [String]?
    let deltaMax: Double?
    let sys: SystemInfo?
    let panelStarted: Double?
    let download: DownloadState?
    let needsOnboarding: Bool?
}

struct SoftwareUpdate: Decodable {
    let state: String
    let latestVersion: String
    let hasUpdate, isSkipped, downloaded, canAutoInstall: Bool
    let autoCheck, autoDownload: Bool
    let downloadPercent: Double?
    let error: String?
}

struct EngineState: Decodable {
    let state: String?
    let budget: String?
    let config: EngineSettings?
    let attempts: [StartupAttempt]?
    let error: String?
    let startedAt: Double?
    let readyAt: Double?
    let active: ActiveRequest?
    let pid: Int?
    let logFile: String?
}

struct EngineSettings: Decodable {
    let model: String?
    let servedModelName: String?
    let modelDir: String?
    let draftModel: String?
    let mmproj: String?
    let memory: String?
    let manualMemory: String?
    let context: String?
    let port: Int?
    let apiKey: String?
    let defaultEffort: String?
    let thinkingBudget: String?
    let idleRelease: String?
    let cacheDelta: Double?
    let prefillSwap: Bool?
    let thinKv: Bool?
    let kvFormat: String?
    let persistentCache: Bool?
    let aheadCap: Int?
    let vision: Bool?
    let onboarded: Bool?
}

struct HostInfo: Decodable {
    let reclaimableMib: Double?
    let freeMib: Double?
    let wiredMib: Double?
    let compressedMib: Double?
    let swapUsedMib: Double?
    let swapTotalMib: Double?
    let totalMib: Double?
    let pressure: String?
    let reserveMib: Double?
}

struct AutoBudget: Decodable {
    let mib: Double?
    let fits: Bool?
    let min: Double?
    let max: Double?
}

struct EngineStatus: Decodable {
    let ready: Bool?
    let pressure: String?
    let thermal: String?
    let contextTokens: Double?
    let currentMib: Double?
    let peakMib: Double?
    let limitMib: Double?
    let hostAvailableMib: Double?
    let slots: Double?
    let experts: Double?
    let decodeHit: Double?
    let prefillHit: Double?
    let readBytes: Double?
    let decodeReadBytes: Double?
    let prefillReadBytes: Double?
    let active: Double?
    let ttftP50Ms: Double?
    let diskUsedBytes: Double?
    let kvPagesActive: Double?
    let kvBlockTokens: Double?
    let kvPagesCache: Double?
    let kvPagesAllocated: Double?
    let queued: Double?
    let cacheReusedTokens: Double?
    let cachePromptTokens: Double?
    let cacheHits: Double?
    let stateEntries: Double?
    let stateBytes: Double?
    let stateDiskBytes: Double?
    let stateEvictions: Double?
    let draftAcceptance: Double?
    let slotBytes: Double?
    let arenaBytes: Double?
    let weightsReleased: Bool?
}

struct ActiveRequest: Decodable {
    let id: Int?
    let input: Double?
    let cached: Double?
    let since: Double?
    let phase: String?
}

struct StartupAttempt: Decodable {
    let budget: String?
    let reclaimableBefore: Double?
    let refusals: Int?
    let time: String?
    let result: String?
    let reclaimableAtRefusal: Double?
}

struct RequestRecord: Decodable {
    let time: String?
    let id: Int?
    let status: String?
    let input: Double?
    let cached: Double?
    let output: Double?
    let ttftS: Double?
    let decodeTps: Double?
    let prefillTps: Double?
    let hit: Double?
    let durationS: Double?
}

struct HistoryPoint: Decodable {
    let t: Double?
    let reclaimable: Double?
    let swap: Double?
    let pressure: String?
    let current: Double?
    let peak: Double?
    let decodeHit: Double?
    let readBytes: Double?
    let gpu: Double?
    let cpu: Double?
    let diskRead: Double?
    let thermal: String?
}

struct SystemInfo: Decodable {
    let chip: String?
    let cpuCores: Int?
    let gpuCores: Int?
    let gpuUtil: Double?
    let cpuUtil: Double?
    let diskReadMbs: Double?
    let diskWriteMbs: Double?
}

struct DownloadState: Decodable {
    let active: Bool?
    let cancelled: Bool?
    let startedTs: Double?
    let repo: String?
    let doneBytes: Double?
    let totalBytes: Double?
    let percent: Double?
    let speedBps: Double?
    let etaS: Double?
    let cleanedBytes: Double?
    let message: String?
    let reposSeen: [String]?
}

struct AgentSnippet: Decodable {
    let name: String?
    let install: String?
    let configPath: String?
    let config: String?
    let run: String?
    let cli: String?
}

struct APIResult: Decodable {
    let ok: Bool?
    let message: String?
    let cleanedBytes: Double?
    let checks: [AgentCheck]?
    let path: String?
    let cancelled: Bool?
    let summaryEn: String?
    let warn: Bool?
    let mmproj: String?
}

struct AgentCheck: Decodable, Identifiable {
    let name: String?
    let ok: Bool?
    let ms: Double?
    let detail: String?
    var id: String { "\(name ?? "")-\(ms ?? 0)" }
}

struct LogsResponse: Decodable {
    let lines: [String]?
}

// MARK: - Formatting helpers

enum Fmt {
    static func gb(_ bytes: Double) -> String {
        String(format: "%.2f GB", bytes / 1_000_000_000)
    }

    static func gbFromMib(_ mib: Double) -> String {
        String(format: "%.1f GB", mib / 1024)
    }

    static func mib(_ value: Double) -> String {
        String(format: "%.0f", value)
    }

    static func number(_ value: Double, decimals: Int = 0) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = decimals
        f.minimumFractionDigits = decimals
        return f.string(from: NSNumber(value: value)) ?? String(format: "%.\(decimals)f", value)
    }

    static func tokens(_ value: Double) -> String {
        if value >= 1_000_000 { return String(format: "%.1fM", value / 1_000_000) }
        if value >= 10_000 { return String(format: "%.0fK", value / 1_000) }
        if value >= 1_000 { return String(format: "%.1fK", value / 1_000) }
        return String(format: "%.0f", value)
    }

    static func percent(_ fraction: Double, decimals: Int = 0) -> String {
        String(format: "%.\(decimals)f%%", fraction * 100)
    }

    static func seconds(_ value: Double) -> String {
        String(format: "%.1f s", value)
    }

    static func duration(_ seconds: Double) -> String {
        let s = Int(max(0, seconds.rounded()))
        if s >= 3600 { return "\(s / 3600)h \((s % 3600) / 60)m" }
        if s >= 60 { return "\(s / 60)m \(s % 60)s" }
        return "\(s)s"
    }

    static func pressure(_ raw: String?) -> String {
        switch raw?.lowercased() {
        case "normal": return "Normal"
        case "warning": return "Warning"
        case "critical": return "Critical"
        case "unknown": return "Unknown"
        case .some(let v): return v.capitalized
        case nil: return "—"
        }
    }

    static func thermal(_ raw: String?) -> String {
        switch raw?.lowercased() {
        case "nominal": return "Nominal"
        case "fair": return "Fair"
        case "serious": return "Serious"
        case "critical": return "Critical"
        case .some(let v): return v.capitalized
        case nil: return "—"
        }
    }

    static func contextTokens(_ raw: String?) -> Double {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), !raw.isEmpty else {
            return 98304
        }
        if raw.hasSuffix("K"), let n = Double(raw.dropLast()) { return n * 1024 }
        if raw.hasSuffix("M"), let n = Double(raw.dropLast()) { return n * 1024 * 1024 }
        return Double(raw) ?? 98304
    }
}

// MARK: - Chat persistence models

struct ChatAttachment: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var kind: String // "text", "image", "pdf"
    var mime: String
    var size: Double
    var text: String?
    var dataUrl: String?
}

struct ChatUsage: Codable, Equatable {
    var promptTokens: Int = 0
    var completionTokens: Int = 0
    var totalTokens: Int = 0
    var cachedTokens: Int = 0
}

struct ChatMessage: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var role: String // "user" or "assistant"
    var content: String
    var reasoning: String?
    var reasoningS: Double?
    var meta: String?
    var error: String?
    var stopped: Bool?
    var attachments: [ChatAttachment]?
}

struct Conversation: Codable, Identifiable, Equatable {
    var id: String = "c_" + UUID().uuidString
    var title: String = ""
    var createdAt: Double = Date().timeIntervalSince1970 * 1000
    var updatedAt: Double = Date().timeIntervalSince1970 * 1000
    var messages: [ChatMessage] = []
    var usage: ChatUsage?

    var displayTitle: String {
        title.isEmpty ? "Untitled" : title
    }
}

struct ChatSettings: Codable, Equatable {
    var effort: String = "none"
    var temperature: Double = 0.7
    var topP: Double = 0.95
    var topK: Double = 20
    var maxTokens: String = ""
    var seed: String = ""
    var showThinking: Bool = true
    var preserveThinking: Bool = true
}

struct SettingsDraft: Equatable {
    var model: String = ""
    var servedModelName: String = ""
    var modelDir: String = ""
    var draftModel: String = ""
    var mmproj: String = ""
    var vision: Bool = false
    var memoryMode: String = "auto"
    var manualMemory: String = "7424M"
    var context: String = "96K"
    var port: String = "8000"
    var apiKey: String = ""
    var defaultEffort: String = ""
    var thinkingBudget: String = ""
    var idleRelease: String = ""
    var cacheDelta: Double = 0.3
    var prefillSwap: Bool = true
    var thinKv: Bool = true
    var kvFormat: String = "int8"
    var persistentCache: Bool = true
    var aheadCap: Int = 1

    init() {}

    init(_ s: EngineSettings) {
        model = s.model ?? ""
        servedModelName = s.servedModelName ?? ""
        modelDir = s.modelDir ?? ""
        draftModel = s.draftModel ?? ""
        mmproj = s.mmproj ?? ""
        vision = s.vision ?? false
        memoryMode = (s.memory == "manual") ? "manual" : "auto"
        manualMemory = s.manualMemory ?? "7424M"
        context = s.context ?? "96K"
        port = String(s.port ?? 8000)
        apiKey = s.apiKey ?? ""
        defaultEffort = s.defaultEffort ?? ""
        thinkingBudget = s.thinkingBudget ?? ""
        idleRelease = s.idleRelease ?? ""
        cacheDelta = s.cacheDelta ?? 0.3
        prefillSwap = s.prefillSwap ?? true
        thinKv = s.thinKv ?? true
        kvFormat = s.kvFormat ?? "int8"
        persistentCache = s.persistentCache ?? true
        aheadCap = s.aheadCap ?? 1
    }

    func payload() -> [String: Any] {
        [
            "model": model.trimmingCharacters(in: .whitespacesAndNewlines),
            "served_model_name": servedModelName.trimmingCharacters(in: .whitespacesAndNewlines),
            "model_dir": modelDir.trimmingCharacters(in: .whitespacesAndNewlines),
            "draft_model": draftModel.trimmingCharacters(in: .whitespacesAndNewlines),
            "mmproj": mmproj.trimmingCharacters(in: .whitespacesAndNewlines),
            "vision": vision,
            "memory": memoryMode,
            "manual_memory": manualMemory.trimmingCharacters(in: .whitespacesAndNewlines),
            "context": context.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
            "port": port.trimmingCharacters(in: .whitespacesAndNewlines),
            "api_key": apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            "default_effort": defaultEffort,
            "thinking_budget": thinkingBudget.trimmingCharacters(in: .whitespacesAndNewlines),
            "idle_release": idleRelease.trimmingCharacters(in: .whitespacesAndNewlines),
            "cache_delta": cacheDelta,
            "prefill_swap": prefillSwap,
            "thin_kv": thinKv,
            "kv_format": kvFormat,
            "persistent_cache": persistentCache,
            "ahead_cap": aheadCap
        ]
    }
}
