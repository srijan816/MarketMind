//
//  ResearchEntry.swift
//  MarketMind
//
//  Research entries: every clipboard capture from LLM sessions
//

import Foundation
import GRDB

struct ResearchEntry: Codable, Identifiable, Sendable {
    var id: Int64?
    var createdAt: String
    var sourceLLM: String
    var sourceURL: String?
    var category: String
    var rawText: String
    var summary: String?
    var tickersMentioned: String?
    var thesisDirection: String?
    var confidenceScore: Double?
    var isProcessed: Int
    var sessionId: String?
    var wordCount: Int?
    var parentEntryId: Int64?
    var audioFilePath: String?
    var audioDurationSeconds: Int?

    enum Category: String, CaseIterable {
        case research
        case portfolioImpact = "portfolio_impact"
        case opportunity
        case risk
        case thesis
        case counterArgument = "counter_argument"
    }

    enum ThesisDirection: String, CaseIterable {
        case bullish
        case bearish
        case neutral
    }

    var tickersArray: [String] {
        guard let json = tickersMentioned,
              let data = json.data(using: .utf8),
              let array = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return array
    }

    var createdDate: Date? {
        ISO8601DateFormatter().date(from: createdAt)
    }

    var isLowConfidence: Bool {
        guard let score = confidenceScore else { return false }
        return score < 0.3
    }

    var hasAudio: Bool {
        guard let path = audioFilePath else { return false }
        return FileManager.default.fileExists(atPath: path)
    }

    var audioURL: URL? {
        guard let path = audioFilePath else { return nil }
        return URL(fileURLWithPath: path)
    }

    var formattedAudioDuration: String {
        guard let seconds = audioDurationSeconds else { return "—" }
        let minutes = seconds / 60
        let remainingSeconds = seconds % 60
        return String(format: "%d:%02d", minutes, remainingSeconds)
    }
}

extension ResearchEntry: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "research_entry"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension ResearchEntry {
    static func create(
        sourceLLM: String,
        sourceURL: String?,
        rawText: String,
        sessionId: String?,
        wordCount: Int?
    ) -> ResearchEntry {
        ResearchEntry(
            id: nil,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            sourceLLM: sourceLLM,
            sourceURL: sourceURL,
            category: Category.research.rawValue,
            rawText: rawText,
            summary: nil,
            tickersMentioned: nil,
            thesisDirection: nil,
            confidenceScore: nil,
            isProcessed: 0,
            sessionId: sessionId,
            wordCount: wordCount,
            parentEntryId: nil,
            audioFilePath: nil,
            audioDurationSeconds: nil
        )
    }
}
