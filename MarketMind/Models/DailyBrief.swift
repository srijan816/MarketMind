//
//  DailyBrief.swift
//  MarketMind
//
//  Daily briefs: generated audio + markdown
//

import Foundation
import GRDB

struct DailyBrief: Codable, Identifiable, Sendable {
    var id: Int64?
    var createdAt: String
    var briefType: String
    var markdownContent: String
    var audioFilePath: String?
    var durationSeconds: Int?
    var tickersCovered: String?
    var portfolioSnapshot: String?
    var isListened: Int

    enum BriefType: String, CaseIterable {
        case morning
        case weekly
        case decisionFramework = "decision_framework"
        case lifeEvent = "life_event"
    }

    var briefTypeEnum: BriefType? {
        BriefType(rawValue: briefType)
    }

    var tickersCoveredArray: [String] {
        guard let json = tickersCovered,
              let data = json.data(using: .utf8),
              let array = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return array
    }

    var createdDate: Date? {
        ISO8601DateFormatter().date(from: createdAt)
    }

    var hasBeenListened: Bool {
        isListened == 1
    }

    var hasAudio: Bool {
        audioFileExists
    }

    var audioFileExists: Bool {
        guard let path = audioFilePath else { return false }
        return FileManager.default.fileExists(atPath: path)
    }

    var formattedDuration: String {
        guard let seconds = durationSeconds else { return "—" }
        let minutes = seconds / 60
        let remainingSeconds = seconds % 60
        return String(format: "%d:%02d", minutes, remainingSeconds)
    }

    var audioURL: URL? {
        guard let path = audioFilePath else { return nil }
        return URL(fileURLWithPath: path)
    }
}

extension DailyBrief: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "daily_brief"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension DailyBrief {
    static func create(
        briefType: BriefType,
        markdownContent: String,
        audioFilePath: String? = nil,
        durationSeconds: Int? = nil,
        tickersCovered: [String]? = nil,
        portfolioSnapshot: String? = nil
    ) -> DailyBrief {
        var tickersJson: String? = nil
        if let tickers = tickersCovered, !tickers.isEmpty {
            if let data = try? JSONEncoder().encode(tickers) {
                tickersJson = String(data: data, encoding: .utf8)
            }
        }
        return DailyBrief(
            id: nil,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            briefType: briefType.rawValue,
            markdownContent: markdownContent,
            audioFilePath: audioFilePath,
            durationSeconds: durationSeconds,
            tickersCovered: tickersJson,
            portfolioSnapshot: portfolioSnapshot,
            isListened: 0
        )
    }
}
