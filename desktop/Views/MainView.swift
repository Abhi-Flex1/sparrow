import SwiftUI
import AppKit

enum SidebarSection: String, CaseIterable, Identifiable {
    case chat, monitor, connect

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chat: return "Chat"
        case .monitor: return "Monitor"
        case .connect: return "Connect"
        }
    }

    var symbol: String {
        switch self {
        case .chat: return "bubble.left.and.bubble.right.fill"
        case .monitor: return "waveform.path.ecg"
        case .connect: return "puzzlepiece.extension"
        }
    }
}

struct MainView: View {
    @EnvironmentObject private var model: SparrowModel
    @State private var search = ""
    @State private var deleting: Conversation?

    private var selection: Binding<String?> {
        Binding {
            model.section == .chat ? (model.activeConversationID ?? "chat") : model.section.rawValue
        } set: { value in
            guard let value else { return }
            if let section = SidebarSection(rawValue: value) {
                if section == .chat { model.newChat() }
                else { model.section = section }
            } else {
                model.selectConversation(value)
            }
        }
    }

    private var matches: [Conversation] {
        model.conversations.filter { chat in
            search.isEmpty || chat.displayTitle.localizedStandardContains(search)
                || chat.messages.contains { $0.content.localizedStandardContains(search) }
        }.sorted { $0.updatedAt > $1.updatedAt }
    }

    private var onboardingBinding: Binding<Bool> {
        Binding(
            get: {
                model.panelReady && model.state?.needsOnboarding == true && !model.onboardingDismissed
            },
            set: { newValue in
                if !newValue { model.onboardingDismissed = true }
            }
        )
    }

    var body: some View {
        NavigationSplitView {
            List(selection: selection) {
                Label("New Chat", systemImage: "square.and.pencil").tag("chat")
                ForEach([SidebarSection.monitor, .connect]) { section in
                    Label(section.title, systemImage: section.symbol).tag(section.rawValue)
                }
                if !model.conversations.isEmpty {
                    Section(search.isEmpty ? "Recent Chats" : "Search Results") {
                        ForEach(matches) { chat in
                            Label(chat.displayTitle, systemImage: "bubble.left")
                                .lineLimit(1)
                                .tag(chat.id)
                                .help(chat.displayTitle)
                                .contextMenu {
                                    Button("Delete Chat…", role: .destructive) { deleting = chat }
                                }
                        }
                        if matches.isEmpty { Text("No matching chats").foregroundStyle(.secondary) }
                    }
                }
            }
            .listStyle(.sidebar)
            .searchable(text: $search, placement: .sidebar, prompt: "Search Chats")
            .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 340)
            .alert("Delete Chat?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { chat in
                Button("Delete", role: .destructive) { model.deleteConversation(chat.id) }
                Button("Cancel", role: .cancel) {}
            } message: { chat in
                Text("“\(chat.displayTitle)” will be permanently deleted from this Mac.")
            }
            .safeAreaInset(edge: .bottom) {
                sidebarFooter
            }
        } detail: {
            detailContent
                .safeAreaInset(edge: .top, spacing: 0) {
                    if model.state?.download?.active == true {
                        DownloadBanner()
                            .environmentObject(model)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: model.state?.download?.active)
        }
        .navigationSplitViewStyle(.balanced)
        .navigationTitle(model.section == .chat ? model.activeConversation?.displayTitle ?? "Sparrow" : model.section.title)
        .onChange(of: model.composeRequest) { search = "" }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                StatusToolbarMenu()
                    .environmentObject(model)
            }
        }
        .sheet(isPresented: onboardingBinding) {
            OnboardingView()
                .environmentObject(model)
        }
        .sheet(isPresented: $model.showingUpdate) { UpdateView() }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(message: toast)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.18), value: model.toast)
    }

    @ViewBuilder
    private var detailContent: some View {
        if model.panelError != nil && !model.panelReady {
            ContentUnavailableView {
                Label("Sparrow Could Not Start", systemImage: "exclamationmark.triangle")
            } description: {
                Text(model.panelError ?? "The local panel did not start.")
            } actions: {
                Button("Retry") {
                    model.retryStartup()
                }
            }
        } else if !model.panelReady {
            VStack(spacing: 14) {
                ProgressView()
                    .controlSize(.large)
                Text("Starting Sparrow…")
                    .font(.headline)
                Text("Launching the local engine control panel")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch model.section {
            case .chat:
                ChatView()
                    .environmentObject(model)
            case .monitor:
                MonitorView()
                    .environmentObject(model)
            case .connect:
                ConnectView()
                    .environmentObject(model)
            }
        }
    }

    private var sidebarFooter: some View {
        HStack(spacing: 10) {
            Image(systemName: "cpu").font(.title2).foregroundStyle(.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.shortModelName).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 5) {
                    Circle().fill(model.phase.color).frame(width: 6, height: 6)
                    Text(model.panelReady ? model.phase.title : "Connecting…").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            SettingsLink { Label("Settings", systemImage: "gearshape") }
                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Settings (⌘,)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .help(model.shortModelName)
    }
}

struct StatusToolbarMenu: View {
    @EnvironmentObject private var model: SparrowModel

    var body: some View {
        Menu {
            Text(model.shortModelName)
            Button(model.canUnload ? "Unload Model" : "Load Model",
                   systemImage: model.canUnload ? "stop.fill" : "play.fill") { model.toggleLoad() }
                .disabled(!model.canToggleLoad || model.isSending)
            Divider()
            if let status = model.state?.status {
                if let current = status.currentMib, let limit = status.limitMib {
                    Button(String(format: "Memory: %.2f / %.1f GB", current / 1024, limit / 1024)) {}
                        .disabled(true)
                }
                if let slots = status.slots, let experts = status.experts, experts > 0 {
                    Button("Resident experts: \(Int(slots)) / \(Int(experts))") {}
                        .disabled(true)
                }
            }
            if let error = model.state?.engine?.error, !error.isEmpty {
                Divider()
                Button(error) {}
                    .disabled(true)
            }
            Divider()
            Button("Copy API URL") {
                model.copyToPasteboard(model.apiBaseURLString, label: "Copied API URL")
            }
            Button("Refresh") {
                Task { await model.refreshStateOnce() }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.phase.symbol)
                    .foregroundStyle(model.phase.color)
                Text(model.phase.title)
                    .font(.callout.weight(.medium))
                if model.isSending {
                    ProgressView()
                        .controlSize(.mini)
                }
            }
            .padding(.horizontal, 6)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Engine status and quick actions")
    }
}

struct DownloadBanner: View {
    @EnvironmentObject private var model: SparrowModel

    var body: some View {
        if let download = model.state?.download, download.active == true {
            let percent = max(0, min(100, download.percent ?? 0))
            let done = (download.doneBytes ?? 0) / 1_000_000_000
            let total = (download.totalBytes ?? 0) / 1_000_000_000
            let speed = (download.speedBps ?? 0) / 1_000_000
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Label("Downloading Model", systemImage: "arrow.down.circle.fill")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.tint)
                    Text(download.repo ?? model.shortModelName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Cancel Download") {
                        model.cancelDownload()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(.red)
                }
                ProgressView(value: percent, total: 100)
                    .progressViewStyle(.linear)
                HStack(spacing: 12) {
                    if total > 0 {
                        Text(String(format: "%.2f / %.2f GB (%.0f%%)", done, total, percent))
                    } else {
                        Text("Connecting to Hugging Face…")
                    }
                    if speed > 0.05 {
                        Text(String(format: "· %.1f MB/s", speed))
                    }
                    if let eta = download.etaS, eta > 0 {
                        Text("· ETA \(Fmt.duration(eta))")
                    }
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
            .overlay(alignment: .bottom) {
                Divider()
            }
        }
    }
}
