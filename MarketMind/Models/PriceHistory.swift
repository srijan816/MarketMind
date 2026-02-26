//
//  PriceHistory.swift
//  MarketMind
//
//  Price history: daily closes fetched from Yahoo Finance
//

import Foundation
import GRDB

struct PriceHistory: Codable, Identifiable, Sendable {
    var id: Int64?
    var ticker: String
    var date: String
    var closePrice: Double
    var volume: Int?
    var changePct: Double?

    var dateFormatted: Date? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: date)
    }

    var formattedPrice: String {
        String(format: "$%.2f", closePrice)
    }

    var formattedChange: String {
        guard let pct = changePct else { return "—" }
        let sign = pct >= 0 ? "+" : ""
        return "\(sign)\(String(format: "%.2f", pct))%"
    }

    var isPositiveChange: Bool {
        (changePct ?? 0) >= 0
    }
}

extension PriceHistory: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "price_history"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension PriceHistory {
    static func create(
        ticker: String,
        date: String,
        closePrice: Double,
        volume: Int? = nil,
        changePct: Double? = nil
    ) -> PriceHistory {
        PriceHistory(
            id: nil,
            ticker: ticker.uppercased(),
            date: date,
            closePrice: closePrice,
            volume: volume,
            changePct: changePct
        )
    }
}
