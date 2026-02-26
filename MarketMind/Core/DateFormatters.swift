//
//  DateFormatters.swift
//  MarketMind
//
//  Shared date formatters
//

import Foundation

extension DateFormatter {
    static var fileDate: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    static var fileDateTime: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmmss"
        return formatter
    }

    static var fileDateTimeMillis: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HHmmss_SSS"
        return formatter
    }

    static var displayDate: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }

    static var displayDateTime: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }

    static var displayTime: DateFormatter {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }

    static var relativeDate: RelativeDateTimeFormatter {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }
}

extension ISO8601DateFormatter {
    static var shared: ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}

extension Date {
    var iso8601String: String {
        ISO8601DateFormatter().string(from: self)
    }

    var fileDateString: String {
        DateFormatter.fileDate.string(from: self)
    }

    var fileDateTimeString: String {
        DateFormatter.fileDateTime.string(from: self)
    }

    var fileDateTimeMillisString: String {
        DateFormatter.fileDateTimeMillis.string(from: self)
    }

    var displayDateString: String {
        DateFormatter.displayDate.string(from: self)
    }

    var displayDateTimeString: String {
        DateFormatter.displayDateTime.string(from: self)
    }

    var relativeString: String {
        DateFormatter.relativeDate.localizedString(for: self, relativeTo: Date())
    }

    static func fromISO8601(_ string: String) -> Date? {
        ISO8601DateFormatter().date(from: string)
    }
}

extension String {
    var markdownToPlainText: String {
        if #available(macOS 13.0, *) {
            if let attributed = try? AttributedString(markdown: self) {
                let rendered = String(attributed.characters)
                    .replacingOccurrences(of: "\r\n", with: "\n")
                return rendered.condensedForDisplay
            }
        }

        // Lightweight fallback when markdown parsing is unavailable.
        let noCodeBlocks = replacingOccurrences(
            of: "```[\\s\\S]*?```",
            with: " ",
            options: .regularExpression
        )
        let noInlineCode = noCodeBlocks.replacingOccurrences(of: "`", with: "")
        let noHeaders = noInlineCode.replacingOccurrences(of: "^#{1,6}\\s*", with: "", options: .regularExpression)
        let noBullets = noHeaders.replacingOccurrences(of: "^\\s*[-*+]\\s+", with: "", options: .regularExpression)
        let noLinks = noBullets.replacingOccurrences(of: "\\[([^\\]]+)\\]\\(([^\\)]+)\\)", with: "$1", options: .regularExpression)
        return noLinks.condensedForDisplay
    }

    var ttsPreparedText: String {
        guard !trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "" }

        var value = markdownToPlainText

        // Remove links and markdown leftovers that degrade spoken output.
        value = value.replacingOccurrences(of: "(https?://|www\\.)\\S+", with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: "(?m)^\\s*\\d+[\\.)]\\s+", with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: "(?m)^\\s*[-*+]\\s+", with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: "(?m)^\\s*>\\s*", with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: "(?m)^\\s*#{1,6}\\s*", with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: "\\|", with: " ")
        value = value.replacingOccurrences(of: ":", with: ",")

        // Convert line breaks to sentence pauses when punctuation is missing.
        value = value.replacingOccurrences(of: "(?<![.!?])\\n", with: ". ", options: .regularExpression)
        value = value.replacingOccurrences(of: "\\n+", with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        value = value.replacingOccurrences(of: "\\.{2,}", with: ".", options: .regularExpression)
        value = value.replacingOccurrences(of: ",{2,}", with: ",", options: .regularExpression)
        value = value.replacingOccurrences(of: "\\s*([,.;!?])\\s*", with: "$1 ", options: .regularExpression)

        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var condensedForDisplay: String {
        replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
