//
//  AppSettings.swift
//  MarketMind
//
//  App settings key-value store
//

import Foundation
import GRDB

struct AppSetting: Codable, Sendable {
    var key: String
    var value: String

    enum Key: String, CaseIterable {
        case morningBriefTime = "morning_brief_time"
        case isOnboardingComplete = "is_onboarding_complete"
        case voiceReferencePath = "voice_reference_path"
        case lastPriceFetchDate = "last_price_fetch_date"
        case lastQueueRegenerateDate = "last_queue_regenerate_date"
        case clipboardMonitoringEnabled = "clipboard_monitoring_enabled"
        case ttsEnabled = "tts_enabled"
        case notificationsEnabled = "notifications_enabled"

        var defaultValue: String {
            switch self {
            case .morningBriefTime: return "06:00"
            case .isOnboardingComplete: return "false"
            case .voiceReferencePath: return "~/MarketMind/voice_reference.wav"
            case .lastPriceFetchDate: return ""
            case .lastQueueRegenerateDate: return ""
            case .clipboardMonitoringEnabled: return "true"
            case .ttsEnabled: return "true"
            case .notificationsEnabled: return "true"
            }
        }
    }
}

extension AppSetting: FetchableRecord, PersistableRecord {
    static let databaseTableName = "app_settings"
}

// Convenience wrapper for type-safe settings access
struct AppSettingsManager: Sendable {
    let db: DatabaseManager

    func getString(_ key: AppSetting.Key) async throws -> String {
        try await db.getSetting(key: key.rawValue) ?? key.defaultValue
    }

    func getBool(_ key: AppSetting.Key) async throws -> Bool {
        let value = try await getString(key)
        return value.lowercased() == "true"
    }

    func getInt(_ key: AppSetting.Key) async throws -> Int? {
        let value = try await getString(key)
        return Int(value)
    }

    func getDate(_ key: AppSetting.Key) async throws -> Date? {
        let value = try await getString(key)
        return ISO8601DateFormatter().date(from: value)
    }

    func set(_ key: AppSetting.Key, value: String) async throws {
        try await db.setSetting(key: key.rawValue, value: value)
    }

    func set(_ key: AppSetting.Key, value: Bool) async throws {
        try await set(key, value: value ? "true" : "false")
    }

    func set(_ key: AppSetting.Key, value: Int) async throws {
        try await set(key, value: String(value))
    }

    func set(_ key: AppSetting.Key, value: Date) async throws {
        try await set(key, value: ISO8601DateFormatter().string(from: value))
    }
}
