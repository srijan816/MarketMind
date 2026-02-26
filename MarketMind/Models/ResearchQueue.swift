//
//  ResearchQueue.swift
//  MarketMind
//
//  Research queue: what to research next
//

import Foundation
import GRDB

struct ResearchQueueItem: Codable, Identifiable, Sendable {
    var id: Int64?
    var createdAt: String
    var category: String
    var promptTemplate: String
    var contextSnapshot: String?
    var priority: Int
    var status: String
    var completedAt: String?
    var relatedTicker: String?
    var relatedThesisId: Int64?

    enum Category: String, CaseIterable {
        case protect   // 40% - Research threats to existing holdings
        case hunt      // 40% - Research new opportunities
        case deepen    // 20% - Revisit and deepen existing theses

        var description: String {
            switch self {
            case .protect: return "Protect existing positions"
            case .hunt: return "Hunt for new opportunities"
            case .deepen: return "Deepen existing theses"
            }
        }

        var targetPercentage: Int {
            switch self {
            case .protect: return 40
            case .hunt: return 40
            case .deepen: return 20
            }
        }
    }

    enum Status: String, CaseIterable {
        case pending
        case inProgress = "in_progress"
        case completed
        case skipped
    }

    var categoryEnum: Category? {
        Category(rawValue: category)
    }

    var statusEnum: Status? {
        Status(rawValue: status)
    }

    var createdDate: Date? {
        ISO8601DateFormatter().date(from: createdAt)
    }

    var completedDate: Date? {
        guard let date = completedAt else { return nil }
        return ISO8601DateFormatter().date(from: date)
    }

    var isPending: Bool {
        status == Status.pending.rawValue
    }
}

extension ResearchQueueItem: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "research_queue"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension ResearchQueueItem {
    static func create(
        category: Category,
        promptTemplate: String,
        priority: Int = 5,
        relatedTicker: String? = nil,
        relatedThesisId: Int64? = nil,
        contextSnapshot: String? = nil
    ) -> ResearchQueueItem {
        ResearchQueueItem(
            id: nil,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            category: category.rawValue,
            promptTemplate: promptTemplate,
            contextSnapshot: contextSnapshot,
            priority: priority,
            status: Status.pending.rawValue,
            completedAt: nil,
            relatedTicker: relatedTicker?.uppercased(),
            relatedThesisId: relatedThesisId
        )
    }
}
