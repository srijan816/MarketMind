//
//  DatabaseManager.swift
//  MarketMind
//
//  Core database management with GRDB
//

import Foundation
import GRDB

actor DatabaseManager {

    private let dbPool: DatabasePool

    static let shared = DatabaseManager()

    private init() {
        do {
            let fileManager = FileManager.default
            let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dbFolder = appSupport.appendingPathComponent("MarketMind", isDirectory: true)

            if !fileManager.fileExists(atPath: dbFolder.path) {
                try fileManager.createDirectory(at: dbFolder, withIntermediateDirectories: true)
            }

            let dbPath = dbFolder.appendingPathComponent("marketmind.sqlite")

            var config = Configuration()
            #if DEBUG
            if ProcessInfo.processInfo.environment["MARKETMIND_SQL_TRACE"] == "1" {
                config.prepareDatabase { db in
                    db.trace { print("SQL: \($0)") }
                }
            }
            #endif

            dbPool = try DatabasePool(path: dbPath.path, configuration: config)

            try dbPool.write { db in
                try Self.createTables(db)
            }
        } catch {
            fatalError("Database initialization failed: \(error)")
        }
    }

    // MARK: - Schema Creation

    private static func createTables(_ db: Database) throws {
        // Research entries table
        try db.create(table: "research_entry", ifNotExists: true) { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S','now','localtime'))")
            t.column("sourceLLM", .text).notNull()
            t.column("sourceURL", .text)
            t.column("category", .text).notNull().defaults(to: "research")
            t.column("rawText", .text).notNull()
            t.column("summary", .text)
            t.column("tickersMentioned", .text)
            t.column("thesisDirection", .text)
            t.column("confidenceScore", .double)
            t.column("isProcessed", .integer).notNull().defaults(to: 0)
            t.column("sessionId", .text)
            t.column("wordCount", .integer)
            t.column("parentEntryId", .integer).references("research_entry", onDelete: .setNull)
            t.column("audioFilePath", .text)
            t.column("audioDurationSeconds", .integer)
        }

        // Universal captures table
        try db.create(table: "capture", ifNotExists: true) { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("content", .text).notNull()
            t.column("sourceURL", .text)
            t.column("timestamp", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S','now','localtime'))")
            t.column("tags", .text)
            t.column("topic", .text)
            t.column("metadataJSON", .text)
            t.column("contentType", .text).notNull().defaults(to: "text")
            t.column("filePath", .text)
            t.column("embedding", .text)
            t.column("audioFilePath", .text)
            t.column("audioDurationSeconds", .integer)
        }

        // Thesis table
        try db.create(table: "thesis", ifNotExists: true) { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S','now','localtime'))")
            t.column("updatedAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S','now','localtime'))")
            t.column("ticker", .text).notNull()
            t.column("direction", .text).notNull()
            t.column("title", .text).notNull()
            t.column("fullRationale", .text).notNull()
            t.column("confidence", .double).notNull().defaults(to: 0.5)
            t.column("status", .text).notNull().defaults(to: "active")
            t.column("invalidationReason", .text)
            t.column("targetPrice", .double)
            t.column("timeHorizon", .text)
            t.column("sourceEntryIds", .text)
            t.column("lastReviewedAt", .text)
            t.column("contradictionCount", .integer).notNull().defaults(to: 0)
        }

        // Holdings table
        try db.create(table: "holding", ifNotExists: true) { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("ticker", .text).notNull().unique()
            t.column("shares", .double).notNull()
            t.column("costBasisPerShare", .double).notNull()
            t.column("acquisitionDate", .text)
            t.column("accountType", .text).defaults(to: "taxable")
            t.column("targetAllocationPct", .double)
            t.column("currentAllocationPct", .double)
            t.column("notes", .text)
            t.column("updatedAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S','now','localtime'))")
        }

        // Price history table
        try db.create(table: "price_history", ifNotExists: true) { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("ticker", .text).notNull()
            t.column("date", .text).notNull()
            t.column("closePrice", .double).notNull()
            t.column("volume", .integer)
            t.column("changePct", .double)
            t.uniqueKey(["ticker", "date"])
        }

        // Decision journal table
        try db.create(table: "decision", ifNotExists: true) { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S','now','localtime'))")
            t.column("ticker", .text).notNull()
            t.column("action", .text).notNull()
            t.column("amount", .double)
            t.column("priceAtDecision", .double)
            t.column("reasoning", .text).notNull()
            t.column("confidence", .double).notNull().defaults(to: 0.5)
            t.column("relatedThesisIds", .text)
            t.column("portfolioSnapshot", .text)
            t.column("verificationConfirmed", .integer).notNull().defaults(to: 0)
            t.column("review30dPrice", .double)
            t.column("review30dNotes", .text)
            t.column("review30dDate", .text)
            t.column("review60dPrice", .double)
            t.column("review60dNotes", .text)
            t.column("review60dDate", .text)
            t.column("review90dPrice", .double)
            t.column("review90dNotes", .text)
            t.column("review90dDate", .text)
        }

        // Daily briefs table
        try db.create(table: "daily_brief", ifNotExists: true) { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S','now','localtime'))")
            t.column("briefType", .text).notNull().defaults(to: "morning")
            t.column("markdownContent", .text).notNull()
            t.column("audioFilePath", .text)
            t.column("durationSeconds", .integer)
            t.column("tickersCovered", .text)
            t.column("portfolioSnapshot", .text)
            t.column("isListened", .integer).notNull().defaults(to: 0)
        }

        // User profile table (singleton)
        try db.create(table: "user_profile", ifNotExists: true) { t in
            t.column("id", .integer).primaryKey().check { $0 == 1 }
            t.column("riskTolerance", .text).notNull().defaults(to: "moderate")
            t.column("investmentHorizon", .text).notNull().defaults(to: "long_term")
            t.column("goals", .text)
            t.column("constraints", .text)
            t.column("taxSituation", .text)
            t.column("annualContributionBudget", .double)
            t.column("updatedAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S','now','localtime'))")
        }

        // Research queue table
        try db.create(table: "research_queue", ifNotExists: true) { t in
            t.autoIncrementedPrimaryKey("id")
            t.column("createdAt", .text).notNull().defaults(sql: "(strftime('%Y-%m-%dT%H:%M:%S','now','localtime'))")
            t.column("category", .text).notNull()
            t.column("promptTemplate", .text).notNull()
            t.column("contextSnapshot", .text)
            t.column("priority", .integer).notNull().defaults(to: 5)
            t.column("status", .text).notNull().defaults(to: "pending")
            t.column("completedAt", .text)
            t.column("relatedTicker", .text)
            t.column("relatedThesisId", .integer).references("thesis", onDelete: .setNull)
        }

        // App settings table
        try db.create(table: "app_settings", ifNotExists: true) { t in
            t.column("key", .text).primaryKey()
            t.column("value", .text).notNull()
        }

        // Lightweight schema migration for older databases.
        try ensureColumnExists(db, table: "research_entry", column: "audioFilePath", definition: "TEXT")
        try ensureColumnExists(db, table: "research_entry", column: "audioDurationSeconds", definition: "INTEGER")
        try ensureColumnExists(db, table: "capture", column: "topic", definition: "TEXT")
        try ensureColumnExists(db, table: "capture", column: "metadataJSON", definition: "TEXT")
        try ensureColumnExists(db, table: "capture", column: "audioFilePath", definition: "TEXT")
        try ensureColumnExists(db, table: "capture", column: "audioDurationSeconds", definition: "INTEGER")

        // FTS5 virtual tables for full-text search
        try db.execute(sql: """
            CREATE VIRTUAL TABLE IF NOT EXISTS research_entry_fts USING fts5(
                rawText,
                summary,
                content='research_entry',
                content_rowid='id'
            )
        """)

        try db.execute(sql: """
            CREATE VIRTUAL TABLE IF NOT EXISTS thesis_fts USING fts5(
                title,
                fullRationale,
                content='thesis',
                content_rowid='id'
            )
        """)

        // Triggers for FTS sync - Research Entry
        try db.execute(sql: """
            CREATE TRIGGER IF NOT EXISTS research_entry_ai AFTER INSERT ON research_entry BEGIN
                INSERT INTO research_entry_fts(rowid, rawText, summary)
                VALUES (new.id, new.rawText, new.summary);
            END
        """)

        try db.execute(sql: """
            CREATE TRIGGER IF NOT EXISTS research_entry_au AFTER UPDATE ON research_entry BEGIN
                INSERT INTO research_entry_fts(research_entry_fts, rowid, rawText, summary)
                VALUES ('delete', old.id, old.rawText, old.summary);
                INSERT INTO research_entry_fts(rowid, rawText, summary)
                VALUES (new.id, new.rawText, new.summary);
            END
        """)

        try db.execute(sql: """
            CREATE TRIGGER IF NOT EXISTS research_entry_ad AFTER DELETE ON research_entry BEGIN
                INSERT INTO research_entry_fts(research_entry_fts, rowid, rawText, summary)
                VALUES ('delete', old.id, old.rawText, old.summary);
            END
        """)

        // Triggers for FTS sync - Thesis
        try db.execute(sql: """
            CREATE TRIGGER IF NOT EXISTS thesis_ai AFTER INSERT ON thesis BEGIN
                INSERT INTO thesis_fts(rowid, title, fullRationale)
                VALUES (new.id, new.title, new.fullRationale);
            END
        """)

        try db.execute(sql: """
            CREATE TRIGGER IF NOT EXISTS thesis_au AFTER UPDATE ON thesis BEGIN
                INSERT INTO thesis_fts(thesis_fts, rowid, title, fullRationale)
                VALUES ('delete', old.id, old.title, old.fullRationale);
                INSERT INTO thesis_fts(rowid, title, fullRationale)
                VALUES (new.id, new.title, new.fullRationale);
            END
        """)

        try db.execute(sql: """
            CREATE TRIGGER IF NOT EXISTS thesis_ad AFTER DELETE ON thesis BEGIN
                INSERT INTO thesis_fts(thesis_fts, rowid, title, fullRationale)
                VALUES ('delete', old.id, old.title, old.fullRationale);
            END
        """)

        // Create indexes for common queries
        try db.create(index: "idx_research_entry_source", on: "research_entry", columns: ["sourceLLM"], ifNotExists: true)
        try db.create(index: "idx_research_entry_processed", on: "research_entry", columns: ["isProcessed"], ifNotExists: true)
        try db.create(index: "idx_research_entry_session", on: "research_entry", columns: ["sessionId"], ifNotExists: true)
        try db.create(index: "idx_thesis_ticker", on: "thesis", columns: ["ticker"], ifNotExists: true)
        try db.create(index: "idx_thesis_status", on: "thesis", columns: ["status"], ifNotExists: true)
        try db.create(index: "idx_price_history_ticker", on: "price_history", columns: ["ticker"], ifNotExists: true)
        try db.create(index: "idx_decision_ticker", on: "decision", columns: ["ticker"], ifNotExists: true)
        try db.create(index: "idx_research_queue_status", on: "research_queue", columns: ["status"], ifNotExists: true)
        try db.create(index: "idx_capture_timestamp", on: "capture", columns: ["timestamp"], ifNotExists: true)
    }

    private static func ensureColumnExists(
        _ db: Database,
        table: String,
        column: String,
        definition: String
    ) throws {
        let rows = try Row.fetchAll(db, sql: "PRAGMA table_info(\(table))")
        let hasColumn = rows.contains { ($0["name"] as String?) == column }
        if !hasColumn {
            try db.execute(sql: "ALTER TABLE \(table) ADD COLUMN \(column) \(definition)")
        }
    }

    // MARK: - Research Entry Operations

    func insertResearchEntry(_ entry: inout ResearchEntry) throws -> Int64 {
        try dbPool.write { db in
            try entry.insert(db)
            return entry.id!
        }
    }

    func fetchResearchEntry(id: Int64) throws -> ResearchEntry? {
        try dbPool.read { db in
            try ResearchEntry.fetchOne(db, key: id)
        }
    }

    func fetchRecentResearch(limit: Int = 10) throws -> [ResearchEntry] {
        try dbPool.read { db in
            try ResearchEntry
                .order(Column("createdAt").desc)
                .limit(limit)
                .fetchAll(db)
        }
    }

    func fetchAllResearchEntries() throws -> [ResearchEntry] {
        try dbPool.read { db in
            try ResearchEntry
                .order(Column("createdAt").desc)
                .fetchAll(db)
        }
    }

    func fetchClipboardEntries(limit: Int = 300) throws -> [ResearchEntry] {
        try dbPool.read { db in
            try ResearchEntry
                .order(Column("createdAt").desc)
                .limit(limit)
                .fetchAll(db)
        }
    }

    func fetchUnprocessedEntries(limit: Int = 10) throws -> [ResearchEntry] {
        try dbPool.read { db in
            try ResearchEntry
                .filter(Column("isProcessed") == 0)
                .order(Column("createdAt").asc)
                .limit(limit)
                .fetchAll(db)
        }
    }

    func fetchResearchSince(date: String) throws -> [ResearchEntry] {
        try dbPool.read { db in
            try ResearchEntry
                .filter(Column("createdAt") >= date)
                .order(Column("createdAt").desc)
                .fetchAll(db)
        }
    }

    func fetchMostRecentProcessedEntry() throws -> ResearchEntry? {
        try dbPool.read { db in
            try ResearchEntry
                .filter(Column("isProcessed") == 1)
                .order(Column("createdAt").desc)
                .fetchOne(db)
        }
    }

    func updateResearchEntry(
        id: Int64,
        summary: String?,
        tickersMentioned: String? = nil,
        category: String? = nil,
        thesisDirection: String? = nil,
        confidenceScore: Double? = nil,
        isProcessed: Bool
    ) throws {
        try dbPool.write { db in
            if var entry = try ResearchEntry.fetchOne(db, key: id) {
                entry.summary = summary
                if let tickers = tickersMentioned { entry.tickersMentioned = tickers }
                if let cat = category { entry.category = cat }
                if let dir = thesisDirection { entry.thesisDirection = dir }
                if let conf = confidenceScore { entry.confidenceScore = conf }
                entry.isProcessed = isProcessed ? 1 : 0
                try entry.update(db)
            }
        }
    }

    func searchResearch(query: String, limit: Int = 50) throws -> [ResearchEntry] {
        try dbPool.read { db in
            let sql = """
                SELECT research_entry.*
                FROM research_entry
                JOIN research_entry_fts ON research_entry.id = research_entry_fts.rowid
                WHERE research_entry_fts MATCH ?
                ORDER BY rank
                LIMIT ?
            """
            return try ResearchEntry.fetchAll(db, sql: sql, arguments: [query, limit])
        }
    }

    func clearAllResearchEntries() throws -> Int {
        try dbPool.write { db in
            try ResearchEntry.deleteAll(db)
        }
    }

    func updateResearchEntryAudio(
        id: Int64,
        audioFilePath: String,
        durationSeconds: Int?
    ) throws {
        try dbPool.write { db in
            try db.execute(
                sql: "UPDATE research_entry SET audioFilePath = ?, audioDurationSeconds = ? WHERE id = ?",
                arguments: [audioFilePath, durationSeconds, id]
            )
        }
    }

    // MARK: - Capture Vault Operations

    func insertCapture(_ capture: inout Capture) throws -> Int64 {
        try dbPool.write { db in
            try capture.insert(db)
            return capture.id!
        }
    }

    func fetchCapture(id: Int64) throws -> Capture? {
        try dbPool.read { db in
            try Capture.fetchOne(db, key: id)
        }
    }

    func fetchRecentCaptures(limit: Int = 200) throws -> [Capture] {
        try dbPool.read { db in
            try Capture
                .order(Column("timestamp").desc)
                .limit(limit)
                .fetchAll(db)
        }
    }

    func fetchLatestCapture() throws -> Capture? {
        try dbPool.read { db in
            try Capture
                .order(Column("timestamp").desc)
                .fetchOne(db)
        }
    }

    func searchCaptures(query: String, limit: Int = 200) throws -> [Capture] {
        try dbPool.read { db in
            let wildcard = "%\(query)%"
            return try Capture.fetchAll(
                db,
                sql: """
                    SELECT *
                    FROM capture
                    WHERE content LIKE ?
                       OR sourceURL LIKE ?
                       OR tags LIKE ?
                       OR topic LIKE ?
                    ORDER BY timestamp DESC
                    LIMIT ?
                """,
                arguments: [wildcard, wildcard, wildcard, wildcard, limit]
            )
        }
    }

    func updateCaptureEmbedding(id: Int64, embedding: [Double]) throws {
        try dbPool.write { db in
            let encoded = try JSONEncoder().encode(embedding)
            let embeddingJSON = String(data: encoded, encoding: .utf8) ?? "[]"
            try db.execute(
                sql: "UPDATE capture SET embedding = ? WHERE id = ?",
                arguments: [embeddingJSON, id]
            )
        }
    }

    func updateCaptureMetadata(
        id: Int64,
        topic: String?,
        tags: [String],
        metadataJSON: String?
    ) throws {
        try dbPool.write { db in
            let cleanTags = Array(Set(tags.map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty })).sorted()
            let encodedTags = (try? JSONEncoder().encode(cleanTags)).flatMap { String(data: $0, encoding: .utf8) }
            try db.execute(
                sql: "UPDATE capture SET topic = ?, tags = ?, metadataJSON = ? WHERE id = ?",
                arguments: [topic, encodedTags, metadataJSON, id]
            )
        }
    }

    func updateCaptureAudio(
        id: Int64,
        audioFilePath: String,
        durationSeconds: Int?
    ) throws {
        try dbPool.write { db in
            try db.execute(
                sql: "UPDATE capture SET audioFilePath = ?, audioDurationSeconds = ? WHERE id = ?",
                arguments: [audioFilePath, durationSeconds, id]
            )
        }
    }

    func fetchCapturesWithEmbeddings(limit: Int = 1000) throws -> [Capture] {
        try dbPool.read { db in
            try Capture
                .filter(Column("embedding") != nil)
                .order(Column("timestamp").desc)
                .limit(limit)
                .fetchAll(db)
        }
    }

    func clearAllCaptures() throws -> Int {
        try dbPool.write { db in
            try Capture.deleteAll(db)
        }
    }

    // MARK: - Thesis Operations

    func insertThesis(_ thesis: inout Thesis) throws -> Int64 {
        try dbPool.write { db in
            try thesis.insert(db)
            return thesis.id!
        }
    }

    func fetchActiveTheses(forTicker ticker: String? = nil) throws -> [Thesis] {
        try dbPool.read { db in
            var request = Thesis.filter(Column("status") == "active")
            if let t = ticker {
                request = request.filter(Column("ticker") == t.uppercased())
            }
            return try request.order(Column("createdAt").desc).fetchAll(db)
        }
    }

    func fetchAllTheses() throws -> [Thesis] {
        try dbPool.read { db in
            try Thesis.order(Column("createdAt").desc).fetchAll(db)
        }
    }

    func fetchOldestUnreviewedTheses(limit: Int) throws -> [Thesis] {
        try dbPool.read { db in
            let sql = """
                SELECT *
                FROM thesis
                WHERE status = 'active'
                ORDER BY lastReviewedAt IS NOT NULL, lastReviewedAt ASC
                LIMIT ?
            """
            return try Thesis.fetchAll(db, sql: sql, arguments: [limit])
        }
    }

    func incrementContradiction(thesisId: Int64) throws {
        try dbPool.write { db in
            try db.execute(
                sql: "UPDATE thesis SET contradictionCount = contradictionCount + 1, updatedAt = ? WHERE id = ?",
                arguments: [ISO8601DateFormatter().string(from: Date()), thesisId]
            )
        }
    }

    func addSourceToThesis(thesisId: Int64, entryId: Int64) throws {
        try dbPool.write { db in
            if var thesis = try Thesis.fetchOne(db, key: thesisId) {
                var ids = thesis.sourceEntryIdsArray
                ids.append(entryId)
                if let data = try? JSONEncoder().encode(ids) {
                    thesis.sourceEntryIds = String(data: data, encoding: .utf8)
                }
                thesis.updatedAt = ISO8601DateFormatter().string(from: Date())
                try thesis.update(db)
            }
        }
    }

    func updateThesisStatus(thesisId: Int64, status: Thesis.Status, invalidationReason: String? = nil) throws {
        try dbPool.write { db in
            if var thesis = try Thesis.fetchOne(db, key: thesisId) {
                thesis.status = status.rawValue
                thesis.invalidationReason = invalidationReason
                thesis.updatedAt = ISO8601DateFormatter().string(from: Date())
                try thesis.update(db)
            }
        }
    }

    // MARK: - Holding Operations

    func insertHolding(_ holding: inout Holding) throws -> Int64 {
        try dbPool.write { db in
            try holding.insert(db)
            return holding.id!
        }
    }

    func fetchAllHoldings() throws -> [Holding] {
        try dbPool.read { db in
            try Holding.order(Column("ticker").asc).fetchAll(db)
        }
    }

    func fetchHolding(ticker: String) throws -> Holding? {
        try dbPool.read { db in
            try Holding.filter(Column("ticker") == ticker.uppercased()).fetchOne(db)
        }
    }

    func updateHolding(_ holding: Holding) throws {
        try dbPool.write { db in
            var updated = holding
            updated.updatedAt = ISO8601DateFormatter().string(from: Date())
            try updated.update(db)
        }
    }

    func deleteHolding(ticker: String) throws {
        try dbPool.write { db in
            _ = try Holding.filter(Column("ticker") == ticker.uppercased()).deleteAll(db)
        }
    }

    // MARK: - Price History Operations

    func upsertPrice(_ price: inout PriceHistory) throws {
        try dbPool.write { db in
            try price.insert(db, onConflict: .ignore)
        }
    }

    func fetchLatestPrice(forTicker ticker: String) throws -> PriceHistory? {
        try dbPool.read { db in
            try PriceHistory
                .filter(Column("ticker") == ticker.uppercased())
                .order(Column("date").desc)
                .fetchOne(db)
        }
    }

    func fetchLatestPrices() throws -> [String: PriceHistory] {
        try dbPool.read { db in
            let sql = """
                SELECT ph.*
                FROM price_history ph
                INNER JOIN (
                    SELECT ticker, MAX(date) as maxDate
                    FROM price_history
                    GROUP BY ticker
                ) latest ON ph.ticker = latest.ticker AND ph.date = latest.maxDate
            """
            let prices = try PriceHistory.fetchAll(db, sql: sql)
            return Dictionary(uniqueKeysWithValues: prices.map { ($0.ticker, $0) })
        }
    }

    func deletePriceHistoryBefore(date: String) throws {
        try dbPool.write { db in
            _ = try PriceHistory.filter(Column("date") < date).deleteAll(db)
        }
    }

    // MARK: - Decision Operations

    func insertDecision(_ decision: inout Decision) throws -> Int64 {
        try dbPool.write { db in
            try decision.insert(db)
            return decision.id!
        }
    }

    func fetchAllDecisions() throws -> [Decision] {
        try dbPool.read { db in
            try Decision.order(Column("createdAt").desc).fetchAll(db)
        }
    }

    func fetchDecisionsSince(date: String) throws -> [Decision] {
        try dbPool.read { db in
            try Decision
                .filter(Column("createdAt") >= date)
                .order(Column("createdAt").desc)
                .fetchAll(db)
        }
    }

    func fetchDecisionsNeedingReview() throws -> [Decision] {
        try dbPool.read { db in
            let now = Date()
            let calendar = Calendar.current

            return try Decision.fetchAll(db).filter { decision in
                guard let created = decision.createdDate else { return false }
                let days = calendar.dateComponents([.day], from: created, to: now).day ?? 0
                return (days >= 30 && decision.review30dPrice == nil) ||
                       (days >= 60 && decision.review60dPrice == nil) ||
                       (days >= 90 && decision.review90dPrice == nil)
            }
        }
    }

    func updateDecisionReview(
        decisionId: Int64,
        reviewType: String,
        price: Double,
        notes: String
    ) throws {
        try dbPool.write { db in
            let now = ISO8601DateFormatter().string(from: Date())
            switch reviewType {
            case "30d":
                try db.execute(
                    sql: "UPDATE decision SET review30dPrice = ?, review30dNotes = ?, review30dDate = ? WHERE id = ?",
                    arguments: [price, notes, now, decisionId]
                )
            case "60d":
                try db.execute(
                    sql: "UPDATE decision SET review60dPrice = ?, review60dNotes = ?, review60dDate = ? WHERE id = ?",
                    arguments: [price, notes, now, decisionId]
                )
            case "90d":
                try db.execute(
                    sql: "UPDATE decision SET review90dPrice = ?, review90dNotes = ?, review90dDate = ? WHERE id = ?",
                    arguments: [price, notes, now, decisionId]
                )
            default:
                break
            }
        }
    }

    // MARK: - Daily Brief Operations

    func insertBrief(_ brief: inout DailyBrief) throws -> Int64 {
        try dbPool.write { db in
            try brief.insert(db)
            return brief.id!
        }
    }

    func fetchRecentBriefs(limit: Int = 30, type: DailyBrief.BriefType? = nil) throws -> [DailyBrief] {
        try dbPool.read { db in
            var request = DailyBrief.all()
            if let t = type {
                request = request.filter(Column("briefType") == t.rawValue)
            }
            return try request.order(Column("createdAt").desc).limit(limit).fetchAll(db)
        }
    }

    func markBriefAsListened(briefId: Int64) throws {
        try dbPool.write { db in
            try db.execute(sql: "UPDATE daily_brief SET isListened = 1 WHERE id = ?", arguments: [briefId])
        }
    }

    func updateBriefAudio(
        briefId: Int64,
        audioFilePath: String,
        durationSeconds: Int?
    ) throws {
        try dbPool.write { db in
            try db.execute(
                sql: "UPDATE daily_brief SET audioFilePath = ?, durationSeconds = ? WHERE id = ?",
                arguments: [audioFilePath, durationSeconds, briefId]
            )
        }
    }

    func fetchBriefsMissingAudio(limit: Int = 200) throws -> [DailyBrief] {
        try dbPool.read { db in
            try DailyBrief
                .filter(Column("audioFilePath") == nil)
                .order(Column("createdAt").desc)
                .limit(limit)
                .fetchAll(db)
        }
    }

    func clearAllBriefs() throws -> Int {
        try dbPool.write { db in
            try DailyBrief.deleteAll(db)
        }
    }

    // MARK: - User Profile Operations

    func fetchUserProfile() throws -> UserProfile? {
        try dbPool.read { db in
            try UserProfile.fetchOne(db, key: 1)
        }
    }

    func saveUserProfile(_ profile: UserProfile) throws {
        try dbPool.write { db in
            var updated = profile
            updated.id = 1
            updated.updatedAt = ISO8601DateFormatter().string(from: Date())
            try updated.save(db, onConflict: .replace)
        }
    }

    // MARK: - Research Queue Operations

    func insertQueueItem(
        category: String,
        promptTemplate: String,
        relatedTicker: String? = nil,
        relatedThesisId: Int64? = nil,
        priority: Int = 5
    ) throws {
        try dbPool.write { db in
            var item = ResearchQueueItem.create(
                category: ResearchQueueItem.Category(rawValue: category) ?? .hunt,
                promptTemplate: promptTemplate,
                priority: priority,
                relatedTicker: relatedTicker,
                relatedThesisId: relatedThesisId
            )
            try item.insert(db)
        }
    }

    func fetchNextQueueItem() throws -> ResearchQueueItem? {
        try dbPool.read { db in
            try ResearchQueueItem
                .filter(Column("status") == "pending")
                .order(Column("priority").asc, Column("createdAt").asc)
                .fetchOne(db)
        }
    }

    func fetchPendingQueueItems() throws -> [ResearchQueueItem] {
        try dbPool.read { db in
            try ResearchQueueItem
                .filter(Column("status") == "pending")
                .order(Column("priority").asc, Column("createdAt").asc)
                .fetchAll(db)
        }
    }

    func queueCountsByCategory() throws -> [String: Int] {
        try dbPool.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT category, COUNT(*) as count
                FROM research_queue
                WHERE status = 'pending'
                GROUP BY category
            """)
            var result: [String: Int] = [:]
            for row in rows {
                result[row["category"]] = row["count"]
            }
            return result
        }
    }

    func markQueueItemCompleted(id: Int64) throws {
        try dbPool.write { db in
            let now = ISO8601DateFormatter().string(from: Date())
            try db.execute(
                sql: "UPDATE research_queue SET status = 'completed', completedAt = ? WHERE id = ?",
                arguments: [now, id]
            )
        }
    }

    func clearCompletedQueueItems() throws {
        try dbPool.write { db in
            _ = try ResearchQueueItem.filter(Column("status") == "completed").deleteAll(db)
        }
    }

    // MARK: - App Settings Operations

    func getSetting(key: String) throws -> String? {
        try dbPool.read { db in
            try AppSetting.fetchOne(db, key: key)?.value
        }
    }

    func setSetting(key: String, value: String) throws {
        try dbPool.write { db in
            let setting = AppSetting(key: key, value: value)
            try setting.save(db, onConflict: .replace)
        }
    }

    // MARK: - Maintenance Operations

    func vacuum() throws {
        try dbPool.write { db in
            try db.execute(sql: "VACUUM")
        }
    }

    func getDatabaseSize() throws -> Int64 {
        try dbPool.read { db in
            let row = try Row.fetchOne(db, sql: "SELECT page_count * page_size as size FROM pragma_page_count(), pragma_page_size()")
            return row?["size"] ?? 0
        }
    }

    func getTableRowCounts() throws -> [String: Int] {
        try dbPool.read { db in
            var counts: [String: Int] = [:]
            let tables = ["capture", "research_entry", "thesis", "holding", "price_history", "decision", "daily_brief", "research_queue"]
            for table in tables {
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0
                counts[table] = count
            }
            return counts
        }
    }
}
