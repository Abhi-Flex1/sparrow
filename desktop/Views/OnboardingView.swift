import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct OnboardingView: View {
    @EnvironmentObject private var model: SparrowModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var step = 1
    @State private var mode = "auto" // "auto" or "local"
    @State private var tier = "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS"
    @State private var modelDir = ""
    @State private var draftModel = ""
    @State private var modelInspectNote: String?
    @State private var modelInspectWarn = false
    @State private var draftInspectNote: String?
    @State private var draftInspectWarn = false
    @State private var isWorking = false
    @State private var errorMessage: String?

    private var ramGB: Int { model.totalRamGB }
    private var recommendedTier: String {
        ramGB >= 24 ? "unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M" : "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS"
    }
    private var recommendedLabel: String {
        ramGB >= 24 ? "UD-Q4_K_M" : "UD-IQ2_XS"
    }

    private let explicitInitialMode: String?

    init(initialStep: Int = 1, initialMode: String? = nil) {
        _step = State(initialValue: initialStep)
        _mode = State(initialValue: initialMode ?? "auto")
        self.explicitInitialMode = initialMode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if step == 1 {
                stepOne
            } else {
                stepTwo
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 26)
        .padding(.bottom, 22)
        .frame(width: 580)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Strata.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Strata.line, lineWidth: 1)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.18), radius: 28, y: 12)
        .onAppear {
            tier = recommendedTier
            if let dir = model.state?.settings?.modelDir, !dir.isEmpty {
                modelDir = dir
                if explicitInitialMode == nil { mode = "local" }
            }
            if let draft = model.state?.settings?.draftModel, !draft.isEmpty {
                draftModel = draft
            }
        }
    }

    // MARK: - Step 1: Choose Language

    private var stepOne: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 10) {
                    Text(model.L("Welcome to Sparrow", "欢迎使用 Sparrow"))
                        .font(.system(size: 22, weight: .heavy))
                        .tracking(-0.4)
                        .foregroundStyle(Strata.text)
                    StrataBadge(text: "\(ramGB)GB Mac")
                }
                Spacer()
                Text("1 / 2")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Strata.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(Strata.bg, in: Capsule())
                    .overlay(Capsule().strokeBorder(Strata.line, lineWidth: 1))
            }

            Text(model.L(
                "Choose your interface language first. You can switch anytime from the top bar.",
                "请先选择界面语言，之后随时可在顶部栏切换。"
            ))
            .font(.system(size: 13.5))
            .foregroundStyle(Strata.muted)
            .padding(.top, 8)
            .padding(.bottom, 18)

            HStack(spacing: 12) {
                languageCard(
                    lang: .en,
                    title: "English",
                    subtitle: "English interface · Default"
                )
                languageCard(
                    lang: .zh,
                    title: "简体中文",
                    subtitle: "中文界面 · 附国内 ModelScope 下载指引"
                )
            }

            Rectangle().fill(Strata.line2).frame(height: 1)
                .padding(.top, 22)
                .padding(.bottom, 14)

            HStack {
                Spacer()
                Button(model.L("Continue →", "下一步 →")) {
                    step = 2
                }
                .buttonStyle(StrataPrimaryButtonStyle())
            }
        }
    }

    private func languageCard(lang: AppLang, title: String, subtitle: String) -> some View {
        let selected = model.lang == lang
        return Button {
            model.lang = lang
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Strata.text)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(selected ? Strata.accent : Strata.faint)
                }
                Text(subtitle)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Strata.muted)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 20)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(selected ? Strata.card : Strata.bg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? Strata.accent : Strata.line, lineWidth: selected ? 1.8 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Step 2: Select Model

    private var stepTwo: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(model.L("Select Model", "选择模型"))
                    .font(.system(size: 22, weight: .heavy))
                    .tracking(-0.4)
                    .foregroundStyle(Strata.text)
                Spacer()
                Text("2 / 2")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Strata.muted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(Strata.bg, in: Capsule())
                    .overlay(Capsule().strokeBorder(Strata.line, lineWidth: 1))
            }

            // Hardware recommendation chip
            HStack(spacing: 6) {
                Image(systemName: "cpu")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Strata.accent)
                Text(model.state?.sys?.chip ?? "Apple Silicon")
                    .fontWeight(.semibold)
                    .foregroundStyle(Strata.text)
                Text("·").foregroundStyle(Strata.faint)
                Text(model.L("\(ramGB) GB Memory", "\(ramGB) GB 内存"))
                    .foregroundStyle(Strata.muted)
                Text("·").foregroundStyle(Strata.faint)
                Text(model.L("Recommended \(recommendedLabel)", "推荐 \(recommendedLabel)"))
                    .fontWeight(.semibold)
                    .foregroundStyle(Strata.accent)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 12)
            .padding(.vertical, 5.5)
            .background(Strata.bg, in: Capsule())
            .overlay(Capsule().strokeBorder(Strata.line, lineWidth: 1))
            .padding(.top, 10)
            .padding(.bottom, 14)

            // Option 1: Auto-download
            VStack(alignment: .leading, spacing: 10) {
                optionCard(selected: mode == "auto", action: { mode = "auto" }) {
                    HStack {
                        Text(model.L("Download Qwen4-35B-A3B automatically", "自动下载 Qwen4-35B-A3B"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Strata.text)
                        Spacer()
                        StrataBadge(text: model.L("One-click", "一键开箱"))
                    }
                    Text(model.L(
                        "Downloads the GGUF model + DFlash2 draft model automatically with progress and resume.",
                        "自动下载主模型与 DFlash2 草稿模型，支持断点续传与实时进度。"
                    ))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Strata.muted)

                    if mode == "auto" {
                        HStack(spacing: 8) {
                            tierCard(
                                id: "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS",
                                name: "UD-IQ2_XS",
                                badge: "16GB",
                                detail: model.L("~15 GB · Best for 16 GB Mac", "约 15 GB · 16 GB Mac 首选")
                            )
                            tierCard(
                                id: "unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M",
                                name: "UD-Q4_K_M",
                                badge: "24GB+",
                                detail: model.L("~22 GB · Higher precision", "约 22 GB · 24 GB+ 更高精度")
                            )
                        }
                        .padding(.top, 2)

                        Rectangle().fill(Strata.line2).frame(height: 1).padding(.top, 2)

                        HStack(spacing: 8) {
                            Text(model.L("Manual download:", "手动下载："))
                                .foregroundStyle(Strata.muted)
                            Link("Hugging Face", destination: URL(string: "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF")!)
                                .foregroundStyle(Strata.accent)
                                .fontWeight(.semibold)
                            Text("·").foregroundStyle(Strata.faint)
                            Link(
                                model.L("ModelScope", "ModelScope（国内直连）"),
                                destination: URL(string: "https://modelscope.cn/models/unsloth/Qwen4-35B-A3B-GGUF")!
                            )
                            .foregroundStyle(Strata.accent)
                            .fontWeight(.semibold)
                            Text("·").foregroundStyle(Strata.faint)
                            Link("DFlash2", destination: URL(string: "https://huggingface.co/z-lab/Qwen4-35B-A3B-DFlash")!)
                                .foregroundStyle(Strata.accent)
                                .fontWeight(.semibold)
                        }
                        .font(.system(size: 12))
                    }
                }

                // Option 2: Use local GGUF
                optionCard(selected: mode == "local", action: { mode = "local" }) {
                    HStack {
                        Text(model.L("Use a local GGUF model", "使用本机已有 GGUF 模型"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Strata.text)
                        Spacer()
                        Text(model.L("Offline", "离线加载"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Strata.muted)
                    }
                    Text(model.L(
                        "Point to an existing GGUF folder or shard file; sibling DFlash2 draft folders are auto-detected.",
                        "选择本地模型文件夹或首分片 .gguf 文件，同级目录的 DFlash2 草稿模型将自动识别。"
                    ))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Strata.muted)

                    if mode == "local" {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                StrataInputField(
                                    placeholder: model.L("Model folder or .gguf file", "本地模型目录或 .gguf 文件路径"),
                                    text: $modelDir,
                                    monospaced: true
                                )
                                Button(model.L("Browse…", "选择…")) {
                                    pickLocalPath(kind: "model_dir")
                                }
                                .buttonStyle(StrataSecondaryButtonStyle(compact: true))
                            }
                            if let note = modelInspectNote {
                                Text(note)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(modelInspectWarn ? Strata.warn : Strata.accent)
                            }
                            HStack(spacing: 8) {
                                StrataInputField(
                                    placeholder: model.L("DFlash2 draft folder (optional)", "DFlash2 草稿模型目录（可选，留空自动识别）"),
                                    text: $draftModel,
                                    monospaced: true
                                )
                                Button(model.L("Browse…", "选择…")) {
                                    pickLocalPath(kind: "draft_model")
                                }
                                .buttonStyle(StrataSecondaryButtonStyle(compact: true))
                            }
                            if let note = draftInspectNote {
                                Text(note)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(draftInspectWarn ? Strata.warn : Strata.accent)
                            }
                        }
                        .padding(.top, 4)
                    }
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Strata.bad)
                    .padding(.top, 10)
            }

            Rectangle().fill(Strata.line2).frame(height: 1)
                .padding(.top, 18)
                .padding(.bottom, 14)

            HStack {
                Button(model.L("← Back", "← 上一步")) {
                    step = 1
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Strata.muted)

                Spacer()

                Button(model.L("Load Later", "稍后加载模型")) {
                    finish(loadNow: false)
                }
                .buttonStyle(StrataSecondaryButtonStyle())
                .disabled(isWorking)

                Button {
                    finish(loadNow: true)
                } label: {
                    if isWorking {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(model.L("Load Now", "现在加载模型"))
                    }
                }
                .buttonStyle(StrataPrimaryButtonStyle())
                .disabled(isWorking)
            }
        }
    }

    private func optionCard<Content: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(selected ? Strata.card : Strata.bg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Strata.accent : Strata.line, lineWidth: selected ? 1.8 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
    }

    private func tierCard(id: String, name: String, badge: String, detail: String) -> some View {
        let on = tier == id
        return Button {
            tier = id
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(name)
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(Strata.text)
                    Spacer()
                    StrataBadge(
                        text: badge,
                        fg: on ? Strata.accent : Strata.muted,
                        bg: on ? Strata.card : Strata.bg
                    )
                }
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Strata.muted)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(on ? Strata.accentSoft : Strata.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(on ? Strata.accent : Strata.line, lineWidth: on ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func pickLocalPath(kind: String) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = (kind == "model_dir")
        panel.allowsMultipleSelection = false
        if kind == "model_dir" {
            var types: [UTType] = [.folder]
            if let gguf = UTType(filenameExtension: "gguf") { types.append(gguf) }
            panel.allowedContentTypes = types
        }
        panel.prompt = model.L("Choose", "选择")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let picked = url.path
        if kind == "model_dir" {
            modelDir = picked
        } else {
            draftModel = picked
        }
        Task {
            let res = await model.inspectPath(kind: kind, path: picked)
            let summary = model.lang == .zh ? (res.summaryZh ?? res.summaryEn) : (res.summaryEn ?? res.summaryZh)
            if kind == "model_dir" {
                if let resolved = res.path, !resolved.isEmpty { modelDir = resolved }
                if draftModel.isEmpty, let autoDraft = res.draft, !autoDraft.isEmpty {
                    draftModel = autoDraft
                    draftInspectNote = model.L("Auto-detected sibling DFlash2 draft", "已自动识别同级 DFlash2 草稿模型")
                    draftInspectWarn = false
                }
                modelInspectNote = summary
                modelInspectWarn = (res.warn == true) || (res.permissionDenied == true)
            } else {
                if let resolved = res.path, !resolved.isEmpty { draftModel = resolved }
                draftInspectNote = summary
                draftInspectWarn = (res.warn == true) || (res.permissionDenied == true)
            }
        }
    }

    private func finish(loadNow: Bool) {
        errorMessage = nil
        var payload: [String: Any] = ["onboarded": true]
        if mode == "local" {
            let dir = modelDir.trimmingCharacters(in: .whitespacesAndNewlines)
            if dir.isEmpty {
                errorMessage = model.L(
                    "Please choose a local GGUF folder or file first.",
                    "请先选择本地 GGUF 模型目录或文件。"
                )
                return
            }
            payload["model_dir"] = dir
            payload["draft_model"] = draftModel.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            payload["model"] = tier
            payload["model_dir"] = ""
            payload["draft_model"] = ""
        }
        isWorking = true
        Task {
            let result = await model.completeOnboarding(payload: payload, loadNow: loadNow)
            isWorking = false
            if result.ok != true {
                errorMessage = result.message ?? model.L("Could not save settings.", "保存设置失败。")
            } else if loadNow {
                model.showToast(model.L("Starting Sparrow engine…", "正在启动 Sparrow 引擎…"))
            }
        }
    }
}
