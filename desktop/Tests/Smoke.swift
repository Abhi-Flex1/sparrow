import Foundation

// Run as a standalone executable with Tests/smoke.py and an isolated data directory.
@main struct Smoke {
    @MainActor static func main() async throws {
        precondition(ProcessInfo.processInfo.environment["SPARROW_DATA_DIR"] != nil)
        let model = SparrowModel.shared
        model.bootstrap()
        defer { model.shutdown() }
        for _ in 0..<100 where !model.isUsable {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard model.isUsable else { throw PanelClientError.server(model.panelError ?? "No model") }
        model.sendMessage("Hello")
        for _ in 0..<100 where model.isSending {
            try await Task.sleep(for: .milliseconds(100))
        }
        let reply = model.activeMessages.last
        precondition(reply?.content == "Hello there")
        precondition(reply?.reasoning == "Thinking")
        precondition(model.activeConversation?.usage?.cachedTokens == 2)
        let id = model.activeConversationID!
        model.draftText = "Unsent"
        model.newChat()
        precondition(model.draftText.isEmpty)
        model.selectConversation(id)
        precondition(model.draftText == "Unsent")
        model.deleteConversation(id)
        precondition(model.conversations.isEmpty)
        print("Passed: panel startup, loaded status, streamed response, usage, drafts and deletion.")
    }
}
