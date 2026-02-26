//
//  AppCoordinator.swift
//  MarketMind
//
//  Central orchestration for all app services and state
//

import SwiftUI
import Combine
import UserNotifications

@MainActor
@Observable
final class AppCoordinator {

    // MARK: - Published State

    var isMonitoring: Bool = true
    var statusText: String = "MM"
    var lastCapture: ClipboardMonitor.CapturedClip?
    var todaysCaptureCount: Int = 0
    var ollamaHealthy: Bool = false
    var chatterboxHealthy: Bool = false
    var ttsReady: Bool = false
    var ttsStatusLabel: String = "Offline"
    var promptStatusMessage: String = "Use ⌘⇧Space to copy the next research prompt."
    var promptStatusIsWarning: Bool = false
    var showDecisionSheet: Bool = false
    var showSearchSheet: Bool = false
    var showOnboarding: Bool = false
    var currentSessionId: String = UUID().uuidString
    var ttsConversionInProgress: Bool = false
    var ttsConversionProgress: Double = 0.0
    var ttsConversionLabel: String = ""
    var captureStatusMessage: String = "Use Cmd+Shift+C to capture selected text from any app."
    var availableOllamaModels: [String] = []
    var selectedGenerationModel: String = OllamaClient.preferredModel
    var selectedEmbeddingModel: String = OllamaClient.preferredEmbeddingModel
    var synthesisProviderRaw: String = "local"
    var openAIKey: String = ""
    var anthropicKey: String = ""
    var googleAPIKey: String = ""

    // MARK: - Services

    let db: DatabaseManager
    let clipboardMonitor: ClipboardMonitor
    let ollama: OllamaClient
    let chatterbox: ChatterboxClient
    let promptBuilder: PromptBuilder
    let researchProcessor: ResearchProcessor
    let priceFetcher: PriceFetcher
    let briefGenerator: DailyBriefGenerator
    let weeklySynthesizer: WeeklySynthesizer
    let outcomeReviewer: OutcomeReviewer
    let queueManager: QueueManager
    let hotkeyManager: HotkeyManager
    let resourceCoordinator: ResourceCoordinator
    let universalCaptureService: UniversalCaptureService

    // MARK: - Private

    private var healthCheckTimer: Timer?
    private var dailyTaskTimer: Timer?
    private let sourceDetector = SourceDetector()
    private static let lastCopiedPromptSettingKey = "last_copied_prompt_text"
    private static let clipboardAudioSubdirectory = "Clipboard Audio"
    private static let knowledgeBoxAudioSubdirectory = "Clipboard Knowledge Boxes"
    private static let generationModelSettingKey = "universal_generation_model"
    private static let embeddingModelSettingKey = "universal_embedding_model"
    private static let synthesisProviderSettingKey = "synthesis_provider"
    private static let openAIKeySettingKey = "openai_api_key"
    private static let anthropicKeySettingKey = "anthropic_api_key"
    private static let googleAPIKeySettingKey = "google_api_key"

    // MARK: - Initialization

    init() {
        // Initialize all services
        let dbManager = DatabaseManager.shared
        self.db = dbManager
        self.clipboardMonitor = ClipboardMonitor()
        self.ollama = OllamaClient()
        self.chatterbox = ChatterboxClient()
        self.resourceCoordinator = ResourceCoordinator()
        self.promptBuilder = PromptBuilder(db: dbManager)
        self.researchProcessor = ResearchProcessor(ollama: ollama, db: dbManager)
        self.priceFetcher = PriceFetcher(db: dbManager)
        self.briefGenerator = DailyBriefGenerator(
            ollama: ollama,
            tts: chatterbox,
            db: dbManager,
            resourceCoordinator: resourceCoordinator
        )
        self.weeklySynthesizer = WeeklySynthesizer(
            ollama: ollama,
            tts: chatterbox,
            db: dbManager,
            resourceCoordinator: resourceCoordinator
        )
        self.outcomeReviewer = OutcomeReviewer(db: dbManager, ollama: ollama)
        self.queueManager = QueueManager(db: dbManager, ollama: ollama)
        self.hotkeyManager = HotkeyManager()
        self.universalCaptureService = UniversalCaptureService()

        setupClipboardCallback()
        setupHotkeys()
        startBackgroundTasks()
        checkOnboardingStatus()
        startMonitoring()
        Task {
            await requestNotificationPermission()
            await loadUniversalSettings()
            await refreshAvailableOllamaModels()
            await refreshCaptureStats()
        }

        // Prevent App Nap
        ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "MarketMind clipboard monitoring and scheduled tasks"
        )
    }

    // MARK: - Setup

    private func setupClipboardCallback() {
        clipboardMonitor.onCapture = { [weak self] clip in
            Task { @MainActor in
                await self?.handleCapture(clip)
            }
        }
    }

    private func setupHotkeys() {
        hotkeyManager.setup(
            onGeneratePrompt: { [weak self] in
                self?.showSearchSheet = true
            },
            onForceCapture: { [weak self] in
                Task { await self?.captureSelectionFromAnyApp() }
            },
            onDecisionJournal: { [weak self] in
                self?.captureStatusMessage = "Decision journal is disabled in universal mode."
            },
            onGenerateTTS: { [weak self] in
                Task {
                    let ok = await self?.generateAudioForLatestCapture() ?? false
                    await MainActor.run {
                        self?.captureStatusMessage = ok
                            ? "Generated audio for latest capture."
                            : "No capture available for audio conversion."
                    }
                }
            },
            onGenerateBrief: { [weak self] in
                self?.captureStatusMessage = "Legacy brief hotkey is disabled in universal mode."
            },
            onSearchHistory: { [weak self] in
                self?.showSearchSheet = true
            }
        )
    }

    private func startBackgroundTasks() {
        // Health checks every 30 seconds
        healthCheckTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.performHealthChecks()
            }
        }

        // Run initial health check
        Task {
            await performHealthChecks()
        }

        // Hardcoded market schedulers were intentionally removed during universal-app migration.
        dailyTaskTimer?.invalidate()
        dailyTaskTimer = nil
    }

    private func checkOnboardingStatus() {
        showOnboarding = false
    }

    // MARK: - Monitoring Control

    func startMonitoring() {
        isMonitoring = true
        clipboardMonitor.startMonitoring()
        captureStatusMessage = "Auto-capture enabled for AI apps. Cmd+Shift+C captures any selection."
        statusText = "MM"
    }

    func stopMonitoring() {
        isMonitoring = false
        clipboardMonitor.stopMonitoring()
        statusText = "MM ⏸"
    }

    func toggleMonitoring() {
        if isMonitoring {
            stopMonitoring()
        } else {
            startMonitoring()
        }
    }

    // MARK: - Universal Capture

    func captureSelectionFromAnyApp() async {
        statusText = "MM ⏺"
        if !HotkeyManager.checkAccessibilityPermissions() {
            HotkeyManager.requestAccessibilityPermissions()
            captureStatusMessage = "Grant Accessibility permission, then retry Cmd+Shift+C."
            statusText = "MM ⚠️"
            resetStatusAfterDelay()
            return
        }

        guard let payload = await universalCaptureService.captureCurrentSelection() else {
            captureStatusMessage = "No capture found. Highlight text (or copy first) and press Cmd+Shift+C."
            statusText = "MM"
            return
        }

        do {
            var capture = Capture.create(
                content: payload.content,
                sourceURL: payload.sourceURL,
                tags: payload.tags,
                contentType: payload.contentType,
                filePath: payload.filePath
            )
            let insertedId = try await db.insertCapture(&capture)
            todaysCaptureCount += 1
            captureStatusMessage = "Captured \(payload.contentType) from selection."
            statusText = "MM ✓"

            Task(priority: .utility) { [weak self] in
                await self?.indexCaptureEmbedding(captureId: insertedId)
            }
        } catch {
            captureStatusMessage = "Failed to store capture: \(error.localizedDescription)"
            statusText = "MM ⚠️"
        }

        resetStatusAfterDelay()
    }

    func importDroppedFiles(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        var imported = 0

        for url in urls {
            guard let payload = universalCaptureService.payloadFromDroppedFile(url: url) else { continue }
            do {
                var capture = Capture.create(
                    content: payload.content,
                    sourceURL: payload.sourceURL,
                    tags: payload.tags,
                    contentType: payload.contentType,
                    filePath: payload.filePath
                )
                let insertedId = try await db.insertCapture(&capture)
                imported += 1

                Task(priority: .utility) { [weak self] in
                    await self?.indexCaptureEmbedding(captureId: insertedId)
                }
            } catch {
                print("AppCoordinator: Failed importing dropped file \(url.lastPathComponent): \(error)")
            }
        }

        todaysCaptureCount += imported
        captureStatusMessage = imported > 0
            ? "Imported \(imported) file capture(s)."
            : "No dropped files were imported."
    }

    func clearUniversalCaptures() async -> Bool {
        do {
            let captures = (try? await db.fetchRecentCaptures(limit: 5000)) ?? []
            let captureAudioPaths = captures.compactMap(\.audioFilePath)
            _ = try await db.clearAllCaptures()
            for path in captureAudioPaths {
                try? FileManager.default.removeItem(atPath: path)
            }
            captureStatusMessage = "Capture vault cleared."
            await refreshCaptureStats()
            return true
        } catch {
            captureStatusMessage = "Failed to clear capture vault."
            return false
        }
    }

    func semanticSearchCaptures(query: String, limit: Int = 5) async -> [CaptureSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        do {
            let queryEmbedding = try await ollama.embed(text: trimmed, model: selectedEmbeddingModel)
            let candidates = try await db.fetchCapturesWithEmbeddings(limit: 2000)

            let scored = candidates.compactMap { capture -> CaptureSearchResult? in
                guard let vector = capture.embeddingVector else { return nil }
                let score = cosineSimilarity(queryEmbedding, vector)
                if score.isNaN || score <= 0 { return nil }
                return CaptureSearchResult(capture: capture, score: score)
            }
            .sorted { $0.score > $1.score }

            if !scored.isEmpty {
                return Array(scored.prefix(limit))
            }
        } catch {
            print("AppCoordinator: Semantic search failed, falling back to keyword search: \(error)")
        }

        let lexical = (try? await db.searchCaptures(query: trimmed, limit: limit)) ?? []
        return lexical.map { CaptureSearchResult(capture: $0, score: 0) }
    }

    func buildContextBlock(query: String, limit: Int = 5) async -> String {
        let matches = await semanticSearchCaptures(query: query, limit: limit)
        guard !matches.isEmpty else {
            return "No relevant captures found for query: \(query)"
        }

        let body = matches.enumerated().map { idx, result in
            let capture = result.capture
            let source = capture.sourceURL ?? capture.filePath ?? "unknown-source"
            let tags = capture.tagsArray.isEmpty ? "" : " [tags: \(capture.tagsArray.joined(separator: ", "))]"
            return """
            [\(idx + 1)] \(source)\(tags)
            \(capture.content)
            """
        }.joined(separator: "\n\n")

        return """
        Context query: \(query)
        Relevant captures:

        \(body)
        """
    }

    func copyContextBlockToClipboard(query: String, limit: Int = 5) async {
        let context = await buildContextBlock(query: query, limit: limit)
        ClipboardMonitor.copyToClipboard(context)
        captureStatusMessage = "Copied context block with top \(limit) matches."
    }

    func generateAudioForCapture(_ capture: Capture) async -> Bool {
        await generateAudioForCapture(
            capture,
            subdirectory: Self.clipboardAudioSubdirectory,
            progressLabel: "Converting clipboard to audio..."
        )
    }

    func generateAudioForLatestCapture() async -> Bool {
        guard let latest = try? await db.fetchLatestCapture() else { return false }
        return await generateAudioForCapture(latest)
    }

    private func generateAudioForCapture(
        _ capture: Capture,
        subdirectory: String,
        progressLabel: String
    ) async -> Bool {
        guard let captureId = capture.id else { return false }
        let sourceText = capture.content.ttsPreparedText
        guard !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }

        let filename = "capture_audio_\(captureId)_\(Date().fileDateTimeMillisString).wav"
        startTTSProgress(label: progressLabel)

        do {
            advanceTTSProgress(to: 0.2)
            let outputPath = try await synthesizeWithFallback(
                text: sourceText,
                outputFilename: filename,
                subdirectory: subdirectory
            )
            advanceTTSProgress(to: 0.9)
            let duration = estimatedDurationSeconds(for: sourceText)
            try await db.updateCaptureAudio(id: captureId, audioFilePath: outputPath, durationSeconds: duration)
            completeTTSProgress()
            return true
        } catch {
            print("AppCoordinator: Failed generating capture audio: \(error)")
            failTTSProgress()
            return false
        }
    }

    func generateKnowledgeBoxAudio(from captures: [Capture]) async -> Bool {
        let normalized = captures.filter { $0.id != nil }
        guard !normalized.isEmpty else { return false }

        let ordered = normalized.sorted {
            ($0.timestampDate ?? .distantPast) < ($1.timestampDate ?? .distantPast)
        }

        let sections = ordered.enumerated().map { idx, capture in
            let source = capture.sourceURL ?? capture.filePath ?? capture.contentType
            return """
            Clip \(idx + 1): \(source)
            \(capture.content)
            """
        }.joined(separator: "\n\n")

        let combinedText = """
        Knowledge Box
        Created: \(Date().displayDateTimeString)
        Combined clips: \(ordered.count)

        \(sections)
        """

        var knowledgeCapture = Capture.create(
            content: combinedText,
            sourceURL: nil,
            tags: ["clipboard", "knowledge_box", "combined"],
            contentType: "knowledge_box",
            filePath: nil
        )

        do {
            let captureId = try await db.insertCapture(&knowledgeCapture)
            knowledgeCapture.id = captureId

            Task(priority: .utility) { [weak self] in
                await self?.indexCaptureEmbedding(captureId: captureId)
            }

            return await generateAudioForCapture(
                knowledgeCapture,
                subdirectory: Self.knowledgeBoxAudioSubdirectory,
                progressLabel: "Converting knowledge box to audio..."
            )
        } catch {
            print("AppCoordinator: Failed creating knowledge box capture: \(error)")
            captureStatusMessage = "Failed to create knowledge box."
            return false
        }
    }

    struct CaptureSearchResult: Identifiable, Sendable {
        let capture: Capture
        let score: Double

        var id: Int64 { capture.id ?? Int64(score * 1_000_000) }
    }

    // MARK: - Capture Handling

    private func handleCapture(_ clip: ClipboardMonitor.CapturedClip) async {
        let normalizedText = clip.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedText.isEmpty else { return }

        // Prevent duplicate writes when clipboard and manual capture happen back-to-back.
        if let latest = try? await db.fetchLatestCapture(),
           latest.content == normalizedText,
           latest.sourceURL == clip.sourceURL,
           let latestTime = latest.timestampDate,
           Date().timeIntervalSince(latestTime) < 2.0 {
            return
        }

        var tags = ["clipboard", "auto_capture", clip.sourceLLM.rawValue]
        if let browserName = clip.browserName?.lowercased().replacingOccurrences(of: " ", with: "_"),
           !browserName.isEmpty {
            tags.append(browserName)
        }

        var capture = Capture.create(
            content: normalizedText,
            sourceURL: clip.sourceURL,
            tags: tags,
            contentType: "ai_clipboard",
            filePath: nil
        )

        do {
            let insertedId = try await db.insertCapture(&capture)

            todaysCaptureCount += 1
            lastCapture = clip
            captureStatusMessage = "Auto-captured from \(clip.sourceName)."
            statusText = "MM ✓"
            resetStatusAfterDelay()

            Task(priority: .utility) { [weak self] in
                await self?.indexCaptureEmbedding(captureId: insertedId)
            }
        } catch {
            print("AppCoordinator: Failed to save auto-capture: \(error)")
        }
    }

    // MARK: - Actions

    func generatePromptToClipboard() async {
        statusText = "MM ⏳"
        let detection = sourceDetector.detectSource()
        let targetName = detection.sourceLLM?.displayName

        do {
            let prompt = try await buildClipboardPrompt()
            ClipboardMonitor.copyToClipboard(prompt)

            statusText = "MM 📋"
            if let targetName {
                promptStatusMessage = "Prompt copied for \(targetName). Paste into \(targetName) and start researching."
            } else {
                promptStatusMessage = "Prompt copied. Paste it into your LLM chat."
            }
            promptStatusIsWarning = false
            await sendNotification(
                title: "Prompt Copied",
                body: "Paste into \(targetName ?? "your LLM") to start researching."
            )
            resetStatusAfterDelay()
        } catch {
            print("AppCoordinator: Failed to generate prompt: \(error)")
            ClipboardMonitor.copyToClipboard(Self.fallbackResearchPrompt)
            statusText = "MM 📋"
            if let targetName {
                promptStatusMessage = "Could not build research prompt (\(error.localizedDescription)). Copied a fallback prompt for \(targetName)."
            } else {
                promptStatusMessage = "Could not build research prompt (\(error.localizedDescription)). Copied a fallback prompt instead."
            }
            promptStatusIsWarning = true
            await sendNotification(
                title: "Fallback Prompt Copied",
                body: "Prompt builder failed. A fallback research prompt is ready to paste."
            )
            resetStatusAfterDelay()
        }
    }

    func generateTTSFromLastEntry() async {
        guard let lastEntry = try? await db.fetchMostRecentProcessedEntry(),
              let summary = lastEntry.summary else {
            statusText = "MM ❌"
            resetStatusAfterDelay()
            return
        }

        statusText = "MM 🔊"
        startTTSProgress(label: "Converting latest capture to audio...")

        do {
            let filename = "research_\(Date().fileDateTimeString)_\(lastEntry.sourceLLM).wav"
            advanceTTSProgress(to: 0.2)
            _ = try await synthesizeWithFallback(text: summary.ttsPreparedText, outputFilename: filename)
            statusText = "MM ✓🔊"
            completeTTSProgress()
        } catch {
            print("AppCoordinator: TTS failed: \(error)")
            statusText = "MM ⚠️"
            failTTSProgress()
        }
        resetStatusAfterDelay()
    }

    func clearAllResearchHistory() async -> Bool {
        do {
            _ = try await db.clearAllResearchEntries()
            let outputDirectory = URL(fileURLWithPath: (await chatterbox.getStatus()).outputDirectory)
            let clipboardAudioDirectory = outputDirectory.appendingPathComponent(Self.clipboardAudioSubdirectory, isDirectory: true)
            let knowledgeAudioDirectory = outputDirectory.appendingPathComponent(Self.knowledgeBoxAudioSubdirectory, isDirectory: true)
            try? FileManager.default.removeItem(at: clipboardAudioDirectory)
            try? FileManager.default.removeItem(at: knowledgeAudioDirectory)
            todaysCaptureCount = 0
            lastCapture = nil
            return true
        } catch {
            print("AppCoordinator: Failed clearing research history: \(error)")
            return false
        }
    }

    func clearAllBriefHistory() async -> Bool {
        do {
            let briefs = try await db.fetchRecentBriefs(limit: 2000)
            let pathsToDelete = briefs.compactMap(\.audioFilePath)
            _ = try await db.clearAllBriefs()

            for path in pathsToDelete {
                try? FileManager.default.removeItem(atPath: path)
            }
            return true
        } catch {
            print("AppCoordinator: Failed clearing brief history: \(error)")
            return false
        }
    }

    func generateAudioForBrief(_ brief: DailyBrief) async -> Bool {
        guard let briefId = brief.id else { return false }
        let sourceText = brief.markdownContent.ttsPreparedText
        guard !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }

        let filename = "\(brief.briefType)_brief_\(Date().fileDateTimeMillisString)_\(briefId).wav"
        startTTSProgress(label: "Converting brief to audio...")

        do {
            advanceTTSProgress(to: 0.2)
            let outputPath = try await synthesizeWithFallback(text: sourceText, outputFilename: filename)
            advanceTTSProgress(to: 0.85)
            let duration = estimatedDurationSeconds(for: sourceText)
            try await db.updateBriefAudio(briefId: briefId, audioFilePath: outputPath, durationSeconds: duration)
            completeTTSProgress()
            return true
        } catch {
            print("AppCoordinator: Failed generating brief audio: \(error)")
            failTTSProgress()
            return false
        }
    }

    func generateMissingBriefAudio() async -> Int {
        let allBriefs = (try? await db.fetchRecentBriefs(limit: 2000)) ?? []
        let missing = allBriefs.filter { !$0.hasAudio }
        guard !missing.isEmpty else { return 0 }

        var convertedCount = 0
        for brief in missing {
            if await generateAudioForBrief(brief) {
                convertedCount += 1
            }
        }
        return convertedCount
    }

    func generateAudioForResearchEntry(_ entry: ResearchEntry) async -> Bool {
        guard let entryId = entry.id else { return false }
        let primaryText = entry.rawText.ttsPreparedText
        let fallbackText = (entry.summary ?? "").ttsPreparedText
        let sourceText = primaryText.isEmpty ? fallbackText : primaryText
        guard !sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }

        let filename = "clipboard_entry_\(entryId)_\(Date().fileDateTimeMillisString).wav"
        startTTSProgress(label: "Converting clipboard to audio...")

        do {
            advanceTTSProgress(to: 0.2)
            let outputPath = try await synthesizeWithFallback(
                text: sourceText,
                outputFilename: filename,
                subdirectory: Self.clipboardAudioSubdirectory
            )
            advanceTTSProgress(to: 0.9)
            let duration = estimatedDurationSeconds(for: sourceText)
            try await db.updateResearchEntryAudio(id: entryId, audioFilePath: outputPath, durationSeconds: duration)
            completeTTSProgress()
            return true
        } catch {
            print("AppCoordinator: Failed generating clipboard audio: \(error)")
            failTTSProgress()
            return false
        }
    }

    func clipboardAudioDirectoryURL() async -> URL {
        let outputDirectory = URL(fileURLWithPath: (await chatterbox.getStatus()).outputDirectory)
        let clipboardDirectory = outputDirectory.appendingPathComponent(Self.clipboardAudioSubdirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: clipboardDirectory, withIntermediateDirectories: true)
        return clipboardDirectory
    }

    func knowledgeBoxAudioDirectoryURL() async -> URL {
        let outputDirectory = URL(fileURLWithPath: (await chatterbox.getStatus()).outputDirectory)
        let knowledgeDirectory = outputDirectory.appendingPathComponent(Self.knowledgeBoxAudioSubdirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: knowledgeDirectory, withIntermediateDirectories: true)
        return knowledgeDirectory
    }

    func forceGenerateBrief() async {
        statusText = "MM 📡"
        startTTSProgress(label: "Generating brief and audio...")
        advanceTTSProgress(to: 0.1)

        do {
            _ = try await briefGenerator.generateMorningBrief()
            statusText = "MM ✓📡"
            completeTTSProgress()
            await sendNotification(title: "Brief Ready", body: "Your market brief has been generated.")
        } catch {
            print("AppCoordinator: Brief generation failed: \(error)")
            statusText = "MM ⚠️"
            failTTSProgress()
        }

        resetStatusAfterDelay()
    }

    // MARK: - Scheduled Tasks

    private func checkScheduledTasks() async {
        // Market-specific hardcoded schedules removed.
    }

    // MARK: - Health Checks

    private func performHealthChecks() async {
        ollamaHealthy = await ollama.healthCheck()
        let ttsStatus = await chatterbox.getStatus()
        let chatterboxOnline = ttsStatus.isRunning
        let chatterboxUsable = chatterboxOnline && (ttsStatus.hasVoiceReference || ttsStatus.hasPredefinedVoices)
        let systemVoiceUsable = ttsStatus.hasSystemFallback

        chatterboxHealthy = chatterboxOnline
        ttsReady = chatterboxUsable || systemVoiceUsable
        ttsStatusLabel = chatterboxUsable ? "Chatterbox" : (systemVoiceUsable ? "System Voice" : "Offline")
    }

    // MARK: - Notifications

    func requestNotificationPermission() async {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            print("AppCoordinator: Notification permission \(granted ? "granted" : "denied")")
        } catch {
            print("AppCoordinator: Failed to request notification permission: \(error)")
        }
    }

    private func sendNotification(title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )

        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            print("AppCoordinator: Failed to send notification: \(error)")
        }
    }

    // MARK: - Helpers

    private func resetStatusAfterDelay() {
        Task {
            try? await Task.sleep(for: .seconds(3))
            statusText = isMonitoring ? "MM" : "MM ⏸"
        }
    }

    private func indexCaptureEmbedding(captureId: Int64) async {
        guard let capture = try? await db.fetchCapture(id: captureId),
              !capture.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        do {
            let vector = try await ollama.embed(
                text: capture.content,
                model: selectedEmbeddingModel
            )
            try await db.updateCaptureEmbedding(id: captureId, embedding: vector)
        } catch {
            print("AppCoordinator: Embedding generation failed for capture \(captureId): \(error)")
        }

        // Local model can enrich metadata only; it must never rewrite or summarize the capture.
        await generateCaptureMetadata(captureId: captureId, content: capture.content)
    }

    private func generateCaptureMetadata(captureId: Int64, content: String) async {
        struct MetadataResponse: Decodable {
            let tags: [String]
            let topic: String
        }

        let prompt = """
        Given the following text, generate metadata only.
        Return strict JSON with keys:
        - topic: concise core topic string
        - tags: array of exactly 5 relevant short tags
        Do not summarize, rewrite, or mutate the original text.

        Text:
        \(content)
        """

        do {
            let metadata = try await ollama.generateJSON(prompt: prompt, type: MetadataResponse.self)
            let payload = [
                "topic": metadata.topic,
                "tags": metadata.tags
            ] as [String: Any]
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed])
            let metadataJSON = String(data: data, encoding: .utf8)
            try await db.updateCaptureMetadata(
                id: captureId,
                topic: metadata.topic,
                tags: metadata.tags,
                metadataJSON: metadataJSON
            )
        } catch {
            print("AppCoordinator: Metadata generation failed for capture \(captureId): \(error)")
        }
    }

    private func cosineSimilarity(_ a: [Double], _ b: [Double]) -> Double {
        let n = min(a.count, b.count)
        guard n > 0 else { return 0 }

        var dot = 0.0
        var magA = 0.0
        var magB = 0.0

        for i in 0..<n {
            dot += a[i] * b[i]
            magA += a[i] * a[i]
            magB += b[i] * b[i]
        }

        guard magA > 0, magB > 0 else { return 0 }
        return dot / (sqrt(magA) * sqrt(magB))
    }

    func refreshAvailableOllamaModels() async {
        let models = (try? await ollama.listModels()) ?? []
        availableOllamaModels = models.sorted()
        if !availableOllamaModels.contains(selectedGenerationModel), let first = availableOllamaModels.first {
            selectedGenerationModel = first
            await setGenerationModel(first)
        }
        if !availableOllamaModels.contains(selectedEmbeddingModel), let first = availableOllamaModels.first {
            selectedEmbeddingModel = first
            await setEmbeddingModel(first)
        }
    }

    private func loadUniversalSettings() async {
        let generation = (try? await db.getSetting(key: Self.generationModelSettingKey)) ?? selectedGenerationModel
        let embedding = (try? await db.getSetting(key: Self.embeddingModelSettingKey)) ?? selectedEmbeddingModel
        let provider = (try? await db.getSetting(key: Self.synthesisProviderSettingKey)) ?? "local"
        let openAI = (try? await db.getSetting(key: Self.openAIKeySettingKey)) ?? ""
        let anthropic = (try? await db.getSetting(key: Self.anthropicKeySettingKey)) ?? ""
        let google = (try? await db.getSetting(key: Self.googleAPIKeySettingKey)) ?? ""

        selectedGenerationModel = generation
        selectedEmbeddingModel = embedding
        synthesisProviderRaw = provider
        openAIKey = openAI
        anthropicKey = anthropic
        googleAPIKey = google

        await ollama.setPreferredModel(generation)
        await ollama.setEmbeddingModel(embedding)
    }

    func setGenerationModel(_ model: String) async {
        selectedGenerationModel = model
        await ollama.setPreferredModel(model)
        try? await db.setSetting(key: Self.generationModelSettingKey, value: model)
    }

    func setEmbeddingModel(_ model: String) async {
        selectedEmbeddingModel = model
        await ollama.setEmbeddingModel(model)
        try? await db.setSetting(key: Self.embeddingModelSettingKey, value: model)
    }

    func setSynthesisProvider(_ provider: String) async {
        synthesisProviderRaw = provider
        try? await db.setSetting(key: Self.synthesisProviderSettingKey, value: provider)
    }

    func saveProviderKeys(openAI: String, anthropic: String, google: String) async {
        openAIKey = openAI
        anthropicKey = anthropic
        googleAPIKey = google
        try? await db.setSetting(key: Self.openAIKeySettingKey, value: openAI)
        try? await db.setSetting(key: Self.anthropicKeySettingKey, value: anthropic)
        try? await db.setSetting(key: Self.googleAPIKeySettingKey, value: google)
    }

    func refreshCaptureStats() async {
        let captures = (try? await db.fetchRecentCaptures(limit: 1)) ?? []
        if captures.isEmpty {
            captureStatusMessage = "Copy in supported AI apps to auto-capture, or use Cmd+Shift+C anywhere."
        }
    }

    private func synthesizeWithFallback(
        text: String,
        outputFilename: String,
        subdirectory: String? = nil
    ) async throws -> String {
        if await resourceCoordinator.acquireChatterbox() {
            do {
                let output = try await chatterbox.synthesize(
                    text: text,
                    outputFilename: outputFilename,
                    subdirectory: subdirectory
                )
                await resourceCoordinator.release()
                return output
            } catch {
                await resourceCoordinator.release()
                // Explicit local fallback when Chatterbox request fails.
                return try await chatterbox.synthesizeWithSystemVoiceFallback(
                    text: text,
                    outputFilename: outputFilename,
                    subdirectory: subdirectory
                )
            }
        }

        // If lock can't be acquired, still provide local audio.
        do {
            return try await chatterbox.synthesizeWithSystemVoiceFallback(
                text: text,
                outputFilename: outputFilename,
                subdirectory: subdirectory
            )
        } catch {
            return try await chatterbox.synthesize(
                text: text,
                outputFilename: outputFilename,
                subdirectory: subdirectory
            )
        }
    }

    private func estimatedDurationSeconds(for text: String) -> Int {
        let words = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.count
        return Int((Double(words) / 150.0) * 60.0)
    }

    private func startTTSProgress(label: String) {
        ttsConversionLabel = label
        ttsConversionProgress = 0.05
        ttsConversionInProgress = true
    }

    private func advanceTTSProgress(to value: Double) {
        ttsConversionProgress = max(ttsConversionProgress, min(0.95, value))
    }

    private func completeTTSProgress() {
        ttsConversionProgress = 1.0
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            ttsConversionInProgress = false
            ttsConversionProgress = 0.0
            ttsConversionLabel = ""
        }
    }

    private func failTTSProgress() {
        ttsConversionInProgress = false
        ttsConversionProgress = 0.0
        ttsConversionLabel = ""
    }

    private static let fallbackResearchPrompt = """
    I am doing investment research.

    Give me one high-value next question to investigate now.
    Include:
    1. Why this question matters for risk/reward.
    2. What evidence would confirm or disprove the thesis.
    3. Which sources I should verify first.
    """

    private func buildClipboardPrompt() async throws -> String {
        let pending = try await db.fetchPendingQueueItems()

        if pending.count < 3 {
            Task.detached(priority: .background) { [queueManager] in
                try? await queueManager.regenerateQueue()
            }
        }

        let lastCopied = try await db.getSetting(key: Self.lastCopiedPromptSettingKey)
        let selected = pending.first { $0.promptTemplate != lastCopied } ?? pending.first
        let basePrompt = selected?.promptTemplate.trimmingCharacters(in: .whitespacesAndNewlines) ?? Self.fallbackResearchPrompt

        if let selectedId = selected?.id {
            try? await db.markQueueItemCompleted(id: selectedId)
        }
        try? await db.setSetting(key: Self.lastCopiedPromptSettingKey, value: basePrompt)

        return """
        Research task:
        \(basePrompt)

        Output format:
        - Executive summary (3-5 bullet points)
        - Bull case vs bear case
        - Key risks and invalidation triggers
        - Evidence table with recent sources and links
        - Specific next questions to investigate
        """
    }

    func completeOnboarding() async {
        do {
            try await db.setSetting(key: AppSetting.Key.isOnboardingComplete.rawValue, value: "true")
            showOnboarding = false
            startMonitoring()
        } catch {
            print("AppCoordinator: Failed to complete onboarding: \(error)")
        }
    }

    // MARK: - Data Import

    func importHoldings(from text: String) async throws -> Int {
        // Parse CSV-like format: TICKER, SHARES, COST_BASIS, ACCOUNT_TYPE
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }

        var importedCount = 0

        for line in lines {
            let parts = line.components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }

            guard parts.count >= 3,
                  let shares = Double(parts[1]),
                  let costBasis = Double(parts[2]) else {
                continue
            }

            let ticker = parts[0].uppercased()
            let accountType = parts.count > 3 ? parts[3].lowercased() : "taxable"

            var holding = Holding.create(
                ticker: ticker,
                shares: shares,
                costBasisPerShare: costBasis,
                accountType: Holding.AccountType(rawValue: accountType) ?? .taxable
            )

            _ = try await db.insertHolding(&holding)
            importedCount += 1
        }

        return importedCount
    }
}
