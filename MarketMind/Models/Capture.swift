//
//  Capture.swift
//  MarketMind
//
//  Universal immutable capture model
//

import Foundation
import GRDB

struct Capture: Codable, Identifiable, Sendable {
    var id: Int64?
    var content: String
    var sourceURL: String?
    var timestamp: String
    var tags: String?
    var topic: String?
    var metadataJSON: String?
    var contentType: String
    var filePath: String?
    var embedding: String?
    var audioFilePath: String?
    var audioDurationSeconds: Int?

    var timestampDate: Date? {
        ISO8601DateFormatter().date(from: timestamp)
    }

    var tagsArray: [String] {
        guard let tags,
              let data = tags.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return decoded
    }

    var embeddingVector: [Double]? {
        guard let embedding,
              let data = embedding.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([Double].self, from: data) else {
            return nil
        }
        return decoded
    }

    var previewText: String {
        content.markdownToPlainText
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

extension Capture: FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "capture"

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension Capture {
    static func create(
        content: String,
        sourceURL: String?,
        tags: [String],
        contentType: String = "text",
        filePath: String? = nil
    ) -> Capture {
        let cleanTags = Array(Set(tags.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty })).sorted()

        let encodedTags: String?
        if cleanTags.isEmpty {
            encodedTags = nil
        } else if let data = try? JSONEncoder().encode(cleanTags) {
            encodedTags = String(data: data, encoding: .utf8)
        } else {
            encodedTags = nil
        }

        return Capture(
            id: nil,
            content: content,
            sourceURL: sourceURL,
            timestamp: ISO8601DateFormatter().string(from: Date()),
            tags: encodedTags,
            topic: nil,
            metadataJSON: nil,
            contentType: contentType,
            filePath: filePath,
            embedding: nil,
            audioFilePath: nil,
            audioDurationSeconds: nil
        )
    }
}
