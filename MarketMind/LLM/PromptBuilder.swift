//
//  PromptBuilder.swift
//  MarketMind
//
//  Builds context-aware prompts enriched with portfolio and research history
//

import Foundation

actor PromptBuilder {

    private let db: DatabaseManager

    init(db: DatabaseManager) {
        self.db = db
    }

    // MARK: - Main Prompt Generation

    /// Build the next research prompt with full context
    func buildNextPrompt() async throws -> String {
        // 1. Get current portfolio state
        let holdings = try await db.fetchAllHoldings()
        let portfolioSummary = formatPortfolioSummary(holdings)

        // 2. Get active theses
        let theses = try await db.fetchActiveTheses()
        let thesesSummary = formatThesesSummary(theses)

        // 3. Get research queue (what to investigate next)
        let nextQueueItem = try await db.fetchNextQueueItem()

        // 4. Get recent research (last 5 entries) for continuity
        let recentResearch = try await db.fetchRecentResearch(limit: 5)
        let recentSummary = formatRecentResearch(recentResearch)

        // 5. Get user profile
        let profile = try await db.fetchUserProfile()

        // 6. Build the prompt
        let prompt = """
        Context about the person asking (do not repeat this back, just use it to inform your response):
        - Risk tolerance: \(profile?.riskTolerance ?? "moderate")
        - Investment horizon: \(profile?.investmentHorizon ?? "long_term")
        - Goals: \(profile?.goals ?? "wealth preservation and growth")
        - Constraints: \(profile?.constraints ?? "none specified")

        Current portfolio:
        \(portfolioSummary)

        Active investment theses:
        \(thesesSummary)

        Recent research context:
        \(recentSummary)

        \(nextQueueItem?.promptTemplate ?? defaultResearchPrompt)

        IMPORTANT: Cite specific sources for any factual claims. Flag your confidence level (high/medium/low) for each major assertion. If you are uncertain about something, say so explicitly.
        """

        return prompt
    }

    /// Build a prompt for a specific ticker
    func buildTickerPrompt(ticker: String) async throws -> String {
        let holding = try await db.fetchHolding(ticker: ticker)
        let theses = try await db.fetchActiveTheses(forTicker: ticker)
        let latestPrice = try await db.fetchLatestPrice(forTicker: ticker)
        let profile = try await db.fetchUserProfile()

        var context = "Analyzing \(ticker)"

        if let h = holding {
            context += "\n\nCurrent position: \(h.shares) shares at $\(String(format: "%.2f", h.costBasisPerShare)) cost basis"
            if let price = latestPrice {
                let gain = h.gainLossPercent(at: price.closePrice)
                context += "\nCurrent price: \(price.formattedPrice) (\(String(format: "%+.1f%%", gain)) return)"
            }
        }

        if !theses.isEmpty {
            context += "\n\nActive theses on \(ticker):"
            for thesis in theses {
                context += "\n- [\(thesis.direction.uppercased())] \(thesis.title)"
                if thesis.hasContradictions {
                    context += " ⚠️ \(thesis.contradictionCount) contradiction(s)"
                }
            }
        }

        let prompt = """
        Context about the investor:
        - Risk tolerance: \(profile?.riskTolerance ?? "moderate")
        - Investment horizon: \(profile?.investmentHorizon ?? "long_term")

        \(context)

        What are the 2-3 most important questions I should be asking about \(ticker) right now?
        Consider: recent earnings, competitive positioning, macro headwinds/tailwinds, and any thesis-threatening developments.

        For each question, explain why it matters and what answer would change the investment thesis.
        """

        return prompt
    }

    /// Build a counter-argument prompt for a thesis
    func buildCounterArgumentPrompt(thesis: Thesis) async throws -> String {
        let profile = try await db.fetchUserProfile()

        return """
        I want you to steelman the opposing view to this investment thesis:

        Thesis: [\(thesis.direction.uppercased())] \(thesis.ticker)
        "\(thesis.title)"

        Full rationale:
        "\(thesis.fullRationale)"

        Current confidence: \(thesis.confidencePercentage)%

        Your task:
        1. Present the strongest possible case AGAINST this thesis
        2. Identify specific scenarios that would invalidate it
        3. List 2-3 factual claims that, if true, would undermine the thesis
        4. Suggest specific metrics or events to watch that would signal the thesis is wrong

        Be specific. Use concrete examples. Don't hedge.

        Investor context: \(profile?.riskTolerance ?? "moderate") risk tolerance, \(profile?.investmentHorizon ?? "long_term") horizon.
        """
    }

    // MARK: - Formatting Helpers

    private func formatPortfolioSummary(_ holdings: [Holding]) -> String {
        guard !holdings.isEmpty else {
            return "No holdings entered yet."
        }

        return holdings.map { h in
            "  \(h.ticker): \(formatShares(h.shares)) shares @ $\(String(format: "%.2f", h.costBasisPerShare)) cost basis (\(h.accountType))"
        }.joined(separator: "\n")
    }

    private func formatThesesSummary(_ theses: [Thesis]) -> String {
        guard !theses.isEmpty else {
            return "No active theses."
        }

        return theses.map { t in
            var line = "  [\(t.direction.uppercased())] \(t.ticker): \(t.title) (confidence: \(t.confidencePercentage)%"
            if t.hasContradictions {
                line += ", ⚠️ \(t.contradictionCount) contradiction(s)"
            }
            line += ")"
            return line
        }.joined(separator: "\n")
    }

    private func formatRecentResearch(_ entries: [ResearchEntry]) -> String {
        guard !entries.isEmpty else {
            return "No recent research."
        }

        return entries.compactMap { $0.summary }
            .enumerated()
            .map { i, s in "  [\(i+1)] \(s)" }
            .joined(separator: "\n")
    }

    private func formatShares(_ shares: Double) -> String {
        if shares == Double(Int(shares)) {
            return String(Int(shares))
        }
        return String(format: "%.2f", shares)
    }

    private var defaultResearchPrompt: String {
        "Based on the above, what is the single most important question I should be researching right now about my portfolio? Be specific and cite why."
    }

    // MARK: - Quick Prompts

    /// Build a quick risk assessment prompt
    func buildRiskAssessmentPrompt() async throws -> String {
        let holdings = try await db.fetchAllHoldings()
        let theses = try await db.fetchActiveTheses()
        let profile = try await db.fetchUserProfile()

        let tickers = holdings.map(\.ticker).joined(separator: ", ")
        let thesesWithContradictions = theses.filter { $0.hasContradictions }

        var prompt = """
        Portfolio: \(tickers.isEmpty ? "No holdings" : tickers)
        Risk tolerance: \(profile?.riskTolerance ?? "moderate")

        """

        if !thesesWithContradictions.isEmpty {
            prompt += "Theses with contradictions:\n"
            for t in thesesWithContradictions {
                prompt += "- \(t.ticker): \(t.title) (\(t.contradictionCount) contradictions)\n"
            }
            prompt += "\n"
        }

        prompt += """
        What are the top 3 risks to this portfolio right now?
        For each risk:
        1. Describe the specific threat
        2. Estimate probability (low/medium/high)
        3. Estimate impact if it materializes
        4. Suggest one concrete action to mitigate it

        Be specific to my holdings. Don't give generic advice.
        """

        return prompt
    }

    /// Build a research synthesis prompt
    func buildSynthesisPrompt(forTicker ticker: String? = nil) async throws -> String {
        let recentResearch = try await db.fetchRecentResearch(limit: 20)

        let filtered = ticker != nil
            ? recentResearch.filter { $0.tickersArray.contains(ticker!.uppercased()) }
            : recentResearch

        guard !filtered.isEmpty else {
            return "No research found\(ticker != nil ? " for \(ticker!)" : ""). Capture some research first."
        }

        let summaries = filtered.compactMap(\.summary).joined(separator: "\n\n")

        return """
        Synthesize the following research\(ticker != nil ? " about \(ticker!)" : ""):

        \(summaries)

        Provide:
        1. Key themes and patterns across the research
        2. Points of consensus
        3. Points of disagreement or contradiction
        4. Most actionable insight
        5. Biggest remaining question

        Be concise but specific.
        """
    }
}
