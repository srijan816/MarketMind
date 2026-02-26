//
//  Thesis.swift
//  MarketMind
//
//  Structured investment theses extracted from research
//

import Foundation
import GRDB

struct Thesis: Codable, Identifiable, Sendable {
    var id: Int64?
    var createdAt: String
    var updatedAt: String
    var ticker: String
    var direction: String
    var title: String
    var fullRationale: String
    var confidence: Double
    var status: String
    var invalidationReason: String?
    var targetPrice: Double?
    var timeHorizon: String?
    var sourceEntryIds: String?
    var lastReviewedAt: String?
    var contradictionCount: Int

    enum Direction: String, CaseIterable {
        case bullish
        case bearish
        case neutral
    }

    enum Status: String, CaseIterable {
        case active
        case invalidated
        case realized
        case expired
    }

    enum TimeHorizon: String, CaseIterable {
        case days
        case weeks
        case months
        case years
    }

    var directionEnum: Direction? {
        Direction(rawValue: direction)
    }

    var statusEnum: Status? {
        Status(rawValue: status)
    }

    var sourceEntryIdsArray: [Int64] {
        guard let json = sourceEntryIds,
              let data = json.data(using: .utf8),
              let array = try? JSONDecoder().decode([Int64].self, from: data) else {
            return []
        }
        return array
    }

    var createdDate: Date? {
        ISO8601DateFormatter().date(from: createdAt)
    }

    var hasContradictions: Bool {
        contradictionCount > 0
    }

    var confidencePercentage: Int {
        Int(confidence * 100)
    }
}

extension Thesis: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "thesis"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension Thesis {
    static func create(
        ticker: String,
        direction: Direction,
        title: String,
        fullRationale: String,
        confidence: Double = 0.5,
        targetPrice: Double? = nil,
        timeHorizon: TimeHorizon? = nil,
        sourceEntryId: Int64? = nil
    ) -> Thesis {
        let now = ISO8601DateFormatter().string(from: Date())
        var sourceIds: String? = nil
        if let entryId = sourceEntryId {
            sourceIds = "[\(entryId)]"
        }
        return Thesis(
            id: nil,
            createdAt: now,
            updatedAt: now,
            ticker: ticker.uppercased(),
            direction: direction.rawValue,
            title: title,
            fullRationale: fullRationale,
            confidence: confidence,
            status: Status.active.rawValue,
            invalidationReason: nil,
            targetPrice: targetPrice,
            timeHorizon: timeHorizon?.rawValue,
            sourceEntryIds: sourceIds,
            lastReviewedAt: nil,
            contradictionCount: 0
        )
    }
}
