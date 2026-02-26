//
//  WeeklySynthesizer.swift
//  MarketMind
//
//  Generates comprehensive weekly investment reviews (Sunday mornings)
//

import Foundation

actor WeeklySynthesizer {

    private let ollama: OllamaClient
    private let tts: ChatterboxClient
    private let db: DatabaseManager
    private let resourceCoordinator: ResourceCoordinator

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

    // MARK: - Weekly Review Generation

    func generateWeeklyReview() async throws -> DailyBrief {
        print("WeeklySynthesizer: Starting weekly review generation")

        // Get data from the past week
        let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date())!
        let weekAgoStr = weekAgo.iso8601String

        // Gather all components
        let weekResearch = try await db.fetchResearchSince(date: weekAgoStr)
        let allTheses = try await db.fetchActiveTheses()
        let contradictions = allTheses.filter { $0.contradictionCount > 0 }
        let holdings = try await db.fetchAllHoldings()
        let weekDecisions = try await db.fetchDecisionsSince(date: weekAgoStr)
        let pendingReviews = try await db.fetchDecisionsNeedingReview()
        let prices = try await db.fetchLatestPrices()
        let profile = try await db.fetchUserProfile()

        // Calculate metrics
        let metrics = calculatePortfolioMetrics(holdings: holdings, prices: prices)

        // Acquire Ollama
        guard await resourceCoordinator.acquireOllama() else {
            throw WeeklyError.resourceBusy
        }

        let reviewText: String
        do {
            reviewText = try await generateReviewText(
                weekResearch: weekResearch,
                theses: allTheses,
                contradictions: contradictions,
                decisions: weekDecisions,
                pendingReviews: pendingReviews,
                metrics: metrics,
                profile: profile
            )
        } catch {
            await resourceCoordinator.release()
            throw error
        }

        await resourceCoordinator.release()

        // Generate audio (always attempt, with local system fallback).
        let (audioPath, durationSeconds) = await generateAudio(
            for: reviewText,
            filenamePrefix: "weekly_review"
        )

        // Save to database
        let tickers = holdings.map(\.ticker)
        let portfolioSnapshot = try? JSONEncoder().encode(holdings)
        let snapshotString = portfolioSnapshot.flatMap { String(data: $0, encoding: .utf8) }

        var brief = DailyBrief.create(
            briefType: .weekly,
            markdownContent: reviewText,
            audioFilePath: audioPath,
            durationSeconds: durationSeconds,
            tickersCovered: tickers,
            portfolioSnapshot: snapshotString
        )

        _ = try await db.insertBrief(&brief)

        print("WeeklySynthesizer: Weekly review generated successfully")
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
                print("WeeklySynthesizer: Chatterbox TTS failed, attempting system voice fallback: \(error)")
                do {
                    audioPath = try await tts.synthesizeWithSystemVoiceFallback(text: text, outputFilename: filename)
                } catch {
                    print("WeeklySynthesizer: System voice fallback failed: \(error)")
                }
            }
            await resourceCoordinator.release()
        } else {
            do {
                audioPath = try await tts.synthesizeWithSystemVoiceFallback(text: text, outputFilename: filename)
            } catch {
                print("WeeklySynthesizer: Resource busy and system voice unavailable, trying normal synthesis: \(error)")
                do {
                    audioPath = try await tts.synthesize(text: text, outputFilename: filename)
                } catch {
                    print("WeeklySynthesizer: Final TTS attempt failed: \(error)")
                }
            }
        }

        return (audioPath, audioPath == nil ? nil : estimatedDuration)
    }

    private func generateReviewText(
        weekResearch: [ResearchEntry],
        theses: [Thesis],
        contradictions: [Thesis],
        decisions: [Decision],
        pendingReviews: [Decision],
        metrics: PortfolioMetrics,
        profile: UserProfile?
    ) async throws -> String {
        let synthesisPrompt = """
        You are composing a 10-minute spoken weekly investment review for a \(profile?.riskTolerance ?? "moderate")-risk investor with a \(profile?.investmentHorizon ?? "long_term") horizon.

        Speak in second person. Be calm, analytical, balanced. Never hype. Never panic.
        For every bullish point, include a counterargument.
        For every bearish concern, include a potential silver lining.

        PORTFOLIO STATE:
        Total value: $\(String(format: "%.0f", metrics.totalValue))
        Total cost: $\(String(format: "%.0f", metrics.totalCost))
        Return: \(String(format: "%+.1f%%", metrics.totalGainLossPct))

        Holdings:
        \(metrics.holdings.map {
            "\($0.ticker): $\(String(format: "%.0f", $0.value)) (\(String(format: "%.1f%%", $0.allocationPct)) allocation, \(String(format: "%+.1f%%", $0.gainLossPct)) total return)"
        }.joined(separator: "\n"))

        ACTIVE THESES (\(theses.count)):
        \(theses.map {
            "[\($0.direction.uppercased())] \($0.ticker): \($0.title) — confidence: \($0.confidencePercentage)%, contradictions: \($0.contradictionCount), created: \($0.createdAt.prefix(10))"
        }.joined(separator: "\n"))

        CONTRADICTIONS FLAGGED:
        \(contradictions.isEmpty ? "None this week." : contradictions.map {
            "\($0.ticker): \($0.contradictionCount) contradictions — original thesis: \($0.title)"
        }.joined(separator: "\n"))

        THIS WEEK'S RESEARCH (\(weekResearch.count) entries):
        \(weekResearch.compactMap(\.summary).prefix(10).enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))

        DECISIONS MADE THIS WEEK (\(decisions.count)):
        \(decisions.isEmpty ? "None" : decisions.map {
            "\($0.action.uppercased()) \($0.ticker) — reasoning: \(String($0.reasoning.prefix(100)))"
        }.joined(separator: "\n"))

        PENDING DECISION REVIEWS:
        \(pendingReviews.isEmpty ? "None due" : pendingReviews.map {
            "\($0.ticker) \($0.action) from \($0.createdAt.prefix(10)) — outcome check due"
        }.joined(separator: "\n"))

        STRUCTURE YOUR REVIEW:
        1. Portfolio Health Overview (2 min): Performance, allocation drift, any positions needing attention
        2. Research Synthesis (3 min): Key themes from this week's research, what patterns are emerging
        3. Thesis Report Card (2 min): Which theses got stronger, which got weaker, any invalidations needed
        4. Contradiction Deep Dive (1 min): Explain each contradiction and what it means
        5. Three Asymmetric Opportunities (1 min): Based on everything above, three specific things worth investigating next week — OR say "nothing meets the bar this week, stay the course"
        6. One "Do Nothing" Recommendation (30 sec): If applicable, explicitly name positions or urges to resist

        END WITH: "\(DailyBriefGenerator.disclaimer)"

        Write as natural spoken text. Flowing paragraphs. Under 2000 words.
        """

        return try await ollama.generate(
            prompt: synthesisPrompt,
            temperature: 0.4,
            maxTokens: 3000
        )
    }

    // MARK: - Helpers

    private func calculatePortfolioMetrics(holdings: [Holding], prices: [String: PriceHistory]) -> PortfolioMetrics {
        var totalValue: Double = 0
        var totalCost: Double = 0
        var holdingDetails: [(ticker: String, value: Double, allocationPct: Double, gainLossPct: Double)] = []

        for holding in holdings {
            let currentPrice = prices[holding.ticker]?.closePrice ?? holding.costBasisPerShare
            let value = holding.shares * currentPrice
            let cost = holding.shares * holding.costBasisPerShare
            totalValue += value
            totalCost += cost
        }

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

    struct PortfolioMetrics {
        let totalValue: Double
        let totalCost: Double
        let totalGainLossPct: Double
        let holdings: [(ticker: String, value: Double, allocationPct: Double, gainLossPct: Double)]
    }

    enum WeeklyError: Error, LocalizedError {
        case resourceBusy
        case generationFailed(String)

        var errorDescription: String? {
            switch self {
            case .resourceBusy: return "Resources are busy. Try again later."
            case .generationFailed(let msg): return "Weekly review generation failed: \(msg)"
            }
        }
    }
}
