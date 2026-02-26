//
//  UserProfile.swift
//  MarketMind
//
//  User profile: investment goals, risk tolerance, etc.
//

import Foundation
import GRDB

struct UserProfile: Codable, Identifiable, Sendable {
    var id: Int64?
    var riskTolerance: String
    var investmentHorizon: String
    var goals: String?
    var constraints: String?
    var taxSituation: String?
    var annualContributionBudget: Double?
    var updatedAt: String

    enum RiskTolerance: String, CaseIterable {
        case conservative
        case moderate
        case aggressive

        var description: String {
            switch self {
            case .conservative: return "Conservative - Prioritize capital preservation"
            case .moderate: return "Moderate - Balance growth and stability"
            case .aggressive: return "Aggressive - Maximize growth potential"
            }
        }
    }

    enum InvestmentHorizon: String, CaseIterable {
        case shortTerm = "short_term"
        case mediumTerm = "medium_term"
        case longTerm = "long_term"

        var description: String {
            switch self {
            case .shortTerm: return "Short-term (< 3 years)"
            case .mediumTerm: return "Medium-term (3-10 years)"
            case .longTerm: return "Long-term (10+ years)"
            }
        }
    }

    var riskToleranceEnum: RiskTolerance? {
        RiskTolerance(rawValue: riskTolerance)
    }

    var investmentHorizonEnum: InvestmentHorizon? {
        InvestmentHorizon(rawValue: investmentHorizon)
    }

    var updatedDate: Date? {
        ISO8601DateFormatter().date(from: updatedAt)
    }
}

extension UserProfile: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "user_profile"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension UserProfile {
    static func createDefault() -> UserProfile {
        UserProfile(
            id: 1,
            riskTolerance: RiskTolerance.moderate.rawValue,
            investmentHorizon: InvestmentHorizon.longTerm.rawValue,
            goals: nil,
            constraints: nil,
            taxSituation: nil,
            annualContributionBudget: nil,
            updatedAt: ISO8601DateFormatter().string(from: Date())
        )
    }
}
