import SwiftUI
import AppKit

struct ConnectView: View {
    @EnvironmentObject private var model: SparrowModel

    @State private var agent = "dsh"
    @State private var agentMessage: String?
    @State private var agentOK = true
    @State private var checks: [AgentCheck] = []
    @State private var isApplying = false
    @State private var confirmSetup = false
    @State private var isTesting = false

    private var cfg: EngineSettings? {
        model.state?.engine?.config ?? model.state?.settings
    }

    private var baseURL: String { model.apiRootURLString }
    private var openAIURL: String { model.apiBaseURLString }
    private var apiModel: String { model.state?.apiModel ?? model.state?.model ?? "Qwen4-35B-A3B" }
    private var apiKey: String { cfg?.apiKey ?? "" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                connectionsCard
                harnessCard
                DisclosureGroup("Model and Mac Details") {
                    modelCard
                    macCard
                }.font(.headline)
            }
            .frame(maxWidth: 820)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    Task { await model.refreshStateOnce() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh engine information")
            }
        }
    }

    // MARK: - Cards

    private var modelCard: some View {
        let e = model.state?.engine
        let st = model.state?.status
        let version = model.state?.version ?? "—"
        let delta = cfg?.cacheDelta ?? 0
        let swap = cfg?.prefillSwap ?? true
        let routing = delta > 0
            ? "Cache-aware (δ = \(String(format: "%g", delta)), B3 swap \(swap ? "ON" : "OFF"))"
            : "Exact (δ = 0, B3 swap \(swap ? "ON" : "OFF"))"
        let modelName = cfg?.model ?? model.state?.model ?? "—"
        let expertsLine: String = {
            if let slots = st?.slots, let experts = st?.experts, experts > 0 {
                return String(format: "%@ / %@ (%.1f GB)", Fmt.number(slots), Fmt.number(experts), slots * (st?.slotBytes ?? 0) / 1_073_741_824)
            }
            return "—"
        }()
        let draftLine: String = {
            if let acc = st?.draftAcceptance {
                return String(format: "DFlash2 (%.1f%% acceptance)", acc * 100)
            }
            return "DFlash2"
        }()
        let processLine: String = {
            if let pid = e?.pid { return "PID \(pid)" }
            return model.externalEngine ? "External engine" : (e?.state == "ready" ? "Running" : "Not loaded")
        }()
        return InfoCard(title: "Model & Engine", systemImage: "shippingbox") {
            VStack(alignment: .leading, spacing: 2) {
                StatRow(label: "Model", value: modelName)
                if apiModel != modelName {
                    StatRow(label: "API model", value: apiModel)
                }
                StatRow(label: "Engine", value: "Sparrow \(version)")
                StatRow(label: "Routing", value: routing)
                StatRow(label: "Context", value: st?.contextTokens.map { "\(Fmt.number($0)) tokens" } ?? (cfg?.context ?? "—"))
                StatRow(label: "Budget", value: e?.budget.map { "\($0) (\(cfg?.memory == "manual" ? "Manual" : "Auto"))" } ?? "—")
                StatRow(label: "Resident experts", value: expertsLine)
                StatRow(label: "Speculative decoding", value: draftLine)
                StatRow(label: "Process", value: processLine)
            }
        }
    }

    private var macCard: some View {
        let sys = model.state?.sys
        let host = model.state?.host
        return InfoCard(title: "This Mac", systemImage: "laptopcomputer") {
            VStack(alignment: .leading, spacing: 2) {
                StatRow(label: "Chip", value: "\(sys?.chip ?? "Apple Silicon") · \(sys?.cpuCores.map(String.init) ?? "—") CPU / \(sys?.gpuCores.map(String.init) ?? "—") GPU")
                StatRow(label: "Memory", value: String(format: "%.0f GB Unified Memory", (host?.totalMib ?? 0) / 1024))
                StatRow(label: "Reclaimable", value: String(format: "%.0f MiB (macOS reserve: %@ MiB)", host?.reclaimableMib ?? 0, Fmt.number(host?.reserveMib ?? 0)))
                StatRow(label: "Swap", value: String(format: "%.1f / %.1f GB", (host?.swapUsedMib ?? 0) / 1024, (host?.swapTotalMib ?? 0) / 1024))
            }
        }
    }

    private var connectionsCard: some View {
        InfoCard(title: "Local API", systemImage: "network") {
            Text(model.isUsable ? "Use these addresses to connect apps on this Mac." : "Load the model to accept requests from apps on this Mac.")
                .font(.callout)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                copyRow("OpenAI API base", openAIURL, copy: openAIURL)
                copyRow("Anthropic API base", baseURL, copy: baseURL)
                copyRow("Model name", apiModel, copy: apiModel)
                if apiKey.isEmpty {
                    copyRow("API key", "Not required", copy: nil)
                } else {
                    copyRow("API key", maskedKey(apiKey), copy: apiKey)
                }
            }
        }
    }

    private func copyRow(_ label: String, _ value: String, copy: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.callout.monospaced())
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            if let copy {
                Button {
                    model.copyToPasteboard(copy, label: "Copied \(label)")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Copy \(label)")
            }
        }
        .padding(.vertical, 2)
    }

    private func maskedKey(_ key: String) -> String {
        guard key.count > 12 else { return "••••••••" }
        return "\(key.prefix(8))••••\(key.suffix(4))"
    }

    // MARK: - Agent harness

    private var agentSnippet: AgentSnippet? {
        model.state?.agentSnippets?[agent]
    }

    private var agentText: String {
        guard let s = agentSnippet else { return "" }
        switch agent {
        case "dsh":
            return "# \(s.install ?? "")\n# \(s.configPath ?? "")\n\(s.config ?? "")\n# Run:\n\(s.run ?? "")"
        case "opencode":
            return "\(s.config ?? "")\n\n# Or launch directly via CLI:\n# \(s.cli ?? "")"
        default:
            return "\(s.run ?? "")\n\n# Or launch directly via CLI:\n# \(s.cli ?? "")"
        }
    }

    private var agentDescription: String {
        switch agent {
        case "dsh": return "DeepSeek Harness (dsh 0.2+) reads this patch from ~/.dsh/cordis.patch.yml. Writing merges with existing entries and keeps a backup."
        case "claude": return "Point Claude Code at Sparrow's Anthropic-compatible endpoint with the environment variables below."
        case "codex": return "Configure Codex CLI to use Sparrow as an OpenAI-compatible provider."
        case "opencode": return "Add the sparrow provider to opencode.json, or launch through the bundled helper."
        default: return ""
        }
    }

    private var harnessCard: some View {
        InfoCard(title: "Set Up a Coding Tool", systemImage: "wrench.and.screwdriver") {
            Picker("Tool", selection: $agent) {
                Text("DeepSeek Harness").tag("dsh")
                Text("Claude Code").tag("claude")
                Text("Codex CLI").tag("codex")
                Text("OpenCode").tag("opencode")
            }
            .pickerStyle(.segmented)
            Text(agentDescription)
                .font(.callout)
                .foregroundStyle(.secondary)

            ScrollView(.vertical) {
                Text(verbatim: apiKey.isEmpty ? agentText : agentText.replacingOccurrences(of: apiKey, with: "••••••••"))
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: 200)
            .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 10))
            .clipShape(.rect(cornerRadius: 10))

            if !apiKey.isEmpty {
                Text("The copied configuration includes your API key.").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button {
                    model.copyToPasteboard(agentText, label: "Copied snippet")
                } label: {
                    Label("Copy Snippet", systemImage: "doc.on.doc")
                }
                .disabled(agentText.isEmpty)

                if agent == "dsh" {
                    Button {
                        confirmSetup = true
                    } label: {
                        if isApplying {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Configure dsh…", systemImage: "square.and.arrow.down")
                        }
                    }
                    .disabled(isApplying || !model.panelReady)
                    .alert("Configure DeepSeek Harness?", isPresented: $confirmSetup) {
                        Button("Configure") { applyDsh() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Sparrow will update ~/.dsh/cordis.patch.yml and back up the existing configuration.")
                    }
                }

                Button {
                    testConnection()
                } label: {
                    if isTesting {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Testing…")
                        }
                    } else {
                        Label("Test Connection", systemImage: "checkmark.shield")
                    }
                }
                .disabled(isTesting || !model.isUsable)

                Spacer()
            }

            if let agentMessage {
                Label(agentMessage, systemImage: agentOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(agentOK ? .green : .red)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !checks.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8)], alignment: .leading, spacing: 6) {
                    ForEach(checks) { check in
                        HStack(spacing: 5) {
                            Image(systemName: check.ok == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(check.ok == true ? .green : .red)
                            Text(check.name ?? "Check")
                                .font(.caption)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("\(Int((check.ms ?? 0).rounded())) ms")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .help(check.detail ?? "")
                    }
                }
            }
        }
    }

    private func applyDsh() {
        isApplying = true
        agentMessage = nil
        Task {
            let result = await model.setupAgentDsh()
            agentMessage = result.message
            agentOK = result.ok == true
            if result.ok == true {
                model.showToast("Wrote ~/.dsh/cordis.patch.yml")
            }
            isApplying = false
        }
    }

    private func testConnection() {
        isTesting = true
        agentMessage = nil
        checks = []
        Task {
            let result = await model.testAgent()
            agentMessage = result.message
            agentOK = result.ok == true
            checks = result.checks ?? []
            isTesting = false
        }
    }
}
