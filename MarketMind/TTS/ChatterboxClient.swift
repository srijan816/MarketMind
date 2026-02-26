//
//  ChatterboxClient.swift
//  MarketMind
//
//  HTTP client for Chatterbox TTS Server
//

import Foundation
import Darwin

actor ChatterboxClient {

    private let baseURL: URL
    private let session: URLSession
    private let outputDirectory: URL
    private let voiceReferencePath: String
    private let systemSayPath = "/usr/bin/say"
    private let preferredVoiceHints = ["alloy", "bella", "aria", "narrator", "sarah", "emma", "male", "female", "s1", "s2"]

    enum TTSError: Error, LocalizedError {
        case serverNotRunning
        case generationFailed(String)
        case noVoiceSourceConfigured
        case invalidResponse
        case fileWriteFailed
        case systemSpeechFailed(String)

        var errorDescription: String? {
            switch self {
            case .serverNotRunning: return "Chatterbox TTS server is not running at localhost:8004"
            case .generationFailed(let msg): return "TTS generation failed: \(msg)"
            case .noVoiceSourceConfigured: return "No voice source configured (no voice reference and no predefined voices found)"
            case .invalidResponse: return "Invalid response from TTS server"
            case .fileWriteFailed: return "Failed to write audio file"
            case .systemSpeechFailed(let msg): return "System TTS failed: \(msg)"
            }
        }
    }

    init(
        baseURL: URL = URL(string: "http://127.0.0.1:8004")!,
        outputDirectory: URL? = nil,
        voiceReferencePath: String = "~/MarketMind/voice_reference.wav"
    ) {
        self.baseURL = baseURL
        self.voiceReferencePath = (voiceReferencePath as NSString).expandingTildeInPath

        // Default output directory: ~/Music/MarketMind Briefs/
        let defaultOutput = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MarketMind Briefs")
        self.outputDirectory = outputDirectory ?? defaultOutput

        // Configure session with long timeouts for audio generation
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 600
        self.session = URLSession(configuration: config)

        // Ensure output directory exists
        try? FileManager.default.createDirectory(at: self.outputDirectory, withIntermediateDirectories: true)
    }

    // MARK: - TTS Generation

    /// Synthesize text to speech and save to a file
    func synthesize(
        text: String,
        outputFilename: String,
        subdirectory: String? = nil
    ) async throws -> String {
        let destinationDirectory = try resolveOutputDirectory(subdirectory: subdirectory)
        let hasSystemFallback = canUseSystemTTS()

        if await healthCheck() {
            do {
                return try await synthesizeWithChatterbox(
                    text: text,
                    outputFilename: outputFilename,
                    destinationDirectory: destinationDirectory
                )
            } catch {
                if hasSystemFallback {
                    print("ChatterboxClient: Chatterbox request failed, falling back to macOS TTS (\(error.localizedDescription))")
                    return try synthesizeWithSystemVoice(
                        text: text,
                        outputFilename: outputFilename,
                        destinationDirectory: destinationDirectory
                    )
                }
                throw error
            }
        }

        if hasSystemFallback {
            print("ChatterboxClient: Chatterbox offline, using macOS TTS fallback")
            return try synthesizeWithSystemVoice(
                text: text,
                outputFilename: outputFilename,
                destinationDirectory: destinationDirectory
            )
        }

        throw TTSError.serverNotRunning
    }

    /// Force local system voice synthesis (no Chatterbox dependency).
    func synthesizeWithSystemVoiceFallback(
        text: String,
        outputFilename: String,
        subdirectory: String? = nil
    ) throws -> String {
        guard canUseSystemTTS() else {
            throw TTSError.systemSpeechFailed("macOS 'say' is unavailable")
        }
        let destinationDirectory = try resolveOutputDirectory(subdirectory: subdirectory)
        return try synthesizeWithSystemVoice(
            text: text,
            outputFilename: outputFilename,
            destinationDirectory: destinationDirectory
        )
    }

    private func synthesizeWithChatterbox(
        text: String,
        outputFilename: String,
        destinationDirectory: URL
    ) async throws -> String {
        let url = baseURL.appendingPathComponent("tts")
        let voiceMode = try await resolveVoiceMode()

        // Build multipart form request
        let boundary = "MarketMind-\(UUID().uuidString)"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()

        // Text field
        body.appendFormField(named: "text", value: text, boundary: boundary)

        switch voiceMode {
        case .clone(let voiceData):
            body.appendFormField(named: "voice_mode", value: "clone", boundary: boundary)
            body.appendFileField(
                named: "reference_audio",
                filename: "reference.wav",
                mimeType: "audio/wav",
                data: voiceData,
                boundary: boundary
            )
            print("ChatterboxClient: Using voice cloning mode with local reference audio")
        case .predefined(let voiceID):
            body.appendFormField(named: "voice_mode", value: "predefined", boundary: boundary)
            body.appendFormField(named: "predefined_voice_id", value: voiceID, boundary: boundary)
            print("ChatterboxClient: Using predefined voice mode (\(voiceID))")
        }

        // TTS settings
        // Avoid server-side truncation on long clips by sending the full normalized text.
        body.appendFormField(named: "split_text", value: "false", boundary: boundary)
        body.appendFormField(named: "temperature", value: "0.7", boundary: boundary)
        body.appendFormField(named: "exaggeration", value: "0.3", boundary: boundary)
        body.appendFormField(named: "cfg_weight", value: "0.5", boundary: boundary)

        // Close boundary
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)

        request.httpBody = body

        print("ChatterboxClient: Starting TTS generation for \(text.count) characters")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw TTSError.invalidResponse
        }

        guard httpResponse.statusCode == 200 else {
            let errorMsg = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw TTSError.generationFailed("Status \(httpResponse.statusCode): \(errorMsg)")
        }

        // Save the audio file
        let outputPath = destinationDirectory.appendingPathComponent(outputFilename)
        do {
            try data.write(to: outputPath)
            print("ChatterboxClient: Saved audio to \(outputPath.path)")
            return outputPath.path
        } catch {
            throw TTSError.fileWriteFailed
        }
    }

    private func synthesizeWithSystemVoice(
        text: String,
        outputFilename: String,
        destinationDirectory: URL
    ) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: systemSayPath)

        let outputPath = destinationDirectory.appendingPathComponent(systemOutputFilename(from: outputFilename))
        let tempTextURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("marketmind-tts-\(UUID().uuidString).txt")

        try text.write(to: tempTextURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tempTextURL) }

        process.arguments = ["-f", tempTextURL.path, "-o", outputPath.path]

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw TTSError.systemSpeechFailed(error.localizedDescription)
        }

        guard process.terminationStatus == 0 else {
            throw TTSError.systemSpeechFailed("say exited with status \(process.terminationStatus)")
        }

        return outputPath.path
    }

    private func resolveOutputDirectory(subdirectory: String?) throws -> URL {
        guard let subdirectory, !subdirectory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return outputDirectory
        }

        let safeName = subdirectory
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let destination = outputDirectory.appendingPathComponent(safeName, isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        return destination
    }

    private func systemOutputFilename(from filename: String) -> String {
        let url = URL(fileURLWithPath: filename)
        let stem = url.deletingPathExtension().lastPathComponent
        return "\(stem).aiff"
    }

    /// Check if the TTS server is running
    func healthCheck() async -> Bool {
        guard isLocalPortOpen(port: 8004) else { return false }

        let url = baseURL.appendingPathComponent("api/ui/initial-data")
        do {
            let (_, response) = try await session.data(from: url)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    func canUseSystemTTS() -> Bool {
        FileManager.default.isExecutableFile(atPath: systemSayPath)
    }

    /// Get server status
    func getStatus() async -> ServerStatus {
        let isRunning = await healthCheck()
        let hasVoiceRef = FileManager.default.fileExists(atPath: voiceReferencePath)
        let predefinedVoices = isRunning ? ((try? await fetchPredefinedVoices()) ?? []) : []
        let selectedPredefinedVoice = selectPreferredVoice(from: predefinedVoices)

        return ServerStatus(
            isRunning: isRunning,
            hasVoiceReference: hasVoiceRef,
            hasPredefinedVoices: !predefinedVoices.isEmpty,
            selectedPredefinedVoice: selectedPredefinedVoice,
            hasSystemFallback: canUseSystemTTS(),
            voiceReferencePath: voiceReferencePath,
            outputDirectory: outputDirectory.path
        )
    }

    struct ServerStatus: Sendable {
        let isRunning: Bool
        let hasVoiceReference: Bool
        let hasPredefinedVoices: Bool
        let selectedPredefinedVoice: String?
        let hasSystemFallback: Bool
        let voiceReferencePath: String
        let outputDirectory: String
    }

    // MARK: - Voice Reference Management

    /// Check if voice reference file exists
    func hasVoiceReference() -> Bool {
        FileManager.default.fileExists(atPath: voiceReferencePath)
    }

    /// Save a new voice reference file
    func saveVoiceReference(from sourceURL: URL) throws {
        let destURL = URL(fileURLWithPath: voiceReferencePath)

        // Create directory if needed
        let directory = destURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        // Copy file
        if FileManager.default.fileExists(atPath: voiceReferencePath) {
            try FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destURL)

        print("ChatterboxClient: Saved voice reference to \(voiceReferencePath)")
    }

    // MARK: - Output File Management

    /// List all generated brief files
    func listGeneratedFiles() -> [BriefFile] {
        let fileManager = FileManager.default
        guard let files = try? fileManager.contentsOfDirectory(at: outputDirectory, includingPropertiesForKeys: [.creationDateKey, .fileSizeKey]) else {
            return []
        }

        return files
            .filter {
                ["wav", "mp3", "aiff", "aif"].contains($0.pathExtension.lowercased())
            }
            .compactMap { url -> BriefFile? in
                let attrs = try? url.resourceValues(forKeys: [.creationDateKey, .fileSizeKey])
                return BriefFile(
                    url: url,
                    filename: url.lastPathComponent,
                    createdAt: attrs?.creationDate ?? Date.distantPast,
                    sizeBytes: attrs?.fileSize ?? 0
                )
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// Delete a generated file
    func deleteFile(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }

    /// Archive old files (move to Archive subfolder)
    func archiveOldFiles(olderThan days: Int = 90) throws -> Int {
        let cutoffDate = Calendar.current.date(byAdding: .day, value: -days, to: Date())!
        let archiveDir = outputDirectory.appendingPathComponent("Archive")
        try FileManager.default.createDirectory(at: archiveDir, withIntermediateDirectories: true)

        var archivedCount = 0
        for file in listGeneratedFiles() {
            if file.createdAt < cutoffDate {
                let dest = archiveDir.appendingPathComponent(file.filename)
                try FileManager.default.moveItem(at: file.url, to: dest)
                archivedCount += 1
            }
        }

        return archivedCount
    }

    struct BriefFile: Identifiable {
        let url: URL
        let filename: String
        let createdAt: Date
        let sizeBytes: Int

        var id: String { filename }

        var formattedSize: String {
            ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file)
        }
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

// MARK: - Data Extensions for Multipart Form

private extension ChatterboxClient {
    enum VoiceModeSelection {
        case clone(Data)
        case predefined(String)
    }

    func resolveVoiceMode() async throws -> VoiceModeSelection {
        let voiceURL = URL(fileURLWithPath: voiceReferencePath)
        if let voiceData = try? Data(contentsOf: voiceURL), !voiceData.isEmpty {
            return .clone(voiceData)
        }

        let predefinedVoices = try await fetchPredefinedVoices()
        if let selected = selectPreferredVoice(from: predefinedVoices) {
            return .predefined(selected)
        }

        throw TTSError.noVoiceSourceConfigured
    }

    func fetchPredefinedVoices() async throws -> [String] {
        if let voices = try? await fetchVoices(fromPath: "get_predefined_voices"), !voices.isEmpty {
            return voices
        }
        if let voices = try? await fetchVoices(fromPath: "api/get_predefined_voices"), !voices.isEmpty {
            return voices
        }
        if let voices = try? await fetchVoicesFromInitialData(), !voices.isEmpty {
            return voices
        }
        return []
    }

    func fetchVoices(fromPath path: String) async throws -> [String] {
        let url = baseURL.appendingPathComponent(path)
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return parseVoices(from: data)
    }

    func fetchVoicesFromInitialData() async throws -> [String] {
        let url = baseURL.appendingPathComponent("api/ui/initial-data")
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }

        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        let voiceContainer = object["predefined_voices"] ?? object["voices"] ?? object["predefinedVoices"]
        return parseVoiceContainer(voiceContainer)
    }

    func parseVoices(from data: Data) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }

        if let dict = object as? [String: Any] {
            let voiceContainer = dict["voices"] ?? dict["predefined_voices"] ?? dict["data"] ?? dict["results"]
            return parseVoiceContainer(voiceContainer)
        }

        return parseVoiceContainer(object)
    }

    func parseVoiceContainer(_ container: Any?) -> [String] {
        guard let container else { return [] }

        let ids: [String]
        if let values = container as? [String] {
            ids = values
        } else if let values = container as? [Any] {
            ids = values.compactMap { parseVoiceID(from: $0) }
        } else {
            ids = []
        }

        var seen = Set<String>()
        return ids
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .filter { seen.insert($0).inserted }
            .sorted()
    }

    func parseVoiceID(from value: Any) -> String? {
        if let voice = value as? String {
            return voice
        }

        guard let voiceObj = value as? [String: Any] else { return nil }
        let keys = ["id", "voice_id", "predefined_voice_id", "filename", "file", "value", "name"]
        for key in keys {
            if let id = voiceObj[key] as? String, !id.isEmpty {
                return id
            }
        }
        return nil
    }

    func selectPreferredVoice(from voices: [String]) -> String? {
        guard !voices.isEmpty else { return nil }

        let lowercasedVoices = voices.map { ($0, $0.lowercased()) }
        for hint in preferredVoiceHints {
            if let match = lowercasedVoices.first(where: { $0.1.contains(hint) }) {
                return match.0
            }
        }

        return voices.first
    }
}

private extension Data {
    mutating func appendFormField(named name: String, value: String, boundary: String) {
        append("--\(boundary)\r\n".data(using: .utf8)!)
        append("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".data(using: .utf8)!)
        append("\(value)\r\n".data(using: .utf8)!)
    }

    mutating func appendFileField(named name: String, filename: String, mimeType: String, data: Data, boundary: String) {
        append("--\(boundary)\r\n".data(using: .utf8)!)
        append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        append(data)
        append("\r\n".data(using: .utf8)!)
    }
}
