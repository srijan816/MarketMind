//
//  ResearchProcessor.swift
//  MarketMind
//
//  Processes clipboard captures through local LLM for structured extraction
//

import Foundation

actor ResearchProcessor {

    private let ollama: OllamaClient
    private let db: DatabaseManager

    init(ollama: OllamaClient, db: DatabaseManager) {
        self.ollama = ollama
        self.db = db
    }

    // MARK: - Structured Output Types

    struct ProcessedResearch: Codable {
        let summary: String
        let tickers: [String]
        let category: String
        let direction: String?
        let confidence: Double
        let keyClaims: [String]
        let potentialThesis: String?

        enum CodingKeys: String, CodingKey {
            case summary
            case tickers
            case category
            case direction
            case confidence
            case keyClaims = "key_claims"
            case potentialThesis = "potential_thesis"
        }
    }

    // MARK: - Processing

    func processEntry(entryId: Int64) async {
        do {
            guard let entry = try await db.fetchResearchEntry(id: entryId) else {
                print("ResearchProcessor: Entry \(entryId) not found")
                return
            }

            print("ResearchProcessor: Processing entry \(entryId) from \(entry.sourceLLM)")

            let processed = try await extractStructuredData(from: entry)

            // Update the research entry with processed data
            var tickersJson: String? = nil
            if !processed.tickers.isEmpty {
                if let data = try? JSONEncoder().encode(processed.tickers) {
                    tickersJson = String(data: data, encoding: .utf8)
                }
            }

            try await db.updateResearchEntry(
                id: entryId,
                summary: processed.summary,
                tickersMentioned: tickersJson,
                category: processed.category,
                thesisDirection: processed.direction,
                confidenceScore: processed.confidence,
                isProcessed: true
            )

            // Check if this should create or update a thesis
            if let thesisText = processed.potentialThesis,
               let direction = processed.direction,
               let firstTicker = processed.tickers.first {
                await checkAndUpdateThesis(
                    ticker: firstTicker,
                    direction: direction,
                    thesisText: thesisText,
                    sourceEntryId: entryId
                )
            }

            print("ResearchProcessor: Successfully processed entry \(entryId)")

        } catch {
            print("ResearchProcessor: Error processing entry \(entryId): \(error)")

            // Mark as processed even on failure to avoid retry loops
            try? await db.updateResearchEntry(
                id: entryId,
                summary: "Processing failed: \(error.localizedDescription)",
                isProcessed: true
            )
        }
    }

    private func extractStructuredData(from entry: ResearchEntry) async throws -> ProcessedResearch {
        let systemPrompt = """
        You are a financial research analyst assistant. Your job is to analyze research text and extract structured metadata.
        You MUST respond ONLY with valid JSON, no other text.

        Extract the following:
        1. "summary": A 2-3 sentence summary of the key insight
        2. "tickers": Array of stock ticker symbols mentioned (e.g. ["AAPL", "NVDA"]). Use standard US ticker format.
        3. "category": One of: "research", "portfolio_impact", "opportunity", "risk", "thesis", "counter_argument"
        4. "direction": If this contains an investment thesis, one of: "bullish", "bearish", "neutral". null if not applicable.
        5. "confidence": Your confidence that this contains actionable investment insight, 0.0 to 1.0
        6. "key_claims": Array of 1-3 specific factual claims made (for later verification)
        7. "potential_thesis": If this could form or update a thesis, write it as a single sentence. null if not applicable.

        Respond ONLY with JSON. No markdown code blocks, no explanation.
        """

        // Truncate text if too long (keep first 6000 chars for context window)
        let textToAnalyze = String(entry.rawText.prefix(6000))

        let prompt = """
        Analyze this research text from \(entry.sourceLLM):

        ---
        \(textToAnalyze)
        ---
        """

        let response = try await ollama.generate(
            prompt: prompt,
            system: systemPrompt,
            temperature: 0.1,
            maxTokens: 1024
        )

        // Parse the JSON response
        return try parseProcessedResearch(from: response)
    }

    private func parseProcessedResearch(from response: String) throws -> ProcessedResearch {
        // Try to extract JSON from the response
        let jsonString = extractJSONObject(from: response)

        guard let data = jsonString.data(using: .utf8) else {
            return createFallbackResult(error: "Could not convert to data")
        }

        do {
            return try JSONDecoder().decode(ProcessedResearch.self, from: data)
        } catch {
            // Try manual parsing as fallback
            return try parseManually(json: jsonString)
        }
    }

    private func extractJSONObject(from text: String) -> String {
        // Find the JSON object boundaries
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}") else {
            return text
        }
        return String(text[start...end])
    }

    private func parseManually(json: String) throws -> ProcessedResearch {
        guard let data = json.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return createFallbackResult(error: "Invalid JSON structure")
        }

        let summary = dict["summary"] as? String ?? "No summary available"
        let tickers = dict["tickers"] as? [String] ?? []
        let category = dict["category"] as? String ?? "research"
        let direction = dict["direction"] as? String
        let confidence = dict["confidence"] as? Double ?? 0.5
        let keyClaims = dict["key_claims"] as? [String] ?? []
        let potentialThesis = dict["potential_thesis"] as? String

        return ProcessedResearch(
            summary: summary,
            tickers: tickers.map { $0.uppercased() },
            category: category,
            direction: direction,
            confidence: min(max(confidence, 0.0), 1.0),
            keyClaims: keyClaims,
            potentialThesis: potentialThesis
        )
    }

    private func createFallbackResult(error: String) -> ProcessedResearch {
        ProcessedResearch(
            summary: "Failed to parse: \(error)",
            tickers: [],
            category: "research",
            direction: nil,
            confidence: 0.0,
            keyClaims: [],
            potentialThesis: nil
        )
    }

    // MARK: - Thesis Management

    private func checkAndUpdateThesis(
        ticker: String,
        direction: String,
        thesisText: String,
        sourceEntryId: Int64
    ) async {
        do {
            // Check for existing active thesis on this ticker
            let existingTheses = try await db.fetchActiveTheses(forTicker: ticker)

            if let existing = existingTheses.first {
                // Check for contradiction
                if existing.direction != direction {
                    // Increment contradiction count
                    if let thesisId = existing.id {
                        try await db.incrementContradiction(thesisId: thesisId)
                        print("ResearchProcessor: Contradiction detected for \(ticker) thesis")
                    }
                } else {
                    // Same direction - add as supporting evidence
                    if let thesisId = existing.id {
                        try await db.addSourceToThesis(thesisId: thesisId, entryId: sourceEntryId)
                        print("ResearchProcessor: Added supporting evidence to \(ticker) thesis")
                    }
                }
            } else {
                // Create new thesis
                guard let dir = Thesis.Direction(rawValue: direction) else { return }

                var newThesis = Thesis.create(
                    ticker: ticker,
                    direction: dir,
                    title: thesisText,
                    fullRationale: thesisText,
                    confidence: 0.5,
                    sourceEntryId: sourceEntryId
                )

                _ = try await db.insertThesis(&newThesis)
                print("ResearchProcessor: Created new \(direction) thesis for \(ticker)")
            }
        } catch {
            print("ResearchProcessor: Error managing thesis: \(error)")
        }
    }

    // MARK: - Batch Processing

    /// Process all unprocessed entries
    func processAllPending() async {
        do {
            let pending = try await db.fetchUnprocessedEntries(limit: 50)
            print("ResearchProcessor: Found \(pending.count) pending entries")

            for entry in pending {
                guard let id = entry.id else { continue }
                await processEntry(entryId: id)

                // Small delay between processing to avoid overwhelming the LLM
                try? await Task.sleep(for: .milliseconds(500))
            }
        } catch {
            print("ResearchProcessor: Error fetching pending entries: \(error)")
        }
    }

    /// Get processing statistics
    func getStats() async -> ProcessingStats {
        do {
            let counts = try await db.getTableRowCounts()
            let pending = try await db.fetchUnprocessedEntries(limit: 1000)

            return ProcessingStats(
                totalEntries: counts["research_entry"] ?? 0,
                pendingCount: pending.count,
                processedCount: (counts["research_entry"] ?? 0) - pending.count,
                thesisCount: counts["thesis"] ?? 0
            )
        } catch {
            return ProcessingStats(totalEntries: 0, pendingCount: 0, processedCount: 0, thesisCount: 0)
        }
    }

    struct ProcessingStats {
        let totalEntries: Int
        let pendingCount: Int
        let processedCount: Int
        let thesisCount: Int
    }
}
