import SwiftUI

struct UpdateView: View {
    @EnvironmentObject private var model: SparrowModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                .accessibilityHidden(true)
            if let update = model.state?.update {
                Text("Software Update").font(.title2.bold())
                if model.updating || ["checking", "verifying", "installing"].contains(update.state) {
                    ProgressView().controlSize(.small)
                } else if let error = model.updateError ?? update.error, !error.isEmpty {
                    Text(error).foregroundStyle(.red).textSelection(.enabled)
                    Button("Try Again") { model.updateAction("check") }
                } else if update.state == "downloading" {
                    ProgressView("Downloading Sparrow \(update.latestVersion)…", value: update.downloadPercent, total: 100)
                    Button("Cancel Download") { model.updateAction("cancel") }
                } else if update.hasUpdate {
                    Text("Sparrow \(update.latestVersion) is available.")
                    Link("Release Notes", destination: URL(string: "https://github.com/YanTianlong-01/sparrow/releases/latest")!)
                    if update.downloaded && update.canAutoInstall {
                        Text("Installing will unload the model and restart Sparrow.").foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Skip This Version") {
                            model.updateAction("skip", payload: ["version": update.latestVersion])
                        }
                        if update.canAutoInstall {
                            Button(update.downloaded ? "Install and Restart" : "Download Update") {
                                model.updateAction(update.downloaded ? "install" : "download")
                            }.buttonStyle(.borderedProminent).disabled(model.isSending)
                        }
                    }
                } else {
                    Text("Sparrow \(model.state?.version ?? "") is up to date.")
                }
                Divider()
                VStack(alignment: .leading) {
                    Toggle("Automatically check for updates", isOn: preference("auto_check_updates", update.autoCheck))
                    Toggle("Download updates when available", isOn: preference("auto_download_updates", update.autoDownload))
                        .disabled(!update.autoCheck)
                }.disabled(model.updating)
            }
            Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .multilineTextAlignment(.center)
        .padding(24).frame(width: 420)
    }

    private func preference(_ key: String, _ value: Bool) -> Binding<Bool> {
        Binding(get: { value }, set: { model.updateAction("prefs", payload: [key: $0]) })
    }
}
