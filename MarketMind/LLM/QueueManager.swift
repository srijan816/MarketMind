//
//  QueueManager.swift
//  MarketMind
//
//  Manages the research queue with 40/40/20 balance (protect/hunt/deepen)
//

import Foundation

actor QueueManager {

    private let db: DatabaseManager
    private let ollama: OllamaClient

    // Target queue size and distribution
    private let targetQueueSize = 10
    private let protectTarget = 4   // 40% - Protect existing positions
    private let huntTarget = 4      // 40% - Hunt new opportunities
    private let deepenTarget = 2    // 20% - Deepen existing theses

    init(db: DatabaseManager, ollama: OllamaClient) {
        self.db = db
        self.ollama = ollama
    }

    // MARK: - Queue Regeneration

    /// Regenerate the research queue to maintain 40/40/20 balance
    func regenerateQueue() async throws {
        print("QueueManager: Regenerating research queue")

        // Count current queue items by category
        let counts = try await db.queueCountsByCategory()

        let protectNeeded = max(0, protectTarget - (counts["protect"] ?? 0))
        let huntNeeded = max(0, huntTarget - (counts["hunt"] ?? 0))
        let deepenNeeded = max(0, deepenTarget - (counts["deepen"] ?? 0))

        print("QueueManager: Need \(protectNeeded) protect, \(huntNeeded) hunt, \(deepenNeeded) deepen")

        // Generate protect prompts (about existing holdings)
        if protectNeeded > 0 {
            try await generateProtectPrompts(count: protectNeeded)
        }

        // Generate hunt prompts (new opportunities)
        if huntNeeded > 0 {
            try await generateHuntPrompts(count: huntNeeded)
        }

        // Generate deepen prompts (revisit old theses)
        if deepenNeeded > 0 {
            try await generateDeepenPrompts(count: deepenNeeded)
        }

        // Clear old completed items
        try await db.clearCompletedQueueItems()

        print("QueueManager: Queue regeneration complete")
    }

    // MARK: - Protect Prompts

    private func generateProtectPrompts(count: Int) async throws {
        let holdings = try await db.fetchAllHoldings()

        guard !holdings.isEmpty else {
            print("QueueManager: No holdings to protect")
            return
        }

        // Prioritize by position size or time since last research
        let sortedHoldings = holdings.sorted { $0.shares * $0.costBasisPerShare > $1.shares * $1.costBasisPerShare }

        for holding in sortedHoldings.prefix(count) {
            let prompt = generateProtectPrompt(for: holding)
            try await db.insertQueueItem(
                category: "protect",
                promptTemplate: prompt,
                relatedTicker: holding.ticker,
                priority: 3 // Higher priority for protection
            )
        }
    }

    private func generateProtectPrompt(for holding: Holding) -> String {
        """
        Position Protection Analysis for \(holding.ticker)

        Current position: \(formatShares(holding.shares)) shares at $\(String(format: "%.2f", holding.costBasisPerShare)) cost basis.

        Research the following:

        1. **Competitive Threats**: What are the 2-3 biggest competitive threats to \(holding.ticker) in the next 6-12 months? Name specific competitors and their advantages.

        2. **Macro Risks**: What macro factors (rates, regulation, sector rotation) could negatively impact \(holding.ticker)? Be specific about mechanisms.

        3. **Execution Risks**: What are the key execution risks in the company's current strategy? What could go wrong?

        4. **Early Warning Signs**: What metrics or events should I monitor that would signal the investment thesis is breaking down?

        Cite specific sources for any claims. Flag confidence levels.
        """
    }

    // MARK: - Hunt Prompts

    private func generateHuntPrompts(count: Int) async throws {
        let profile = try await db.fetchUserProfile()
        let existingTickers = try await db.fetchAllHoldings().map(\.ticker)

        // Use LLM to generate hunt ideas based on profile
        let systemPrompt = """
        You are generating investment research prompts for a \(profile?.riskTolerance ?? "moderate")-risk investor with a \(profile?.investmentHorizon ?? "long_term") horizon.
        Goals: \(profile?.goals ?? "wealth preservation and growth")
        Constraints: \(profile?.constraints ?? "none")

        Current holdings: \(existingTickers.isEmpty ? "None" : existingTickers.joined(separator: ", "))

        Generate \(count) specific research prompts for potential new investment opportunities.
        Each prompt should:
        1. Focus on a specific company, sector, or theme
        2. NOT overlap with current holdings
        3. Include specific questions to investigate
        4. Match the investor's risk profile

        Format as a JSON array of objects with "ticker" (if applicable, null otherwise), "theme", and "prompt" fields.
        """

        do {
            let response = try await ollama.generate(
                prompt: "Generate \(count) investment research prompts.",
                system: systemPrompt,
                temperature: 0.7,
                maxTokens: 1500
            )

            // Parse and insert hunt items
            if let data = extractJSON(from: response).data(using: .utf8),
               let items = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                for item in items {
                    let ticker = item["ticker"] as? String
                    let prompt = item["prompt"] as? String ?? "Research new investment opportunities in your sector of interest."
                    try await db.insertQueueItem(
                        category: "hunt",
                        promptTemplate: prompt,
                        relatedTicker: ticker,
                        priority: 5
                    )
                }
            } else {
                // Fallback: insert generic hunt prompt
                try await db.insertQueueItem(
                    category: "hunt",
                    promptTemplate: generateDefaultHuntPrompt(profile: profile),
                    priority: 5
                )
            }
        } catch {
            print("QueueManager: Error generating hunt prompts: \(error)")
            // Insert fallback prompt
            try await db.insertQueueItem(
                category: "hunt",
                promptTemplate: generateDefaultHuntPrompt(profile: profile),
                priority: 5
            )
        }
    }

    private func generateDefaultHuntPrompt(profile: UserProfile?) -> String {
        """
        Investment Opportunity Scan

        Profile: \(profile?.riskTolerance ?? "moderate") risk, \(profile?.investmentHorizon ?? "long_term") horizon

        Research task:
        1. Identify 3 sectors or themes showing strong momentum with reasonable valuations
        2. For each, name 1-2 specific companies worth investigating
        3. Explain what catalysts could drive outperformance
        4. List the key risks to watch

        Focus on asymmetric opportunities where upside significantly exceeds downside risk.
        Cite specific data points and sources.
        """
    }

    // MARK: - Deepen Prompts

    private func generateDeepenPrompts(count: Int) async throws {
        let oldestTheses = try await db.fetchOldestUnreviewedTheses(limit: count)

        for thesis in oldestTheses {
            let prompt = generateDeepenPrompt(for: thesis)
            try await db.insertQueueItem(
                category: "deepen",
                promptTemplate: prompt,
                relatedTicker: thesis.ticker,
                relatedThesisId: thesis.id,
                priority: 4
            )
        }

        // If not enough theses, add generic deepen prompt
        if oldestTheses.count < count {
            try await db.insertQueueItem(
                category: "deepen",
                promptTemplate: generateGenericDeepenPrompt(),
                priority: 6
            )
        }
    }

    private func generateDeepenPrompt(for thesis: Thesis) -> String {
        let ageInDays = thesis.createdDate.map { Calendar.current.dateComponents([.day], from: $0, to: Date()).day ?? 0 } ?? 0

        return """
        Thesis Review: \(thesis.ticker)

        Original thesis (\(ageInDays) days old):
        [\(thesis.direction.uppercased())] "\(thesis.title)"

        Full rationale:
        "\(thesis.fullRationale)"

        Current confidence: \(thesis.confidencePercentage)%
        Contradictions detected: \(thesis.contradictionCount)

        Review tasks:
        1. **Validity Check**: Has anything material changed since this thesis was created? Check earnings, guidance, competitive dynamics.

        2. **Evidence Update**: What new evidence supports or contradicts this thesis? Be specific with dates and numbers.

        3. **Confidence Adjustment**: Based on new information, should confidence go up, down, or stay the same? Quantify the change.

        4. **Invalidation Triggers**: What specific events would cause you to abandon this thesis entirely?

        5. **Next Catalyst**: What's the next major event that will test this thesis?

        Cite sources. Be honest if the thesis is weakening.
        """
    }

    private func generateGenericDeepenPrompt() -> String {
        """
        Portfolio Conviction Review

        Review your current investment theses and ask:
        1. Which thesis has the weakest supporting evidence right now?
        2. Which thesis has been most challenged by recent events?
        3. What new information would make you significantly increase or decrease conviction in any position?

        For each identified thesis, outline specific research steps to strengthen or invalidate it.
        """
    }

    // MARK: - Helpers

    private func formatShares(_ shares: Double) -> String {
        if shares == Double(Int(shares)) {
            return String(Int(shares))
        }
        return String(format: "%.2f", shares)
    }

    private func extractJSON(from text: String) -> String {
        // Try to find JSON array
        if let start = text.firstIndex(of: "["),
           let end = text.lastIndex(of: "]") {
            return String(text[start...end])
        }
        // Try JSON object
        if let start = text.firstIndex(of: "{"),
           let end = text.lastIndex(of: "}") {
            return String(text[start...end])
        }
        return text
    }

    // MARK: - Queue Status

    func getQueueStatus() async throws -> QueueStatus {
        let counts = try await db.queueCountsByCategory()
        let pending = try await db.fetchPendingQueueItems()

        return QueueStatus(
            protectCount: counts["protect"] ?? 0,
            huntCount: counts["hunt"] ?? 0,
            deepenCount: counts["deepen"] ?? 0,
            totalPending: pending.count,
            nextItem: pending.first
        )
    }

    struct QueueStatus {
        let protectCount: Int
        let huntCount: Int
        let deepenCount: Int
        let totalPending: Int
        let nextItem: ResearchQueueItem?

        var isBalanced: Bool {
            let total = protectCount + huntCount + deepenCount
            guard total > 0 else { return true }

            let protectPct = Double(protectCount) / Double(total)
            let huntPct = Double(huntCount) / Double(total)
            let deepenPct = Double(deepenCount) / Double(total)

            // Allow 10% deviation from targets
            return abs(protectPct - 0.4) < 0.1 &&
                   abs(huntPct - 0.4) < 0.1 &&
                   abs(deepenPct - 0.2) < 0.1
        }
    }
}
