import SwiftUI
import AppKit

/// Strata-styled "Connect Your Tools" card embedded inside SettingsView (matches panel/index.html).
struct ConnectView: View {
    @EnvironmentObject private var model: SparrowModel
    @Environment(\.colorScheme) private var colorScheme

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
        InfoCard(title: model.L("Connect Your Tools", "接入第三方工具与 Agent Harness"), systemImage: "network") {
            Text(model.isUsable
                 ? model.L("Point any OpenAI- or Anthropic-compatible client to Sparrow below.", "以下本地地址可直接接入各类支持 OpenAI / Anthropic 协议的客户端与编程 Agent。")
                 : model.L("Load the model to accept local API requests from coding agents and apps.", "加载模型后即可接受来自编程 Agent 或其他工具的本地 API 请求。"))
                .font(.system(size: 13))
                .foregroundStyle(Strata.muted)

            VStack(spacing: 2) {
                copyRow(model.L("OpenAI API Base", "OpenAI 兼容地址"), openAIURL, copy: openAIURL)
                if let lanURL = model.lanOpenAIURLString {
                    copyRow(model.L("LAN OpenAI API", "局域网 OpenAI 地址"), lanURL, copy: lanURL)
                }
                copyRow(model.L("Anthropic API Base", "Anthropic 兼容地址"), baseURL, copy: baseURL)
                copyRow(model.L("API Model Name", "API 模型名称"), apiModel, copy: apiModel)
                if apiKey.isEmpty {
                    copyRow("API Key", model.L("Not required (local)", "未设置（本机免密钥）"), copy: nil)
                } else {
                    copyRow("API Key", maskedKey(apiKey), copy: apiKey)
                }
            }
            .padding(.top, 2)

            Rectangle().fill(Strata.line2).frame(height: 1).padding(.vertical, 6)

            // One-click Agent Harness Tabs
            HStack {
                Text(model.L("One-click Agent Harness Setup", "一键接入编程 Agent"))
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Strata.text)
                Spacer()
                HStack(spacing: 3) {
                    agentTab("dsh", "DeepSeek Harness")
                    agentTab("claude", "Claude Code")
                    agentTab("codex", "Codex CLI")
                    agentTab("opencode", "OpenCode")
                }
                .padding(3)
                .background(Strata.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Strata.line, lineWidth: 1))
            }

            Text(agentDescription)
                .font(.system(size: 12.5))
                .foregroundStyle(Strata.muted)

            ScrollView(.vertical) {
                Text(verbatim: apiKey.isEmpty ? agentText : agentText.replacingOccurrences(of: apiKey, with: "••••••••"))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Strata.text)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: 168)
            .background(Strata.bg, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Strata.line, lineWidth: 1))

            HStack(spacing: 8) {
                Button {
                    model.copyToPasteboard(agentText, label: model.L("Copied snippet", "已复制配置命令"))
                } label: {
                    Label(model.L("Copy Snippet", "复制配置"), systemImage: "doc.on.doc")
                }
                .buttonStyle(StrataSecondaryButtonStyle(compact: true))
                .disabled(agentText.isEmpty)

                if agent == "dsh" {
                    Button {
                        confirmSetup = true
                    } label: {
                        if isApplying {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(model.L("Write ~/.dsh/cordis.patch.yml", "一键写入 ~/.dsh/cordis.patch.yml"), systemImage: "square.and.arrow.down")
                        }
                    }
                    .buttonStyle(StrataPrimaryButtonStyle(compact: true))
                    .disabled(isApplying || !model.panelReady)
                    .alert(model.L("Configure DeepSeek Harness?", "写入 DeepSeek Harness 配置？"), isPresented: $confirmSetup) {
                        Button(model.L("Write Config", "确认写入")) { applyDsh() }
                        Button(model.L("Cancel", "取消"), role: .cancel) {}
                    } message: {
                        Text(model.L(
                            "Sparrow will merge into ~/.dsh/cordis.patch.yml and keep a backup of any existing file.",
                            "将合并更新 ~/.dsh/cordis.patch.yml，并自动备份已有配置。"
                        ))
                    }
                }

                Button {
                    testConnection()
                } label: {
                    if isTesting {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(model.L("Testing…", "检测中…"))
                        }
                    } else {
                        Label(model.L("Test API & Tool Calling", "测试 API 与工具调用"), systemImage: "checkmark.shield")
                    }
                }
                .buttonStyle(StrataSecondaryButtonStyle(compact: true))
                .disabled(isTesting || !model.isUsable)

                Spacer()
            }

            if let agentMessage {
                Label(agentMessage, systemImage: agentOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 12.5))
                    .foregroundStyle(agentOK ? Strata.accent : Strata.bad)
                    .textSelection(.enabled)
            }

            if !checks.isEmpty {
                HStack(spacing: 8) {
                    ForEach(checks) { check in
                        let ok = check.ok == true
                        HStack(spacing: 5) {
                            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            Text(check.name ?? "Check")
                            Text("\(Int((check.ms ?? 0).rounded()))ms")
                                .monospacedDigit()
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(ok ? Strata.accent : Strata.bad)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(ok ? Strata.accentSoft : Strata.badSoft, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder((ok ? Strata.accent : Strata.bad).opacity(0.45), lineWidth: 1))
                    }
                }
            }
        }
    }

    private func agentTab(_ id: String, _ title: String) -> some View {
        let on = agent == id
        return Button {
            agent = id
        } label: {
            Text(title)
                .font(.system(size: 12, weight: on ? .semibold : .medium))
                .foregroundStyle(on ? Strata.text : Strata.muted)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Strata.card : .clear))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(on ? Strata.line : .clear, lineWidth: 1))
                .shadow(color: (on && colorScheme == .light) ? .black.opacity(0.04) : .clear, radius: 2, y: 1)
        }
        .buttonStyle(.plain)
    }

    private func copyRow(_ label: String, _ value: String, copy: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Strata.muted)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(Strata.text)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            if let copy {
                Button {
                    model.copyToPasteboard(copy, label: "\(model.L("Copied", "已复制")) \(label)")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Strata.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 3.5)
    }

    private func maskedKey(_ key: String) -> String {
        guard key.count > 12 else { return "••••••••" }
        return "\(key.prefix(8))••••\(key.suffix(4))"
    }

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
        case "dsh": return model.L(
            "DeepSeek Harness (dsh 0.2+) reads ~/.dsh/cordis.patch.yml. Writing merges with existing entries and keeps a backup.",
            "DeepSeek Harness (dsh 0.2+) 读取 ~/.dsh/cordis.patch.yml；点击一键写入会安全合并并自动保留备份。"
        )
        case "claude": return model.L(
            "Point Claude Code at Sparrow’s Anthropic-compatible endpoint with the environment variables below.",
            "使用下方环境变量将 Claude Code 指向 Sparrow 的 Anthropic 兼容接口。"
        )
        case "codex": return model.L(
            "Configure Codex CLI to use Sparrow as a local OpenAI-compatible provider.",
            "将 Codex CLI 配置为调用本机 Sparrow 的 OpenAI 兼容接口。"
        )
        case "opencode": return model.L(
            "Add the sparrow provider to opencode.json, or launch directly via the CLI command.",
            "将 sparrow provider 添加到 opencode.json，或直接通过下方 CLI 命令启动。"
        )
        default: return ""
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
                model.showToast(model.L("Wrote ~/.dsh/cordis.patch.yml", "已写入 ~/.dsh/cordis.patch.yml"))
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
