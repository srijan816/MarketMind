//
//  UniversalCaptureService.swift
//  MarketMind
//
//  Captures selected text/image globally via Cmd+C simulation
//

import AppKit
import Foundation

@MainActor
final class UniversalCaptureService {

    struct CapturePayload: Sendable {
        let content: String
        let sourceURL: String?
        let tags: [String]
        let contentType: String
        let filePath: String?
    }

    private let pasteboard = NSPasteboard.general

    func captureCurrentSelection() async -> CapturePayload? {
        let frontApp = NSWorkspace.shared.frontmostApplication?.localizedName ?? "Unknown App"
        let previousChangeCount = pasteboard.changeCount
        let existingText = pasteboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let existingImageData = pasteboard.data(forType: .tiff)

        simulateCommandC()

        // Allow front app to place copied data on pasteboard.
        try? await Task.sleep(for: .milliseconds(180))

        let hasChanged = pasteboard.changeCount != previousChangeCount
        let textAfterCopy = pasteboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let imageAfterCopy = pasteboard.data(forType: .tiff)

        if let text = textAfterCopy, !text.isEmpty {
            return CapturePayload(
                content: text,
                sourceURL: extractURLIfAny(from: text),
                tags: [frontApp.lowercased().replacingOccurrences(of: " ", with: "_"), "selection"],
                contentType: "text",
                filePath: nil
            )
        }

        if let imageData = imageAfterCopy,
           let image = NSImage(data: imageData) {
            let imagePath = saveImageCapture(image)
            return CapturePayload(
                content: "Image capture from \(frontApp)",
                sourceURL: nil,
                tags: [frontApp.lowercased().replacingOccurrences(of: " ", with: "_"), "image", "selection"],
                contentType: "image",
                filePath: imagePath
            )
        }

        // Fallback: if the copy simulation did not modify pasteboard, still capture existing clipboard.
        if !hasChanged {
            if let fallbackText = existingText, !fallbackText.isEmpty {
                return CapturePayload(
                    content: fallbackText,
                    sourceURL: extractURLIfAny(from: fallbackText),
                    tags: [frontApp.lowercased().replacingOccurrences(of: " ", with: "_"), "clipboard_fallback"],
                    contentType: "text",
                    filePath: nil
                )
            }

            if let fallbackImage = existingImageData,
               let image = NSImage(data: fallbackImage) {
                let imagePath = saveImageCapture(image)
                return CapturePayload(
                    content: "Image capture from existing clipboard (\(frontApp))",
                    sourceURL: nil,
                    tags: [frontApp.lowercased().replacingOccurrences(of: " ", with: "_"), "image", "clipboard_fallback"],
                    contentType: "image",
                    filePath: imagePath
                )
            }
        }

        return nil
    }

    func payloadFromDroppedFile(url: URL) -> CapturePayload? {
        let ext = url.pathExtension.lowercased()
        let filename = url.lastPathComponent
        let tags = ["dropzone", ext.isEmpty ? "file" : ext]

        if ["txt", "md", "markdown", "csv", "json", "log"].contains(ext),
           let text = try? String(contentsOf: url, encoding: .utf8),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return CapturePayload(
                content: text,
                sourceURL: nil,
                tags: tags + ["text"],
                contentType: "text_file",
                filePath: url.path
            )
        }

        if ["pdf"].contains(ext) {
            return CapturePayload(
                content: "Dropped PDF: \(filename)",
                sourceURL: nil,
                tags: tags + ["pdf"],
                contentType: "pdf",
                filePath: url.path
            )
        }

        if ["png", "jpg", "jpeg", "webp", "heic", "gif", "tiff"].contains(ext) {
            return CapturePayload(
                content: "Dropped image: \(filename)",
                sourceURL: nil,
                tags: tags + ["image"],
                contentType: "image",
                filePath: url.path
            )
        }

        return CapturePayload(
            content: "Dropped file: \(filename)",
            sourceURL: nil,
            tags: tags,
            contentType: "file",
            filePath: url.path
        )
    }

    private func simulateCommandC() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }
        let keyC: CGKeyCode = 8 // c
        let flags: CGEventFlags = .maskCommand

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyC, keyDown: true)
        keyDown?.flags = flags
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyC, keyDown: false)
        keyUp?.flags = flags

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private func extractURLIfAny(from text: String) -> String? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector?.matches(in: text, options: [], range: range)
            .compactMap { $0.url?.absoluteString }
            .first
    }

    private func saveImageCapture(_ image: NSImage) -> String? {
        guard let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let pngData = bitmap.representation(using: .png, properties: [:]) else {
            return nil
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let folder = appSupport?
            .appendingPathComponent("MarketMind", isDirectory: true)
            .appendingPathComponent("captures", isDirectory: true)
            .appendingPathComponent("images", isDirectory: true)

        guard let folder else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let filename = "capture_\(Date().fileDateTimeMillisString).png"
        let destination = folder.appendingPathComponent(filename)
        do {
            try pngData.write(to: destination)
            return destination.path
        } catch {
            return nil
        }
    }
}
