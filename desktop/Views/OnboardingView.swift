import SwiftUI
import AppKit

struct OnboardingView: View {
    @EnvironmentObject private var model: SparrowModel

    @State private var step = 1
    @State private var source = "download"
    @State private var tier = "unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS"
    @State private var modelDir = ""
    @State private var draftDir = ""
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var didSetDefaults = false

    private var ramGB: Double {
        (model.state?.host?.totalMib ?? 16384) / 1024
    }

    private var recommendedTier: String {
        ramGB >= 24 ? "UD-Q4_K_M" : "UD-IQ2_XS"
    }

    private func choosePath(title: String, directories: Bool, completion: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.message = title
        panel.canChooseFiles = !directories
        panel.canChooseDirectories = directories
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            completion(url)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if step == 1 {
                welcomeStep
            } else {
                modelStep
            }
        }
        .frame(width: 600, height: step == 1 ? 500 : 422)
        .background(Color(nsColor: .windowBackgroundColor))
        .interactiveDismissDisabled()
        .onAppear {
            guard !didSetDefaults else { return }
            didSetDefaults = true
            if ramGB >= 24 {
                tier = "unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M"
            }
            if let settings = model.state?.settings {
                modelDir = settings.modelDir ?? ""
                draftDir = settings.draftModel ?? ""
                if let dir = settings.modelDir, !dir.isEmpty {
                    source = "local"
                }
            }
        }
    }

    // MARK: - Step 1

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Spacer()
                Text("Step 1 of 2")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 80, height: 80)
                    .accessibilityHidden(true)
                Text("Welcome to Sparrow")
                    .font(.largeTitle.bold())
                Text("Run Qwen4-35B-A3B privately on your Mac with a low-memory local engine.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 14) {
                featureRow(symbol: "lock.shield.fill", title: "Chat privately", detail: "Sparrow processes your messages and attachments on this Mac.")
                featureRow(symbol: "memorychip", title: "Manage memory", detail: "Sparrow adjusts its memory budget based on available RAM.")
                featureRow(symbol: "network", title: "Connect your tools", detail: "Use the same model with compatible apps through the local API.")
            }
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
            Spacer()
            HStack {
                Button("Set Up Later") {
                    Task { await complete(payload: ["onboarded": true], loadNow: false) }
                }
                .disabled(isWorking)
                Spacer()
                Button("Continue") {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        step = 2
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
    }

    private func featureRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Step 2

    private var modelStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Select Model")
                    .font(.title.bold())
                Spacer()
                Text("Step 2 of 2")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Image(systemName: "memorychip")
                    .foregroundStyle(.tint)
                Text("\(model.state?.sys?.chip ?? "Apple Silicon") · \(Int(ramGB.rounded())) GB unified memory")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)

            Picker("Model source", selection: $source) {
                Text("Download Model").tag("download")
                Text("Use Local Files").tag("local")
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if source == "download" {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Recommended for this Mac: \(recommendedTier)").font(.headline)
                    Picker("Model size", selection: $tier) {
                        Text("UD-IQ2_XS · 16 GB Macs · 22 GB download")
                            .tag("unsloth/Qwen4-35B-A3B-GGUF:UD-IQ2_XS")
                        Text("UD-Q4_K_M · 24 GB or more · 35 GB download")
                            .tag("unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M")
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                    .padding(.vertical, 4)

                    Text("Sparrow downloads missing files from Hugging Face when you load the model. Download sizes are approximate.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(.quaternary.opacity(0.55), in: .rect(cornerRadius: 16))
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Local GGUF folder or shard")
                            .font(.callout.weight(.medium))
                        HStack(spacing: 8) {
                            TextField("Path to GGUF folder or 00001-of-*.gguf", text: $modelDir)
                            Button("Choose Folder…") {
                                choosePath(title: "Select the local model folder", directories: true) { url in
                                    modelDir = url.path
                                }
                            }
                            Button("Choose File…") {
                                choosePath(title: "Select a local .gguf shard", directories: false) { url in
                                    modelDir = url.path
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("DFlash2 draft folder (optional)")
                            .font(.callout.weight(.medium))
                        HStack(spacing: 8) {
                            TextField("Optional draft model folder", text: $draftDir)
                            Button("Choose Folder…") {
                                choosePath(title: "Select the DFlash2 draft folder", directories: true) { url in
                                    draftDir = url.path
                                }
                            }
                        }
                        .controlSize(.small)
                    }
                }
                .padding(16)
                .background(.quaternary.opacity(0.55), in: .rect(cornerRadius: 16))
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            Spacer()

            HStack(spacing: 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        step = 1
                    }
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .disabled(isWorking)

                Spacer()

                Button("Set Up Later") {
                    setUpLater()
                }
                .disabled(isWorking)

                Button {
                    loadNow()
                } label: {
                    if isWorking {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Starting…")
                        }
                    } else {
                        Text("Load Now")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isWorking)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
    }

    // MARK: - Actions

    private func payload() -> [String: Any]? {
        if source == "download" {
            return [
                "onboarded": true,
                "model": tier,
                "model_dir": "",
                "draft_model": ""
            ]
        }
        let trimmed = modelDir.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            errorMessage = "Choose a local GGUF model folder or file first."
            return nil
        }
        return [
            "onboarded": true,
            "model": model.state?.settings?.model ?? tier,
            "model_dir": trimmed,
            "draft_model": draftDir.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
    }

    private func loadNow() {
        errorMessage = nil
        guard let payload = payload() else { return }
        Task { await complete(payload: payload, loadNow: true) }
    }

    private func setUpLater() {
        errorMessage = nil
        if source == "local", modelDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Task { await complete(payload: ["onboarded": true], loadNow: false) }
            return
        }
        guard let payload = payload() else { return }
        Task { await complete(payload: payload, loadNow: false) }
    }

    private func complete(payload: [String: Any], loadNow: Bool) async {
        isWorking = true
        errorMessage = nil
        let result = await model.completeOnboarding(payload: payload, loadNow: loadNow)
        isWorking = false
        if result.ok != true {
            errorMessage = result.message ?? "Could not save onboarding settings."
        } else if let message = result.message {
            model.showToast(message)
        }
    }
}
