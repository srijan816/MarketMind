//
//  ClipboardMonitor.swift
//  MarketMind
//
//  Monitors system clipboard for LLM research captures
//

import AppKit
import Combine
import Foundation

@MainActor
final class ClipboardMonitor: ObservableObject {

    struct CapturedClip: Sendable {
        let text: String
        let sourceLLM: SourceDetector.LLMSource
        let sourceURL: String?
        let timestamp: Date
        let wordCount: Int
        let browserName: String?

        var sourceName: String {
            sourceLLM.displayName
        }
    }

    @Published private(set) var lastCapturedEntry: CapturedClip?
    @Published private(set) var isMonitoring: Bool = false
    @Published private(set) var captureCount: Int = 0

    private var pollTimer: Timer?
    private var lastChangeCount: Int = 0
    private var lastCaptureFingerprint: String = ""
    private var lastCaptureAt: Date = .distantPast
    private let pasteboard = NSPasteboard.general
    private let sourceDetector = SourceDetector()

    // Configuration
    private let pollInterval: TimeInterval = 0.35
    private let minimumWordCount: Int = 3
    private let maximumTextLength: Int = 50000 // 50KB limit
    private let dedupeWindowSeconds: TimeInterval = 1.5

    // Callback for when a clip is captured
    var onCapture: ((CapturedClip) -> Void)?

    init() {
        lastChangeCount = pasteboard.changeCount
    }

    /// Start monitoring the clipboard
    func startMonitoring() {
        guard !isMonitoring else { return }

        lastChangeCount = pasteboard.changeCount
        pollTimer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkClipboard()
            }
        }
        isMonitoring = true
        print("ClipboardMonitor: Started monitoring")
    }

    /// Stop monitoring the clipboard
    func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
        isMonitoring = false
        print("ClipboardMonitor: Stopped monitoring")
    }

    /// Manual capture via hotkey (for future-proofing against pasteboard privacy)
    func manualCapture() {
        guard let text = pasteboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        processCapture(text: text, isManual: true)
    }

    /// Force capture from any source (ignores LLM tab check)
    func forceCaptureFromAnySource() {
        guard let text = pasteboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        let detection = sourceDetector.detectSource()
        let wordCount = countWords(text)

        // Create a capture even without LLM source
        // We'll mark it as unknown source
        if let source = detection.sourceLLM {
            let clip = CapturedClip(
                text: String(text.prefix(maximumTextLength)),
                sourceLLM: source,
                sourceURL: detection.sourceURL,
                timestamp: Date(),
                wordCount: wordCount,
                browserName: detection.browserName
            )
            handleCapture(clip)
        }
    }

    private func checkClipboard() {
        let currentCount = pasteboard.changeCount
        guard currentCount != lastChangeCount else { return }
        lastChangeCount = currentCount

        guard let text = pasteboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        processCapture(text: text, isManual: false)
    }

    private func processCapture(text: String, isManual: Bool) {
        // Check word count
        let wordCount = countWords(text)
        guard wordCount >= minimumWordCount else { return }

        // Detect source
        let detection = sourceDetector.detectSource()

        // Only capture if from recognized LLM tab (unless manual)
        guard let llmSource = detection.sourceLLM else {
            if isManual {
                print("ClipboardMonitor: Manual capture requested but no LLM source detected")
            }
            return
        }

        // Truncate very long text
        let truncatedText = String(text.prefix(maximumTextLength))

        let clip = CapturedClip(
            text: truncatedText,
            sourceLLM: llmSource,
            sourceURL: detection.sourceURL,
            timestamp: Date(),
            wordCount: wordCount,
            browserName: detection.browserName
        )

        handleCapture(clip)
    }

    private func handleCapture(_ clip: CapturedClip) {
        let fingerprintPrefix = clip.text.prefix(240)
        let fingerprint = "\(clip.sourceLLM.rawValue)|\(clip.wordCount)|\(fingerprintPrefix)"
        if fingerprint == lastCaptureFingerprint &&
            Date().timeIntervalSince(lastCaptureAt) <= dedupeWindowSeconds {
            return
        }
        lastCaptureFingerprint = fingerprint
        lastCaptureAt = Date()

        lastCapturedEntry = clip
        captureCount += 1
        onCapture?(clip)

        print("ClipboardMonitor: Captured \(clip.wordCount) words from \(clip.sourceName)")
    }

    private func countWords(_ text: String) -> Int {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .count
    }

    /// Reset today's capture count (call at midnight)
    func resetDailyCount() {
        captureCount = 0
    }

    /// Get statistics about monitoring
    var statistics: MonitoringStats {
        MonitoringStats(
            isActive: isMonitoring,
            todaysCaptureCount: captureCount,
            lastCaptureTime: lastCapturedEntry?.timestamp,
            lastCaptureSource: lastCapturedEntry?.sourceName
        )
    }

    struct MonitoringStats {
        let isActive: Bool
        let todaysCaptureCount: Int
        let lastCaptureTime: Date?
        let lastCaptureSource: String?
    }
}

// MARK: - Clipboard Text Utilities

extension ClipboardMonitor {

    /// Copy text to clipboard
    static func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Get current clipboard text
    static func getClipboardText() -> String? {
        NSPasteboard.general.string(forType: .string)
    }

    /// Check if clipboard has text
    static func hasClipboardText() -> Bool {
        NSPasteboard.general.string(forType: .string) != nil
    }
}
