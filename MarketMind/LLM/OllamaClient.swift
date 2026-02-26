//
//  OllamaClient.swift
//  MarketMind
//
//  HTTP client for local Ollama LLM server
//

import Foundation
import Darwin

actor OllamaClient {

    static let preferredModel = "qwen2.5:14b-instruct-q4_K_M"
    static let preferredEmbeddingModel = "nomic-embed-text"
    static let fallbackModels = ["qwen2.5:7b-instruct-q4_K_M"]

    private let baseURL: URL
    private var configuredModel: String
    private var configuredEmbeddingModel: String
    private var resolvedModel: String?
    private let session: URLSession

    enum OllamaError: Error, LocalizedError {
        case requestFailed(statusCode: Int)
        case modelNotAvailable
        case timeout
        case serverNotRunning
        case invalidResponse
        case decodingFailed(String)

        var errorDescription: String? {
            switch self {
            case .requestFailed(let code): return "Request failed with status code \(code)"
            case .modelNotAvailable: return "The specified model is not available"
            case .timeout: return "Request timed out"
            case .serverNotRunning: return "Ollama server is not running at localhost:11434"
            case .invalidResponse: return "Invalid response from server"
            case .decodingFailed(let msg): return "Failed to decode response: \(msg)"
            }
        }
    }

    init(
        baseURL: URL = URL(string: "http://127.0.0.1:11434")!,
        model: String = ProcessInfo.processInfo.environment["MARKETMIND_OLLAMA_MODEL"] ?? OllamaClient.preferredModel
    ) {
        self.baseURL = baseURL
        self.configuredModel = model
        self.configuredEmbeddingModel = ProcessInfo.processInfo.environment["MARKETMIND_OLLAMA_EMBED_MODEL"] ?? Self.preferredEmbeddingModel

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 300
        self.session = URLSession(configuration: config)
    }

    // MARK: - Request/Response Types

    struct GenerateRequest: Codable {
        let model: String
        let prompt: String
        let system: String?
        let stream: Bool
        let options: Options?

        struct Options: Codable {
            let temperature: Double?
            let num_predict: Int?
            let num_ctx: Int?
            let top_p: Double?
            let top_k: Int?
        }
    }

    struct GenerateResponse: Codable {
        let response: String
        let done: Bool
        let total_duration: Int64?
        let load_duration: Int64?
        let prompt_eval_count: Int?
        let prompt_eval_duration: Int64?
        let eval_count: Int?
        let eval_duration: Int64?

        var tokensPerSecond: Double? {
            guard let evalCount = eval_count,
                  let evalDuration = eval_duration,
                  evalDuration > 0 else { return nil }
            return Double(evalCount) / (Double(evalDuration) / 1_000_000_000)
        }
    }

    struct ChatRequest: Codable {
        let model: String
        let messages: [Message]
        let stream: Bool
        let options: GenerateRequest.Options?

        struct Message: Codable {
            let role: String
            let content: String
        }
    }

    struct ChatResponse: Codable {
        let message: ChatRequest.Message
        let done: Bool
        let total_duration: Int64?
        let eval_count: Int?
        let eval_duration: Int64?
    }

    struct ModelList: Codable {
        let models: [ModelInfo]

        struct ModelInfo: Codable {
            let name: String
            let size: Int64?
            let digest: String?
            let modified_at: String?
        }
    }

    struct EmbeddingRequest: Codable {
        let model: String
        let prompt: String
    }

    struct EmbeddingResponse: Codable {
        let embedding: [Double]
    }

    // MARK: - API Methods

    /// Simple generation (non-streaming)
    func generate(
        prompt: String,
        system: String? = nil,
        temperature: Double = 0.3,
        maxTokens: Int = 2048,
        contextWindow: Int = 8192
    ) async throws -> String {
        let resolvedModel = try await resolveModel()
        let request = GenerateRequest(
            model: resolvedModel,
            prompt: prompt,
            system: system,
            stream: false,
            options: .init(
                temperature: temperature,
                num_predict: maxTokens,
                num_ctx: contextWindow,
                top_p: 0.9,
                top_k: 40
            )
        )

        let url = baseURL.appendingPathComponent("api/generate")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(request)

        let (data, response) = try await session.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw OllamaError.invalidResponse
        }

        guard httpResponse.statusCode == 200 else {
            if httpResponse.statusCode == 404 {
                self.resolvedModel = nil
                throw OllamaError.modelNotAvailable
            }
            throw OllamaError.requestFailed(statusCode: httpResponse.statusCode)
        }

        let result = try JSONDecoder().decode(GenerateResponse.self, from: data)

        if let tps = result.tokensPerSecond {
            print("OllamaClient: Generated \(result.eval_count ?? 0) tokens at \(String(format: "%.1f", tps)) t/s")
        }

        return result.response
    }

    /// Chat completion (non-streaming)
    func chat(
        messages: [(role: String, content: String)],
        temperature: Double = 0.3,
        maxTokens: Int = 2048
    ) async throws -> String {
        let resolvedModel = try await resolveModel()
        let request = ChatRequest(
            model: resolvedModel,
            messages: messages.map { ChatRequest.Message(role: $0.role, content: $0.content) },
            stream: false,
            options: .init(
                temperature: temperature,
                num_predict: maxTokens,
                num_ctx: 8192,
                top_p: nil,
                top_k: nil
            )
        )

        let url = baseURL.appendingPathComponent("api/chat")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(request)

        let (data, response) = try await session.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            if (response as? HTTPURLResponse)?.statusCode == 404 {
                self.resolvedModel = nil
                throw OllamaError.modelNotAvailable
            }
            throw OllamaError.requestFailed(statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
        }

        let result = try JSONDecoder().decode(ChatResponse.self, from: data)
        return result.message.content
    }

    /// Check if Ollama is running and responsive
    func healthCheck() async -> Bool {
        guard isLocalPortOpen(port: 11434) else { return false }

        let url = baseURL.appendingPathComponent("api/tags")
        do {
            let (_, response) = try await session.data(from: url)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    /// Check if the configured model is available
    func isModelAvailable() async -> Bool {
        do {
            let availableModels = try await listModels()
            return selectModel(from: availableModels) != nil
        } catch {
            return false
        }
    }

    /// Get list of available models
    func listModels() async throws -> [String] {
        let url = baseURL.appendingPathComponent("api/tags")
        let (data, response) = try await session.data(from: url)

        guard let httpResponse = response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            throw OllamaError.serverNotRunning
        }

        let modelList = try JSONDecoder().decode(ModelList.self, from: data)
        return modelList.models.map(\.name)
    }

    /// Get server status information
    func getStatus() async -> ServerStatus {
        let isRunning = await healthCheck()
        let modelAvailable = isRunning ? await isModelAvailable() : false
        let activeModel = isRunning ? ((try? await resolveModel()) ?? configuredModel) : configuredModel

        return ServerStatus(
            isRunning: isRunning,
            isModelLoaded: modelAvailable,
            modelName: activeModel,
            baseURL: baseURL.absoluteString
        )
    }

    struct ServerStatus: Sendable {
        let isRunning: Bool
        let isModelLoaded: Bool
        let modelName: String
        let baseURL: String
    }

    private func selectModel(from availableModels: [String]) -> String? {
        let modelCandidates = [configuredModel] + Self.fallbackModels.filter { $0 != configuredModel }
        let available = Set(availableModels)

        for candidate in modelCandidates where available.contains(candidate) {
            return candidate
        }

        guard let configuredFamily = configuredModel.split(separator: ":").first.map(String.init) else {
            return nil
        }

        return availableModels.first { $0.hasPrefix("\(configuredFamily):") }
    }

    private func resolveModel() async throws -> String {
        if let resolvedModel {
            return resolvedModel
        }

        let availableModels = try await listModels()
        guard let selected = selectModel(from: availableModels) else {
            throw OllamaError.modelNotAvailable
        }

        resolvedModel = selected
        if selected != configuredModel {
            print("OllamaClient: Using available model '\(selected)' instead of configured '\(configuredModel)'")
        }
        return selected
    }

    func setPreferredModel(_ model: String) {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        configuredModel = trimmed
        resolvedModel = nil
    }

    func setEmbeddingModel(_ model: String) {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        configuredEmbeddingModel = trimmed
    }

    func getConfiguredModelNames() -> (generation: String, embedding: String) {
        (generation: configuredModel, embedding: configuredEmbeddingModel)
    }

    func embed(text: String, model overrideModel: String? = nil) async throws -> [Double] {
        let modelName = overrideModel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let selected = (modelName?.isEmpty == false) ? modelName! : configuredEmbeddingModel
        let request = EmbeddingRequest(model: selected, prompt: text)

        let url = baseURL.appendingPathComponent("api/embeddings")
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(request)

        let (data, response) = try await session.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw OllamaError.invalidResponse
        }
        guard httpResponse.statusCode == 200 else {
            throw OllamaError.requestFailed(statusCode: httpResponse.statusCode)
        }

        let result = try JSONDecoder().decode(EmbeddingResponse.self, from: data)
        return result.embedding
    }

    private func isLocalPortOpen(port: UInt16) -> Bool {
        let socketFD = socket(AF_INET, SOCK_STREAM, 0)
        guard socketFD >= 0 else { return false }
        defer { close(socketFD) }

        var timeout = timeval(tv_sec: 0, tv_usec: 150_000)
        _ = withUnsafePointer(to: &timeout) {
            setsockopt(socketFD, SOL_SOCKET, SO_SNDTIMEO, $0, socklen_t(MemoryLayout<timeval>.size))
        }
        _ = withUnsafePointer(to: &timeout) {
            setsockopt(socketFD, SOL_SOCKET, SO_RCVTIMEO, $0, socklen_t(MemoryLayout<timeval>.size))
        }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        _ = "127.0.0.1".withCString { inet_pton(AF_INET, $0, &address.sin_addr) }

        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(socketFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        return result == 0
    }
}

// MARK: - Convenience Extensions

extension OllamaClient {

    /// Generate with a simple question format
    func ask(_ question: String, context: String? = nil) async throws -> String {
        var prompt = question
        if let ctx = context {
            prompt = "Context:\n\(ctx)\n\nQuestion: \(question)"
        }
        return try await generate(prompt: prompt)
    }

    /// Generate JSON output
    func generateJSON<T: Decodable>(
        prompt: String,
        system: String? = nil,
        type: T.Type
    ) async throws -> T {
        let jsonSystem = (system ?? "") + "\n\nRespond ONLY with valid JSON. No markdown, no explanation, just JSON."

        let response = try await generate(
            prompt: prompt,
            system: jsonSystem,
            temperature: 0.1
        )

        // Try to extract JSON from response (in case model added extra text)
        let jsonString = extractJSON(from: response)

        guard let data = jsonString.data(using: .utf8) else {
            throw OllamaError.decodingFailed("Could not convert response to data")
        }

        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw OllamaError.decodingFailed(error.localizedDescription)
        }
    }

    private func extractJSON(from text: String) -> String {
        // Try to find JSON object or array
        if let startObj = text.firstIndex(of: "{"),
           let endObj = text.lastIndex(of: "}") {
            return String(text[startObj...endObj])
        }
        if let startArr = text.firstIndex(of: "["),
           let endArr = text.lastIndex(of: "]") {
            return String(text[startArr...endArr])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
