import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var model: SparrowModel

    @State private var draft = SettingsDraft()
    @State private var savedDraft = SettingsDraft()
    @State private var message: String?
    @State private var messageOK = true
    @State private var isWorking = false
    @State private var showApiKey = false
    @State private var loaded = false

    private var hasChanges: Bool { draft != savedDraft }

    private var contexts: [String] {
        var list = model.state?.contexts ?? ["16K", "32K", "64K", "96K", "128K", "256K"]
        if !list.contains(draft.context), !draft.context.isEmpty {
            list.append(draft.context)
        }
        return list
    }

    var body: some View {
        Group {
            if !model.panelReady && !loaded {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Connecting to Sparrow…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                formContent
            }
        }
        .frame(width: 600, height: 484)
        .onChange(of: draft) { message = nil }
        .onAppear {
            if !loaded, let settings = model.state?.settings ?? model.state?.engine?.config {
                load(settings)
            }
        }
        .onChange(of: model.panelReady) { _, ready in
            if ready && !loaded, let settings = model.state?.settings ?? model.state?.engine?.config {
                load(settings)
            }
        }
    }

    private var formContent: some View {
        VStack(spacing: 0) {
            TabView {
                Tab("Model", systemImage: "shippingbox") {
                    Form { modelSection }
                }
                Tab("Memory", systemImage: "memorychip") {
                    Form { memorySection; performanceSection }
                }
                Tab("Server", systemImage: "network") {
                    Form { apiSection; reasoningSection }
                }
            }
            .formStyle(.grouped)
            .disabled(isWorking)
            Divider()
            bottomBar
        }
    }

    private func load(_ settings: EngineSettings) {
        draft = SettingsDraft(settings)
        savedDraft = draft
        loaded = true
        message = nil
    }

    // MARK: - Sections

    @ViewBuilder private var modelSection: some View {
        Section {
            TextField("Model ID", text: $draft.model, prompt: Text("unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS"))
            TextField("API model name", text: $draft.servedModelName, prompt: Text("Use model ID"))

            VStack(alignment: .leading, spacing: 5) {
                TextField("Local model", text: $draft.modelDir, prompt: Text("Use Hugging Face cache"))
                HStack {
                    Button("Choose Folder…") {
                        chooseModelDirectory()
                    }
                    Button("Choose File…") {
                        chooseFile(message: "Select a local .gguf file (shard 00001 for split models)") { url in
                            draft.modelDir = url.path
                        }
                    }
                    Spacer()
                }
                .controlSize(.small)
                Text("A local folder or GGUF shard takes precedence over the Hugging Face model ID.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                TextField("Draft model", text: $draft.draftModel, prompt: Text("Choose automatically"))
                HStack {
                    Button("Choose Folder…") {
                        chooseFile(message: "Select the DFlash2 draft model folder", directories: true) { url in
                            draft.draftModel = url.path
                        }
                    }
                    Spacer()
                }
                .controlSize(.small)
            }

        } header: {
            Text("Model Files")
        }
        Section {
            Toggle("Allow images and PDFs", isOn: $draft.vision)
            if draft.vision {
                VStack(alignment: .leading, spacing: 5) {
                    TextField("Vision projector", text: $draft.mmproj, prompt: Text("mmproj-*.gguf"))
                    HStack {
                        Button("Choose File…") {
                            chooseFile(message: "Select an mmproj-*.gguf file") { url in
                                draft.mmproj = url.path
                            }
                        }
                        Spacer()
                    }
                    .controlSize(.small)
                }
            }
        } header: {
            Text("Vision")
        }
    }

    private var memorySection: some View {
        Section {
            Picker("Memory budget", selection: $draft.memoryMode) {
                Text("Auto").tag("auto")
                Text("Manual").tag("manual")
            }
            .pickerStyle(.segmented)

            if draft.memoryMode == "manual" {
                TextField("Manual budget", text: $draft.manualMemory, prompt: Text("7424M or 8G"))
            } else if let auto = model.state?.autoBudget, let host = model.state?.host {
                HStack(spacing: 6) {
                    Image(systemName: "memorychip")
                        .foregroundStyle(.secondary)
                    Text(String(format: "Reclaimable %.0f MiB → recommended auto budget %.0f MiB", host.reclaimableMib ?? 0, auto.mib ?? 0))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if auto.fits == false {
                        Text("(tight headroom)")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }

            Picker("Context size", selection: $draft.context) {
                ForEach(contexts, id: \.self) { ctx in
                    Text(ctx).tag(ctx)
                }
            }
        } header: {
            Label("Memory & Context", systemImage: "memorychip")
        } footer: {
            if let budget = model.state?.engine?.budget, model.canUnload {
                Text("Active budget: \(budget)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var performanceSection: some View {
        Section {
            Picker("KV cache format", selection: $draft.kvFormat) {
                Text("int8 (default)").tag("int8")
                Text("nvfp4 (4-bit · 1.7× capacity)").tag("nvfp4")
                Text("bf16").tag("bf16")
                Text("q4_gs32_zpf16").tag("q4_gs32_zpf16")
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Cache-aware routing bias δ")
                    Spacer()
                    Text(String(format: "%.2f", draft.cacheDelta))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: $draft.cacheDelta, in: 0...max(0.1, model.state?.deltaMax ?? 1), step: 0.05)
                Text("0 = exact upstream routing; 0.3 is the recommended Sparrow default.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle("Swap experts during prefill", isOn: $draft.prefillSwap)
            Toggle("Use thin KV cache", isOn: $draft.thinKv)
            Toggle("Keep cache between sessions", isOn: $draft.persistentCache)
            Stepper(value: $draft.aheadCap, in: 0...8) {
                Text("Decode ahead cap: \(draft.aheadCap)")
            }
        } header: {
            Label("Engine Performance", systemImage: "speedometer")
        } footer: {
            Text("Changes are saved locally and take effect the next time the model is loaded.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var reasoningSection: some View {
        Section {
            Picker("Default reasoning effort", selection: $draft.defaultEffort) {
                Text("Server default").tag("")
                Text("None").tag("none")
                Text("Low").tag("low")
                Text("High").tag("high")
                Text("Max").tag("xhigh")
            }
            TextField("Thinking token budget", text: $draft.thinkingBudget, prompt: Text("Blank = unlimited"))
            TextField("Idle release", text: $draft.idleRelease, prompt: Text("e.g. 10m, 1h, off"))
        } header: {
            Label("Reasoning & Idle Release", systemImage: "sparkles")
        }
    }

    private var apiSection: some View {
        Section {
            TextField("API port", text: $draft.port)
            HStack(spacing: 8) {
                if showApiKey {
                    TextField("API key", text: $draft.apiKey)
                } else {
                    SecureField("API key", text: $draft.apiKey)
                }
                Button(showApiKey ? "Hide" : "Show") {
                    showApiKey.toggle()
                }
                Button("Generate") {
                    draft.apiKey = generateApiKey()
                    showApiKey = true
                }
            }
            Text("Leave the key blank to allow local requests without authentication.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Label("API", systemImage: "network")
        }
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 10) {
            if isWorking {
                ProgressView().controlSize(.small)
            } else if let message {
                Label(message, systemImage: messageOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(messageOK ? .green : .red)
                    .lineLimit(2)
                    .help(message)
            } else if hasChanges {
                Text("Unsaved changes")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Revert") {
                draft = savedDraft
                message = nil
                showApiKey = false
            }
            .disabled(!hasChanges || isWorking)

            Button("Save") {
                saveOnly()
            }
            .keyboardShortcut("s")
            .disabled(isWorking || !hasChanges)

            Button(model.canUnload ? "Save & Reload" : "Save & Load") {
                saveAndLoad()
            }
            .buttonStyle(.borderedProminent)
            .disabled(isWorking || !model.canToggleLoad || model.isSending)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }

    // MARK: - Actions

    private func saveOnly() {
        isWorking = true
        Task {
            let result = await model.saveSettings(draft)
            message = result.message
            messageOK = result.ok == true
            if result.ok == true {
                savedDraft = draft
                model.showToast(result.message ?? "Settings saved")
            }
            isWorking = false
        }
    }

    private func saveAndLoad() {
        isWorking = true
        message = model.canUnload ? "Reloading…" : "Loading…"
        messageOK = true
        Task {
            let result = await model.loadWithDraft(draft)
            message = result.message
            messageOK = result.ok == true
            if result.ok == true {
                savedDraft = draft
                model.showToast(result.message ?? "Model loading")
            }
            isWorking = false
        }
    }

    private func chooseModelDirectory() {
        chooseFile(message: "Select the local model folder (GGUF shards or safetensors)", directories: true) { url in
            draft.modelDir = url.path
            if draft.mmproj.isEmpty {
                let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
                if let mmproj = items.first(where: { $0.lastPathComponent.lowercased().contains("mmproj") && $0.pathExtension.lowercased() == "gguf" }) {
                    draft.mmproj = mmproj.path
                }
            }
        }
    }

    private func chooseFile(message: String, directories: Bool = false, completion: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.message = message
        panel.canChooseFiles = !directories
        panel.canChooseDirectories = directories
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            completion(url)
        }
    }

    private func generateApiKey() -> String {
        var hex = ""
        for _ in 0..<16 {
            hex += String(format: "%02x", UInt8.random(in: 0...255))
        }
        return "sk-sparrow-" + hex
    }
}
