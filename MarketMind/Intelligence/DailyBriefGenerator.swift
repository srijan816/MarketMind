//
//  DailyBriefGenerator.swift
//  MarketMind
//
//  Generates daily morning briefs with portfolio analysis and audio
//

import Foundation

actor DailyBriefGenerator {

    private let ollama: OllamaClient
    private let tts: ChatterboxClient
    private let db: DatabaseManager
    private let resourceCoordinator: ResourceCoordinator

    // Mandatory disclaimer - hardcoded, cannot be changed
    static let disclaimer = """
    Verify all facts independently. Past performance does not indicate future results. \
    This is a radar, not a recommendation. You are 100% responsible for every financial decision.
    """

    init(
        ollama: OllamaClient,
        tts: ChatterboxClient,
        db: DatabaseManager,
        resourceCoordinator: ResourceCoordinator
    ) {
        self.ollama = ollama
        self.tts = tts
        self.db = db
        self.resourceCoordinator = resourceCoordinator
    }

    // MARK: - Brief Generation

    /// Generate the daily morning brief
    func generateMorningBrief() async throws -> DailyBrief {
        print("DailyBriefGenerator: Starting morning brief generation")

        // 1. Fetch all components
        let holdings = try await db.fetchAllHoldings()
        let latestPrices = try await db.fetchLatestPrices()
        let activeTheses = try await db.fetchActiveTheses()
        let contradictions = activeTheses.filter { $0.contradictionCount > 0 }
        let recentResearch = try await db.fetchRecentResearch(limit: 10)
        let pendingDecisionReviews = try await db.fetchDecisionsNeedingReview()
        let profile = try await db.fetchUserProfile()

        // 2. Calculate portfolio metrics locally
        let portfolioMetrics = calculatePortfolioMetrics(holdings: holdings, prices: latestPrices)

        // 3. Acquire Ollama for text generation
        guard await resourceCoordinator.acquireOllama() else {
            throw BriefError.resourceBusy
        }

        let briefText: String
        do {
            briefText = try await generateBriefText(
                portfolioMetrics: portfolioMetrics,
                theses: activeTheses,
                contradictions: contradictions,
                research: recentResearch,
                pendingReviews: pendingDecisionReviews,
                profile: profile
            )
        } catch {
            await resourceCoordinator.release()
            throw error
        }

        await resourceCoordinator.release()

        // 4. Generate audio (always attempt, with local system fallback).
        let (audioPath, durationSeconds) = await generateAudio(
            for: briefText,
            filenamePrefix: "morning_brief"
        )

        // 5. Save to database
        let tickers = holdings.map(\.ticker)
        let portfolioSnapshot = try? JSONEncoder().encode(holdings)
        let snapshotString = portfolioSnapshot.flatMap { String(data: $0, encoding: .utf8) }

        var brief = DailyBrief.create(
            briefType: .morning,
            markdownContent: briefText,
            audioFilePath: audioPath,
            durationSeconds: durationSeconds,
            tickersCovered: tickers,
            portfolioSnapshot: snapshotString
        )

        _ = try await db.insertBrief(&brief)

        print("DailyBriefGenerator: Morning brief generated successfully")
        return brief
    }

    private func generateAudio(
        for text: String,
        filenamePrefix: String
    ) async -> (audioPath: String?, durationSeconds: Int?) {
        let filename = "\(filenamePrefix)_\(Date().fileDateTimeMillisString)_\(UUID().uuidString.prefix(8)).wav"
        var audioPath: String?
        let wordCount = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.count
        let estimatedDuration = Int((Double(wordCount) / 150.0) * 60.0)

        if await resourceCoordinator.acquireChatterbox() {
            do {
                audioPath = try await tts.synthesize(text: text, outputFilename: filename)
            } catch {
                print("DailyBriefGenerator: Chatterbox TTS failed, attempting system voice fallback: \(error)")
                do {
                    audioPath = try await tts.synthesizeWithSystemVoiceFallback(text: text, outputFilename: filename)
                } catch {
                    print("DailyBriefGenerator: System voice fallback failed: \(error)")
                }
            }
            await resourceCoordinator.release()
        } else {
            // If Chatterbox resource is busy, force local synthesis so every brief still gets audio.
            do {
                audioPath = try await tts.synthesizeWithSystemVoiceFallback(text: text, outputFilename: filename)
            } catch {
                print("DailyBriefGenerator: Resource busy and system voice unavailable, trying normal synthesis: \(error)")
                do {
                    audioPath = try await tts.synthesize(text: text, outputFilename: filename)
                } catch {
                    print("DailyBriefGenerator: Final TTS attempt failed: \(error)")
                }
            }
        }

        return (audioPath, audioPath == nil ? nil : estimatedDuration)
    }

    private func generateBriefText(
        portfolioMetrics: PortfolioMetrics,
        theses: [Thesis],
        contradictions: [Thesis],
        research: [ResearchEntry],
        pendingReviews: [Decision],
        profile: UserProfile?
    ) async throws -> String {
        let synthesisPrompt = """
        You are composing a 2-minute spoken morning investment brief for a \(profile?.riskTolerance ?? "moderate")-risk investor.
        Write in second person ("your portfolio", "you should consider").
        Be calm, professional, and factual. No hype. No fear.

        For every bullish assertion, mention at least one risk.
        For every bearish concern, mention at least one potential upside.

        PORTFOLIO OVERVIEW:
        Total value: $\(String(format: "%.0f", portfolioMetrics.totalValue))
        Total cost basis: $\(String(format: "%.0f", portfolioMetrics.totalCost))
        Overall return: \(String(format: "%+.1f%%", portfolioMetrics.totalGainLossPct))

        Holdings:
        \(portfolioMetrics.holdings.map {
            "\($0.ticker): $\(String(format: "%.0f", $0.value)) (\(String(format: "%.1f%%", $0.allocationPct)) allocation, \(String(format: "%+.1f%%", $0.gainLossPct)) return)"
        }.joined(separator: "\n"))

        ACTIVE THESES (\(theses.count)):
        \(theses.isEmpty ? "None" : theses.map {
            "[\($0.direction.uppercased())] \($0.ticker): \($0.title) — confidence: \($0.confidencePercentage)%"
        }.joined(separator: "\n"))

        \(contradictions.isEmpty ? "" : """
        CONTRADICTIONS DETECTED:
        \(contradictions.map { "\($0.ticker): \($0.contradictionCount) contradicting data points since thesis creation" }.joined(separator: "\n"))
        """)

        RECENT RESEARCH HIGHLIGHTS:
        \(research.compactMap(\.summary).prefix(5).enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))

        \(pendingReviews.isEmpty ? "" : """
        DECISIONS DUE FOR REVIEW:
        \(pendingReviews.map { "\($0.ticker) \($0.action) on \($0.createdAt.prefix(10)) — check outcome" }.joined(separator: "\n"))
        """)

        STRUCTURE YOUR BRIEF AS:
        1. Portfolio Health (30 sec): Overall status, any allocation drift, notable movers
        2. Key Developments (45 sec): Most important new information from research
        3. Thesis Updates (30 sec): Any theses strengthened, weakened, or contradicted
        4. Action Items (15 sec): What deserves attention today (or "nothing requires action today")

        END WITH: "\(Self.disclaimer)"

        Write as natural spoken text. No bullet points. No markdown. Flowing paragraphs meant to be read aloud.
        Keep it under 500 words.
        """

        return try await ollama.generate(
            prompt: synthesisPrompt,
            temperature: 0.4,
            maxTokens: 1024
        )
    }

    // MARK: - Portfolio Metrics

    private func calculatePortfolioMetrics(holdings: [Holding], prices: [String: PriceHistory]) -> PortfolioMetrics {
        var totalValue: Double = 0
        var totalCost: Double = 0
        var holdingDetails: [(ticker: String, value: Double, allocationPct: Double, gainLossPct: Double)] = []

        // First pass: calculate totals
        for holding in holdings {
            let currentPrice = prices[holding.ticker]?.closePrice ?? holding.costBasisPerShare
            let value = holding.shares * currentPrice
            let cost = holding.shares * holding.costBasisPerShare
            totalValue += value
            totalCost += cost
        }

        // Second pass: calculate percentages
        for holding in holdings {
            let currentPrice = prices[holding.ticker]?.closePrice ?? holding.costBasisPerShare
            let value = holding.shares * currentPrice
            let cost = holding.shares * holding.costBasisPerShare
            let allocationPct = totalValue > 0 ? (value / totalValue) * 100 : 0
            let gainLossPct = cost > 0 ? ((value - cost) / cost) * 100 : 0
            holdingDetails.append((holding.ticker, value, allocationPct, gainLossPct))
        }

        return PortfolioMetrics(
            totalValue: totalValue,
            totalCost: totalCost,
            totalGainLossPct: totalCost > 0 ? ((totalValue - totalCost) / totalCost) * 100 : 0,
            holdings: holdingDetails
        )
    }

    // MARK: - Types

    struct PortfolioMetrics {
        let totalValue: Double
        let totalCost: Double
        let totalGainLossPct: Double
        let holdings: [(ticker: String, value: Double, allocationPct: Double, gainLossPct: Double)]

        var description: String {
            """
            Total value: $\(String(format: "%.0f", totalValue))
            Total cost: $\(String(format: "%.0f", totalCost))
            Return: \(String(format: "%+.1f%%", totalGainLossPct))
            """
        }
    }

    enum BriefError: Error, LocalizedError {
        case resourceBusy
        case generationFailed(String)

        var errorDescription: String? {
            switch self {
            case .resourceBusy: return "Another service is currently using resources. Try again shortly."
            case .generationFailed(let msg): return "Brief generation failed: \(msg)"
            }
        }
    }
}
