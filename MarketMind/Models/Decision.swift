//
//  Decision.swift
//  MarketMind
//
//  Decision journal with outcome tracking
//

import Foundation
import GRDB

struct Decision: Codable, Identifiable, Sendable {
    var id: Int64?
    var createdAt: String
    var ticker: String
    var action: String
    var amount: Double?
    var priceAtDecision: Double?
    var reasoning: String
    var confidence: Double
    var relatedThesisIds: String?
    var portfolioSnapshot: String?
    var verificationConfirmed: Int

    // Outcome tracking fields
    var review30dPrice: Double?
    var review30dNotes: String?
    var review30dDate: String?
    var review60dPrice: Double?
    var review60dNotes: String?
    var review60dDate: String?
    var review90dPrice: Double?
    var review90dNotes: String?
    var review90dDate: String?

    enum Action: String, CaseIterable {
        case buy
        case sell
        case hold
        case addWatchlist = "add_watchlist"
        case removeWatchlist = "remove_watchlist"
        case increase
        case decrease
    }

    var actionEnum: Action? {
        Action(rawValue: action)
    }

    var relatedThesisIdsArray: [Int64] {
        guard let json = relatedThesisIds,
              let data = json.data(using: .utf8),
              let array = try? JSONDecoder().decode([Int64].self, from: data) else {
            return []
        }
        return array
    }

    var createdDate: Date? {
        ISO8601DateFormatter().date(from: createdAt)
    }

    var confidencePercentage: Int {
        Int(confidence * 100)
    }

    var isVerified: Bool {
        verificationConfirmed == 1
    }

    var needs30dReview: Bool {
        guard review30dPrice == nil,
              let created = createdDate else { return false }
        let daysSince = Calendar.current.dateComponents([.day], from: created, to: Date()).day ?? 0
        return daysSince >= 30
    }

    var needs60dReview: Bool {
        guard review60dPrice == nil,
              let created = createdDate else { return false }
        let daysSince = Calendar.current.dateComponents([.day], from: created, to: Date()).day ?? 0
        return daysSince >= 60
    }

    var needs90dReview: Bool {
        guard review90dPrice == nil,
              let created = createdDate else { return false }
        let daysSince = Calendar.current.dateComponents([.day], from: created, to: Date()).day ?? 0
        return daysSince >= 90
    }

    func returnAtReview(reviewType: String) -> Double? {
        guard let decisionPrice = priceAtDecision else { return nil }
        let reviewPrice: Double?
        switch reviewType {
        case "30d": reviewPrice = review30dPrice
        case "60d": reviewPrice = review60dPrice
        case "90d": reviewPrice = review90dPrice
        default: return nil
        }
        guard let price = reviewPrice else { return nil }
        return ((price - decisionPrice) / decisionPrice) * 100
    }
}

extension Decision: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "decision"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension Decision {
    static func create(
        ticker: String,
        action: Action,
        amount: Double? = nil,
        priceAtDecision: Double? = nil,
        reasoning: String,
        confidence: Double,
        relatedThesisIds: [Int64]? = nil,
        portfolioSnapshot: String? = nil
    ) -> Decision {
        var thesisIdsJson: String? = nil
        if let ids = relatedThesisIds, !ids.isEmpty {
            if let data = try? JSONEncoder().encode(ids) {
                thesisIdsJson = String(data: data, encoding: .utf8)
            }
        }
        return Decision(
            id: nil,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            ticker: ticker.uppercased(),
            action: action.rawValue,
            amount: amount,
            priceAtDecision: priceAtDecision,
            reasoning: reasoning,
            confidence: confidence,
            relatedThesisIds: thesisIdsJson,
            portfolioSnapshot: portfolioSnapshot,
            verificationConfirmed: 1,
            review30dPrice: nil,
            review30dNotes: nil,
            review30dDate: nil,
            review60dPrice: nil,
            review60dNotes: nil,
            review60dDate: nil,
            review90dPrice: nil,
            review90dNotes: nil,
            review90dDate: nil
        )
    }
}
