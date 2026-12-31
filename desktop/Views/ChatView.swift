import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ChatView: View {
    @EnvironmentObject private var model: SparrowModel
    private var inputText: String { model.draftText }
    @State private var showChatSettings = false
    @State private var showContextInfo = false
    @State private var isDropTargeted = false
    @FocusState private var inputFocused: Bool

    private var messages: [ChatMessage] { model.activeMessages }
    private var context: ContextInfo { model.contextInfo(draft: inputText) }

    private var canSend: Bool {
        let hasContent = !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !model.pendingAttachments.isEmpty
        return hasContent && model.isUsable && !model.isSending
    }

    var body: some View {
        VStack(spacing: 0) {
            if messages.isEmpty {
                emptyState
            } else {
                transcript
            }
            composer
        }
        .background(Color(nsColor: .textBackgroundColor))
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    model.newChat()
                    inputFocused = true
                } label: {
                    Label("New Chat", systemImage: "square.and.pencil")
                }
                .help("Start a new conversation (⌘N)")
                Button {
                    saveChat()
                } label: {
                    Label("Save Chat", systemImage: "square.and.arrow.down")
                }
                .disabled(messages.isEmpty)
                .keyboardShortcut("s")
                .help("Export this conversation as Markdown")
            }
        }
        .onAppear { inputFocused = true }
        .onChange(of: model.composeRequest) { inputFocused = true }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .overlay {
            if isDropTargeted {
                dropOverlay
            }
        }
        .onChange(of: model.chatSettings) { _, _ in
            model.saveChatSettings()
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        ContentUnavailableView {
            VStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text(model.isUsable ? "New Chat" : "Chat with Sparrow")
                    .font(.title.bold()).foregroundStyle(Color(nsColor: .labelColor))
            }
        } description: {
            if model.isUsable {
                Text("Ask a question or drop a file here. \(model.shortModelName) runs on this Mac.")
            } else if model.phase == .loading {
                Text(model.statusSummary)
            } else if model.phase == .error {
                Text(model.state?.engine?.error ?? "The engine reported an error.")
            } else {
                Text("Load \(model.shortModelName) to chat on this Mac.\nMissing model files will download on first use.")
            }
        } actions: {
            if !model.isUsable {
                if model.phase == .loading {
                    ProgressView()
                        .controlSize(.small)
                } else if model.phase == .error, model.canUnload {
                    Button("Unload") { model.toggleLoad() }
                } else {
                    HStack(spacing: 12) {
                        SettingsLink { Text("Model Settings…") }
                        Button("Load Model") { model.toggleLoad() }
                            .buttonStyle(.borderedProminent)
                            .disabled(!model.canToggleLoad)
                    }
                    .controlSize(.large)
                    .buttonBorderShape(.capsule)
                    .padding(.top, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }

    // MARK: - Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    ForEach(messages) { message in
                        MessageRow(
                            message: message,
                            isStreaming: model.streamingMessageID == message.id,
                            showThinking: model.chatSettings.showThinking
                        )
                        .id(message.id)
                        .contextMenu {
                            Button("Copy", systemImage: "doc.on.doc") {
                                model.copyToPasteboard(message.content)
                            }.disabled(message.content.isEmpty)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 800, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.top, for: .alignment)
            .onChange(of: model.activeConversationID) { _, _ in
                if let last = messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                if !model.pendingAttachments.isEmpty {
                    attachmentBar
                }
                if needsVisionWarning {
                    Label("Images and PDFs require Vision to be enabled in Settings.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                HStack(alignment: .center, spacing: 12) {
                    Button {
                        pickFiles()
                    } label: {
                        Image(systemName: "paperclip")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Attach Files")
                    .keyboardShortcut("o")
                    .help("Attach files, images or PDFs")

                    TextField("Message Sparrow", text: $model.draftText, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .lineLimit(1...8)
                        .focused($inputFocused)
                        .padding(.vertical, 5)
                        .onKeyPress(keys: [.return], phases: .down) { press in
                            guard press.modifiers.isEmpty else { return .ignored }
                            submit()
                            return .handled
                        }
                        .onSubmit { submit() }

                    Button {
                        showChatSettings.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Chat settings")
                    .accessibilityLabel("Chat Settings")
                    .popover(isPresented: $showChatSettings, arrowEdge: .bottom) {
                        ChatSettingsPopover()
                            .environmentObject(model)
                    }

                    Button {
                        showContextInfo.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            ContextRing(fraction: context.fraction, size: 16, lineWidth: 2)
                            Text(contextPercentText)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .help("Context usage")
                    .accessibilityLabel("Context used: \(contextPercentText)")
                    .popover(isPresented: $showContextInfo, arrowEdge: .bottom) {
                        ContextPopover(info: context)
                    }

                    if model.isSending {
                        Button {
                            model.stopGeneration()
                        } label: {
                            Image(systemName: "stop.circle.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                        .help("Stop generating")
                        .accessibilityLabel("Stop Generating")
                        .keyboardShortcut(".", modifiers: .command)
                    } else {
                        Button {
                            submit()
                        } label: {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 24))
                                .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.45))
                        }
                        .buttonStyle(.borderless)
                        .disabled(!canSend)
                        .accessibilityLabel("Send Message")
                        .help(canSend ? "Send message" : "Load the model and type a message")
                    }
                }
            }
            .padding(.leading, 17)
            .padding(.trailing, 12)
            .padding(.vertical, 12)
            .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 26))
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
            .padding(.horizontal, 24)
            .frame(maxWidth: 800)
            .padding(.top, 10)
            .padding(.bottom, 20)
        }
    }

    private var attachmentBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.pendingAttachments) { att in
                    HStack(spacing: 5) {
                        Image(systemName: att.kind == "image" ? "photo" : att.kind == "pdf" ? "doc.richtext" : "doc.text")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(att.name)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 180, alignment: .leading)
                            Text(attachmentSize(att.size))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Button {
                            model.removeAttachment(att.id)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove \(att.name)")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5))
                }
            }
        }
    }

    private var needsVisionWarning: Bool {
        let hasMedia = model.pendingAttachments.contains { $0.kind == "image" || $0.kind == "pdf" }
        let cfg = model.state?.engine?.config ?? model.state?.settings
        return hasMedia && (cfg?.vision != true)
    }

    private var contextPercentText: String {
        let pct = context.fraction * 100
        if pct > 0 && pct < 1 { return "<1%" }
        return "\(Int(pct.rounded()))%"
    }

    private var dropOverlay: some View {
        ZStack {
            Color.accentColor.opacity(0.08)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .padding(14)
            VStack(spacing: 8) {
                Image(systemName: "paperclip")
                    .font(.largeTitle)
                    .foregroundStyle(.tint)
                Text("Drop files to attach")
                    .font(.headline)
                Text("Images, PDFs, code and text files")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .allowsHitTesting(false)
    }

    // MARK: - Actions

    private func submit() {
        guard canSend else { return }
        let text = inputText
        model.draftText = ""
        model.sendMessage(text)
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.message = "Choose files to attach"
        if panel.runModal() == .OK {
            model.addAttachments(urls: panel.urls)
        }
        inputFocused = true
    }

    private func saveChat() {
        guard !messages.isEmpty else {
            model.showToast("Nothing to save yet")
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = model.suggestedChatFilename()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.message = "Export conversation as Markdown"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try model.saveChatMarkdown(to: url)
                model.showToast("Saved conversation")
            } catch {
                model.showToast("Could not save: \(error.localizedDescription)")
            }
        }
        inputFocused = true
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let group = DispatchGroup()
        let lock = NSLock()
        var urls: [URL] = []
        for provider in providers {
            guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { continue }
            group.enter()
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                defer { group.leave() }
                if let data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
            }
        }
        group.notify(queue: .main) {
            let collected = urls
            Task { @MainActor in
                model.addAttachments(urls: collected)
            }
        }
        return true
    }

    private func attachmentSize(_ size: Double) -> String {
        if size < 1024 { return "\(Int(size)) B" }
        if size < 1024 * 1024 { return String(format: "%.1f KB", size / 1024) }
        return String(format: "%.1f MB", size / (1024 * 1024))
    }
}

// MARK: - Message row

struct MessageRow: View {
    let message: ChatMessage
    let isStreaming: Bool
    let showThinking: Bool

    var body: some View {
        if message.role == "user" {
            userRow
        } else {
            assistantRow
        }
    }

    private var userRow: some View {
        HStack(alignment: .top) {
            Spacer(minLength: 80)
            VStack(alignment: .trailing, spacing: 6) {
                if let attachments = message.attachments, !attachments.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            attachmentLabels(attachments)
                        }.fixedSize()
                        VStack(alignment: .trailing, spacing: 6) {
                            attachmentLabels(attachments)
                        }
                    }
                }
                if !message.content.isEmpty {
                    Text(message.content)
                        .font(.system(size: 14))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .padding(.horizontal, 15)
                        .padding(.vertical, 10)
                        .background(Color.accentColor.opacity(0.14), in: .rect(cornerRadius: 18))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func attachmentLabels(_ attachments: [ChatAttachment]) -> some View {
        ForEach(attachments) { att in
            Label(att.name, systemImage: att.kind == "image" ? "photo" : att.kind == "pdf" ? "doc.richtext" : "doc.text")
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.quaternary, in: .rect(cornerRadius: 8))
                .help(att.name)
        }
    }

    private var assistantRow: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 32, height: 32)
                .accessibilityLabel("Sparrow")
                .padding(.top, -5)

            VStack(alignment: .leading, spacing: 8) {
                if let reasoning = message.reasoning, !reasoning.isEmpty, showThinking {
                    ReasoningDisclosure(reasoning: reasoning, isLive: isStreaming && message.content.isEmpty, seconds: message.reasoningS)
                }
                if let error = message.error, !error.isEmpty {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                } else if message.content.isEmpty {
                    if isStreaming {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(message.reasoning?.isEmpty == false ? "Thinking…" : "Waiting for response…")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                } else {
                    MarkdownText(source: message.content)
                }
                if let meta = message.meta, !meta.isEmpty, !isStreaming {
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ReasoningDisclosure: View {
    let reasoning: String
    let isLive: Bool
    let seconds: Double?
    @State private var expanded: Bool

    init(reasoning: String, isLive: Bool, seconds: Double?) {
        self.reasoning = reasoning
        self.isLive = isLive
        self.seconds = seconds
        _expanded = State(initialValue: isLive)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            Text(reasoning)
                .font(.callout)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack {
                Text(isLive ? "Thinking…" : "Reasoning")
                if let seconds { Text(Fmt.seconds(seconds)) }
            }
            .font(.callout.weight(.medium))
        }
        .foregroundStyle(.secondary)
        .onChange(of: isLive) { expanded = isLive }
    }
}

// MARK: - Popovers

struct ChatSettingsPopover: View {
    @EnvironmentObject private var model: SparrowModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Chat Settings")
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 6)
            Form {
                Section("Reasoning") {
                    Picker("Reasoning effort", selection: $model.chatSettings.effort) {
                        Text("Off").tag("none")
                        Text("Low").tag("low")
                        Text("High").tag("high")
                        Text("Max").tag("xhigh")
                    }
                    .pickerStyle(.segmented)
                    Text("Higher reasoning takes longer; Off answers directly.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("Sampling") {
                    HStack {
                        Text("Temperature")
                        Spacer()
                        Text(String(format: "%.2f", model.chatSettings.temperature))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $model.chatSettings.temperature, in: 0...2, step: 0.05)
                    HStack {
                        Text("Top-p")
                        Spacer()
                        Text(String(format: "%.2f", model.chatSettings.topP))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $model.chatSettings.topP, in: 0.05...1, step: 0.05)
                    HStack {
                        Text("Top-k")
                        Spacer()
                        Text("\(Int(model.chatSettings.topK))")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $model.chatSettings.topK, in: 1...100, step: 1)
                    TextField("Max tokens (blank = until EOS)", text: $model.chatSettings.maxTokens)
                    TextField("Seed (blank = random)", text: $model.chatSettings.seed)
                }
                Section("Thinking") {
                    Toggle("Show reasoning trace", isOn: $model.chatSettings.showThinking)
                    Toggle("Preserve thinking history", isOn: $model.chatSettings.preserveThinking)
                }
                Section {
                    Button("Reset Defaults") {
                        model.resetChatSettings()
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .frame(width: 350, height: 560)
    }
}

struct ContextPopover: View {
    let info: ContextInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Context Usage")
                .font(.headline)
            Divider()
            StatRow(label: info.exact ? "Used" : "Used (estimated)", value: "\(Fmt.number(info.used)) tok")
            StatRow(label: "Maximum", value: "\(Fmt.tokens(info.limit)) (\(Fmt.number(info.limit)))")
            StatRow(label: "Remaining", value: "\(Fmt.number(max(0, info.limit - info.used))) tok")
            if info.cached > 0 {
                StatRow(label: "Cached", value: "\(Fmt.number(Double(info.cached))) tok")
            }
        }
        .padding(14)
        .frame(width: 270)
    }
}
