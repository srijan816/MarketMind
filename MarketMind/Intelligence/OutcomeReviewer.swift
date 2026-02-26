//
//  OutcomeReviewer.swift
//  MarketMind
//
//  Reviews investment decisions at 30/60/90 day intervals
//

import Foundation

actor OutcomeReviewer {

    private let db: DatabaseManager
    private let ollama: OllamaClient

    init(db: DatabaseManager, ollama: OllamaClient) {
        self.db = db
        self.ollama = ollama
    }

    // MARK: - Review Checking

    /// Check for decisions that need review and process them
    func checkForDueReviews() async throws {
        print("OutcomeReviewer: Checking for due reviews")

        let allDecisions = try await db.fetchAllDecisions()
        let now = Date()
        let calendar = Calendar.current

        var reviewCount = 0

        for decision in allDecisions {
            guard let createdDate = Date.fromISO8601(decision.createdAt) else { continue }
            let daysSince = calendar.dateComponents([.day], from: createdDate, to: now).day ?? 0

            // 30-day review
            if daysSince >= 30 && decision.review30dPrice == nil {
                try await performReview(decision: decision, reviewType: "30d", daysSince: daysSince)
                reviewCount += 1
            }

            // 60-day review
            if daysSince >= 60 && decision.review60dPrice == nil {
                try await performReview(decision: decision, reviewType: "60d", daysSince: daysSince)
                reviewCount += 1
            }

            // 90-day review
            if daysSince >= 90 && decision.review90dPrice == nil {
                try await performReview(decision: decision, reviewType: "90d", daysSince: daysSince)
                reviewCount += 1
            }
        }

        print("OutcomeReviewer: Completed \(reviewCount) reviews")
    }

    // MARK: - Individual Review

    private func performReview(decision: Decision, reviewType: String, daysSince: Int) async throws {
        print("OutcomeReviewer: Reviewing \(decision.ticker) \(decision.action) (\(reviewType))")

        // Fetch current price
        guard let latestPrice = try await db.fetchLatestPrice(forTicker: decision.ticker),
              let decisionPrice = decision.priceAtDecision else {
            print("OutcomeReviewer: Missing price data for \(decision.ticker)")
            return
        }

        let currentPrice = latestPrice.closePrice
        let changePct = ((currentPrice - decisionPrice) / decisionPrice) * 100

        // Generate review notes via local LLM
        let reviewPrompt = """
        Review this investment decision made \(daysSince) days ago:

        Ticker: \(decision.ticker)
        Action: \(decision.action.uppercased())
        Price at decision: $\(String(format: "%.2f", decisionPrice))
        Current price: $\(String(format: "%.2f", currentPrice))
        Price change: \(String(format: "%+.1f%%", changePct))

        Original reasoning:
        "\(decision.reasoning)"

        Confidence at decision: \(decision.confidencePercentage)%

        In 2-3 sentences, provide an honest assessment:
        1. Was the reasoning sound in hindsight? Did the thesis play out as expected?
        2. What has changed since the decision that affects the outlook?
        3. What specific lesson should be remembered from this decision?

        Be honest and specific. If it was a bad call, say so directly. No flattery.
        If it was a good call, acknowledge what worked without excessive praise.
        """

        let notes = try await ollama.generate(
            prompt: reviewPrompt,
            temperature: 0.3,
            maxTokens: 256
        )

        // Save the review
        try await db.updateDecisionReview(
            decisionId: decision.id!,
            reviewType: reviewType,
            price: currentPrice,
            notes: notes
        )

        print("OutcomeReviewer: Saved \(reviewType) review for \(decision.ticker)")
    }

    // MARK: - Analytics

    /// Get decision outcome statistics
    func getOutcomeStats() async throws -> OutcomeStats {
        let decisions = try await db.fetchAllDecisions()

        var stats = OutcomeStats()

        for decision in decisions {
            guard decision.priceAtDecision != nil else { continue }

            // Count by action type
            switch decision.action {
            case "buy", "increase":
                stats.buyDecisions += 1
            case "sell", "decrease":
                stats.sellDecisions += 1
            default:
                break
            }

            // Check 30-day outcomes
            if let return30d = decision.returnAtReview(reviewType: "30d") {
                if return30d > 0 {
                    stats.positive30d += 1
                } else {
                    stats.negative30d += 1
                }
                stats.total30dReviews += 1
                stats.avgReturn30d += return30d
            }

            // Check 60-day outcomes
            if let return60d = decision.returnAtReview(reviewType: "60d") {
                if return60d > 0 {
                    stats.positive60d += 1
                } else {
                    stats.negative60d += 1
                }
                stats.total60dReviews += 1
                stats.avgReturn60d += return60d
            }

            // Check 90-day outcomes
            if let return90d = decision.returnAtReview(reviewType: "90d") {
                if return90d > 0 {
                    stats.positive90d += 1
                } else {
                    stats.negative90d += 1
                }
                stats.total90dReviews += 1
                stats.avgReturn90d += return90d
            }
        }

        // Calculate averages
        if stats.total30dReviews > 0 {
            stats.avgReturn30d /= Double(stats.total30dReviews)
        }
        if stats.total60dReviews > 0 {
            stats.avgReturn60d /= Double(stats.total60dReviews)
        }
        if stats.total90dReviews > 0 {
            stats.avgReturn90d /= Double(stats.total90dReviews)
        }

        return stats
    }

    struct OutcomeStats {
        var buyDecisions: Int = 0
        var sellDecisions: Int = 0

        var total30dReviews: Int = 0
        var positive30d: Int = 0
        var negative30d: Int = 0
        var avgReturn30d: Double = 0

        var total60dReviews: Int = 0
        var positive60d: Int = 0
        var negative60d: Int = 0
        var avgReturn60d: Double = 0

        var total90dReviews: Int = 0
        var positive90d: Int = 0
        var negative90d: Int = 0
        var avgReturn90d: Double = 0

        var hitRate30d: Double {
            total30dReviews > 0 ? Double(positive30d) / Double(total30dReviews) : 0
        }

        var hitRate60d: Double {
            total60dReviews > 0 ? Double(positive60d) / Double(total60dReviews) : 0
        }

        var hitRate90d: Double {
            total90dReviews > 0 ? Double(positive90d) / Double(total90dReviews) : 0
        }
    }

    // MARK: - Decision Lessons

    /// Generate insights from past decisions
    func generateLessonsLearned() async throws -> String {
        let decisions = try await db.fetchAllDecisions()
        let reviewedDecisions = decisions.filter { $0.review30dPrice != nil || $0.review60dPrice != nil || $0.review90dPrice != nil }

        guard !reviewedDecisions.isEmpty else {
            return "Not enough reviewed decisions yet. Keep making decisions and they will be reviewed at 30/60/90 day intervals."
        }

        // Build summary of past decisions
        var summary = "Past decisions with outcomes:\n\n"
        for d in reviewedDecisions.prefix(10) {
            summary += "\(d.action.uppercased()) \(d.ticker) at $\(String(format: "%.2f", d.priceAtDecision ?? 0))\n"
            summary += "Reasoning: \(d.reasoning.prefix(100))\n"

            if let r30 = d.returnAtReview(reviewType: "30d") {
                summary += "30d return: \(String(format: "%+.1f%%", r30))\n"
                if let notes = d.review30dNotes { summary += "Notes: \(notes.prefix(100))\n" }
            }
            summary += "\n"
        }

        let prompt = """
        Based on these past investment decisions and their outcomes:

        \(summary)

        Identify:
        1. Patterns in successful decisions (what worked?)
        2. Patterns in unsuccessful decisions (what didn't work?)
        3. Biases that may be affecting decision quality
        4. Specific, actionable improvements for future decisions

        Be direct and specific. Reference the actual decisions above.
        """

        return try await ollama.generate(prompt: prompt, temperature: 0.4, maxTokens: 512)
    }
}
