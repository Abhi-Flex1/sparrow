import Foundation

enum PanelClientError: LocalizedError {
    case badStatus(Int, String)
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .badStatus(let code, let message):
            return message.isEmpty ? "HTTP \(code)" : message
        case .invalidResponse:
            return "Invalid response from Sparrow panel"
        case .server(let message):
            return message
        }
    }
}

struct PanelClient {
    let baseURL: URL

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    func fetchState() async throws -> PanelState {
        try await get("/api/state")
    }

    func fetchUpdateDetail() async throws -> UpdateDetail {
        try await get("/api/update")
    }

    func fetchLogs() async throws -> [String] {
        let response: LogsResponse = try await get("/api/logs")
        return response.lines ?? []
    }

    func inspectPath(kind: String, path: String) async throws -> APIResult {
        try await post("/api/inspect-path", json: ["kind": kind, "path": path], timeout: 15)
    }

    func post(_ path: String, json: [String: Any] = [:], timeout: TimeInterval = 120) async throws -> APIResult {
        guard let url = URL(string: path, relativeTo: baseURL) else { throw PanelClientError.invalidResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = timeout
        request.httpBody = try JSONSerialization.data(withJSONObject: json)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PanelClientError.invalidResponse }
        if let result = try? Self.decoder.decode(APIResult.self, from: data) {
            if !(200..<300).contains(http.statusCode) {
                if result.ok == false || result.message != nil {
                    return result
                }
            }
            return result
        }
        let raw = String(data: data, encoding: .utf8) ?? ""
        if !(200..<300).contains(http.statusCode) {
            throw PanelClientError.badStatus(http.statusCode, raw.isEmpty ? "HTTP \(http.statusCode)" : raw)
        }
        throw PanelClientError.invalidResponse
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        guard let url = URL(string: path, relativeTo: baseURL) else { throw PanelClientError.invalidResponse }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw PanelClientError.invalidResponse
        }
        return try Self.decoder.decode(T.self, from: data)
    }
}

struct ChatStreamChunk: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable {
            let content: String?
            let reasoningContent: String?
        }
        let delta: Delta?
        let finishReason: String?
    }
    struct Usage: Decodable {
        struct PromptDetails: Decodable {
            let cachedTokens: Int?
        }
        let promptTokens: Int?
        let completionTokens: Int?
        let totalTokens: Int?
        let promptTokensDetails: PromptDetails?
    }
    let choices: [Choice]?
    let usage: Usage?
}
