import SwiftUI
import AppKit

struct MainView: View {
    @EnvironmentObject private var model: SparrowModel
    @Environment(\.colorScheme) private var colorScheme
    var trafficLightInset: CGFloat = 76

    private var needsOnboarding: Bool {
        model.panelReady && model.state?.needsOnboarding == true && !model.onboardingDismissed
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                topBar
                if model.state?.download?.active == true {
                    DownloadBanner()
                }
                contentArea
            }
            .background(Strata.bg)

            if needsOnboarding {
                ZStack {
                    Color.black.opacity(0.46)
                        .ignoresSafeArea()
                    OnboardingView()
                }
                .transition(.opacity)
            }

            if model.showingUpdate {
                ZStack {
                    Color.black.opacity(0.46)
                        .ignoresSafeArea()
                        .onTapGesture {
                            if !model.updating { model.showingUpdate = false }
                        }
                    UpdateView()
                }
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(message: toast)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.16), value: model.toast)
        .animation(.easeOut(duration: 0.16), value: model.showingUpdate)
        .animation(.easeOut(duration: 0.16), value: needsOnboarding)
    }

    // MARK: - Strata Top Bar

    private var topBar: some View {
        ZStack {
            WindowDragArea()
            HStack(spacing: 16) {
                // Brand + RAM badge
                HStack(spacing: 8) {
                    Text("Sparrow")
                        .font(.system(size: 19, weight: .heavy))
                        .tracking(-0.3)
                        .foregroundStyle(Strata.text)
                    StrataBadge(text: "\(model.totalRamGB)GB")
                }

                // Segmented tab bar (Chat | Monitor | Settings)
                HStack(spacing: 2) {
                    tabButton(.chat, icon: "bubble.left", label: model.L("Chat", "对话"))
                    tabButton(.monitor, icon: "waveform.path.ecg", label: model.L("Monitor", "监控"))
                    tabButton(.settings, icon: "info.circle", label: model.L("Settings", "设置与关于"), showDot: model.hasVisibleUpdate)
                }
                .padding(4)
                .background(Strata.bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Strata.line, lineWidth: 1)
                )

                Spacer(minLength: 12)

                // Phase status pill
                PhaseBadge(phase: model.phase, lang: model.lang)

                // Primary Load / Unload button
                if model.canUnload {
                    Button(model.L("Unload", "卸载")) {
                        model.toggleLoad()
                    }
                    .buttonStyle(StrataSecondaryButtonStyle())
                    .disabled(!model.canToggleLoad)
                } else {
                    Button(model.L("Load", "加载")) {
                        model.toggleLoad()
                    }
                    .buttonStyle(StrataPrimaryButtonStyle())
                    .disabled(!model.canToggleLoad)
                }

                // Language switcher
                Button {
                    model.toggleLanguage()
                } label: {
                    Text(model.lang == .zh ? "EN" : "中文")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Strata.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(Strata.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Strata.line, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help(model.L("Switch to Chinese", "切换为英文"))

                // Theme toggle icon
                Button {
                    model.cycleTheme(currentIsDark: colorScheme == .dark)
                } label: {
                    Image(systemName: colorScheme == .dark ? "sun.max" : "moon")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Strata.muted)
                        .frame(width: 32, height: 32)
                        .background(Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(model.L("Toggle Light / Dark theme", "切换浅色 / 深色主题"))
            }
            .padding(.leading, trafficLightInset)
            .padding(.trailing, 16)
        }
        .frame(height: 58)
        .background(Strata.card)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Strata.line).frame(height: 1)
        }
    }

    private func tabButton(_ target: AppTab, icon: String, label: String, showDot: Bool = false) -> some View {
        let active = model.tab == target
        return Button {
            model.tab = target
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                Text(label)
                    .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                if showDot {
                    Circle()
                        .fill(Strata.accent)
                        .frame(width: 6.5, height: 6.5)
                }
            }
            .foregroundStyle(active ? Strata.text : Strata.muted)
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(active ? Strata.card : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(active ? Strata.line : .clear, lineWidth: 1)
            )
            .shadow(color: (active && colorScheme == .light) ? .black.opacity(0.04) : .clear, radius: 2, y: 1)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Main Content

    @ViewBuilder
    private var contentArea: some View {
        if !model.panelReady {
            startupView
        } else {
            switch model.tab {
            case .chat:
                ChatView()
            case .monitor:
                MonitorView()
            case .settings:
                SettingsView()
            }
        }
    }

    private var startupView: some View {
        VStack(spacing: 14) {
            if let error = model.panelError {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(Strata.warn)
                Text(model.L("Unable to start Sparrow", "无法启动 Sparrow"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Strata.text)
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(Strata.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
                    .textSelection(.enabled)
                Button(model.L("Retry", "重试")) { model.retryStartup() }
                    .buttonStyle(StrataPrimaryButtonStyle())
            } else {
                ProgressView()
                    .controlSize(.large)
                Text(model.L("Starting Sparrow…", "正在启动 Sparrow…"))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Strata.text)
                Text(model.L("Launching local service on this Mac.", "正在本机启动本地服务。"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Strata.muted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Strata.bg)
    }
}

// MARK: - Live Model Download Banner (exact Strata style)

struct DownloadBanner: View {
    @EnvironmentObject private var model: SparrowModel

    var body: some View {
        if let dl = model.state?.download, dl.active == true {
            let pct = max(0, min(100, dl.percent ?? 0))
            let done = dl.doneBytes ?? 0
            let total = dl.totalBytes ?? 0
            let speed = dl.speedBps ?? 0
            let eta = dl.etaS

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 12) {
                        HStack(spacing: 7) {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(Strata.accent)
                            Text(model.L(
                                "Downloading \(dl.repo ?? "model")",
                                "正在下载 \(dl.repo ?? "模型")"
                            ))
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(Strata.text)
                            .lineLimit(1)
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            if total > 0 {
                                Text("\(Fmt.gb(done)) / \(Fmt.gb(total)) · \(String(format: "%.1f%%", pct))")
                            } else {
                                Text(model.L("Preparing download…", "正在准备下载…"))
                            }
                            if speed > 0 {
                                Text(String(format: "· %.1f MB/s", speed / 1_048_576))
                            }
                            if let eta, eta > 0 {
                                Text("· \(model.L("ETA", "剩余")) \(Fmt.duration(eta))")
                            }
                        }
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(Strata.muted)
                    }

                    // Strata pill track
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Strata.bg)
                                .overlay(Capsule().strokeBorder(Strata.line, lineWidth: 1))
                            Capsule()
                                .fill(Strata.accent)
                                .frame(width: max(6, geo.size.width * CGFloat(pct / 100.0)))
                        }
                    }
                    .frame(height: 8)

                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            Text(model.L("Download too slow? Grab manually:", "下载较慢？可手动下载："))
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
                            Text(model.L("Cancelling deletes incomplete files automatically.", "取消后会自动清理未完成的残留文件。"))
                                .foregroundStyle(Strata.muted)
                        }
                        .font(.system(size: 12))
                        Spacer()
                        Button(model.L("Cancel Download", "取消下载")) {
                            model.cancelDownload()
                        }
                        .buttonStyle(StrataDangerButtonStyle(compact: true))
                    }
                }
                .frame(maxWidth: 1150)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(Strata.card)
                Rectangle().fill(Strata.line).frame(height: 1)
            }
        }
    }
}
