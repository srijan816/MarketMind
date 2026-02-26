//
//  Holding.swift
//  MarketMind
//
//  Portfolio holdings
//

import Foundation
import GRDB

struct Holding: Codable, Identifiable, Sendable {
    var id: Int64?
    var ticker: String
    var shares: Double
    var costBasisPerShare: Double
    var acquisitionDate: String?
    var accountType: String
    var targetAllocationPct: Double?
    var currentAllocationPct: Double?
    var notes: String?
    var updatedAt: String

    enum AccountType: String, CaseIterable {
        case taxable
        case ira
        case roth
        case fourOhOneK = "401k"
    }

    var totalCostBasis: Double {
        shares * costBasisPerShare
    }

    func currentValue(at price: Double) -> Double {
        shares * price
    }

    func gainLoss(at price: Double) -> Double {
        currentValue(at: price) - totalCostBasis
    }

    func gainLossPercent(at price: Double) -> Double {
        guard totalCostBasis > 0 else { return 0 }
        return (gainLoss(at: price) / totalCostBasis) * 100
    }

    var acquisitionDateFormatted: Date? {
        guard let date = acquisitionDate else { return nil }
        return ISO8601DateFormatter().date(from: date)
    }
}

extension Holding: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "holding"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension Holding {
    static func create(
        ticker: String,
        shares: Double,
        costBasisPerShare: Double,
        accountType: AccountType = .taxable,
        acquisitionDate: Date? = nil,
        targetAllocationPct: Double? = nil,
        notes: String? = nil
    ) -> Holding {
        let now = ISO8601DateFormatter().string(from: Date())
        var acqDate: String? = nil
        if let date = acquisitionDate {
            acqDate = ISO8601DateFormatter().string(from: date)
        }
        return Holding(
            id: nil,
            ticker: ticker.uppercased(),
            shares: shares,
            costBasisPerShare: costBasisPerShare,
            acquisitionDate: acqDate,
            accountType: accountType.rawValue,
            targetAllocationPct: targetAllocationPct,
            currentAllocationPct: nil,
            notes: notes,
            updatedAt: now
        )
    }
}
