//
//  SourceDetector.swift
//  MarketMind
//
//  Detects which LLM source is active based on frontmost browser tab
//

import AppKit
import Foundation

final class SourceDetector: Sendable {

    enum LLMSource: String, CaseIterable, Sendable {
        case claude
        case chatgpt
        case gemini
        case perplexity
        case genspark
        case grok

        var displayName: String {
            switch self {
            case .claude: return "Claude"
            case .chatgpt: return "ChatGPT"
            case .gemini: return "Gemini"
            case .perplexity: return "Perplexity"
            case .genspark: return "Genspark"
            case .grok: return "Grok"
            }
        }
    }

    // Browser bundle identifiers we monitor
    private static let browserBundleIds: Set<String> = [
        "com.google.Chrome",
        "com.apple.Safari",
        "com.brave.Browser",
        "company.thebrowser.Browser",  // Arc
        "org.mozilla.firefox",
        "com.microsoft.edgemac"
    ]

    // URL patterns to LLM source mapping
    private static let llmURLPatterns: [(pattern: String, source: LLMSource)] = [
        ("claude.ai", .claude),
        ("chat.openai.com", .chatgpt),
        ("chatgpt.com", .chatgpt),
        ("gemini.google.com", .gemini),
        ("perplexity.ai", .perplexity),
        ("grok.com", .grok),
        ("x.com/i/grok", .grok),
        ("genspark.com", .genspark),
        ("genspark.ai", .genspark),
    ]

    private struct NativeAppMatcher: Sendable {
        let source: LLMSource
        let bundleIDKeywords: [String]
        let appNameKeywords: [String]
    }

    // Heuristic matchers for native desktop apps.
    private static let nativeAppMatchers: [NativeAppMatcher] = [
        NativeAppMatcher(
            source: .claude,
            bundleIDKeywords: ["anthropic", "claude"],
            appNameKeywords: ["claude"]
        ),
        NativeAppMatcher(
            source: .perplexity,
            bundleIDKeywords: ["perplexity"],
            appNameKeywords: ["perplexity"]
        ),
        NativeAppMatcher(
            source: .chatgpt,
            bundleIDKeywords: ["openai", "chatgpt"],
            appNameKeywords: ["chatgpt"]
        ),
        NativeAppMatcher(
            source: .grok,
            bundleIDKeywords: ["xai", "grok"],
            appNameKeywords: ["grok"]
        )
    ]

    struct DetectionResult: Sendable {
        let sourceLLM: LLMSource?
        let sourceURL: String?
        let browserName: String?
    }

    /// Detect the LLM source from the frontmost browser tab
    /// Returns (sourceLLM, sourceURL) or (nil, nil) if not an LLM tab
    @MainActor
    func detectSource() -> DetectionResult {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleId = frontApp.bundleIdentifier else {
            return DetectionResult(sourceLLM: nil, sourceURL: nil, browserName: nil)
        }

        let appName = frontApp.localizedName ?? bundleId

        if Self.browserBundleIds.contains(bundleId) {
            guard let url = getActiveTabURL(bundleId: bundleId) else {
                return DetectionResult(sourceLLM: nil, sourceURL: nil, browserName: appName)
            }

            // Match URL against known LLM patterns
            for (pattern, source) in Self.llmURLPatterns {
                if url.lowercased().contains(pattern) {
                    return DetectionResult(sourceLLM: source, sourceURL: url, browserName: appName)
                }
            }

            return DetectionResult(sourceLLM: nil, sourceURL: url, browserName: appName)
        }

        if let nativeSource = Self.detectNativeSource(bundleId: bundleId, appName: appName) {
            return DetectionResult(sourceLLM: nativeSource, sourceURL: nil, browserName: appName)
        }

        return DetectionResult(sourceLLM: nil, sourceURL: nil, browserName: appName)
    }

    /// Get the active tab URL using AppleScript
    private func getActiveTabURL(bundleId: String) -> String? {
        let script: String

        switch bundleId {
        case "com.apple.Safari":
            script = """
            tell application "Safari"
                if (count of windows) > 0 then
                    set theURL to URL of current tab of front window
                    return theURL
                end if
            end tell
            """

        case "com.google.Chrome":
            script = """
            tell application "Google Chrome"
                if (count of windows) > 0 then
                    set theURL to URL of active tab of front window
                    return theURL
                end if
            end tell
            """

        case "com.brave.Browser":
            script = """
            tell application "Brave Browser"
                if (count of windows) > 0 then
                    set theURL to URL of active tab of front window
                    return theURL
                end if
            end tell
            """

        case "company.thebrowser.Browser": // Arc
            script = """
            tell application "Arc"
                if (count of windows) > 0 then
                    set theURL to URL of active tab of front window
                    return theURL
                end if
            end tell
            """

        case "com.microsoft.edgemac":
            script = """
            tell application "Microsoft Edge"
                if (count of windows) > 0 then
                    set theURL to URL of active tab of front window
                    return theURL
                end if
            end tell
            """

        case "org.mozilla.firefox":
            // Firefox has limited AppleScript support
            // This may not work reliably
            script = """
            tell application "Firefox"
                activate
                delay 0.1
                tell application "System Events"
                    keystroke "l" using command down
                    keystroke "c" using command down
                end tell
            end tell
            """
            // For Firefox, we'll try a different approach
            return nil

        default:
            return nil
        }

        var error: NSDictionary?
        guard let appleScript = NSAppleScript(source: script) else { return nil }
        let result = appleScript.executeAndReturnError(&error)

        if let err = error {
            print("AppleScript error: \(err)")
            return nil
        }

        return result.stringValue
    }

    private static func detectNativeSource(bundleId: String, appName: String) -> LLMSource? {
        let normalizedBundle = bundleId.lowercased()
        let normalizedName = appName.lowercased()

        for matcher in nativeAppMatchers {
            let bundleMatch = matcher.bundleIDKeywords.contains { normalizedBundle.contains($0) }
            let nameMatch = matcher.appNameKeywords.contains { normalizedName.contains($0) }
            if bundleMatch || nameMatch {
                return matcher.source
            }
        }
        return nil
    }

    /// Check if the frontmost app is a recognized browser
    @MainActor
    func isBrowserFrontmost() -> Bool {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              let bundleId = frontApp.bundleIdentifier else {
            return false
        }
        return Self.browserBundleIds.contains(bundleId)
    }

    /// Get all recognized browser names for permission requests
    static func recognizedBrowsers() -> [(name: String, bundleId: String)] {
        [
            ("Safari", "com.apple.Safari"),
            ("Google Chrome", "com.google.Chrome"),
            ("Brave Browser", "com.brave.Browser"),
            ("Arc", "company.thebrowser.Browser"),
            ("Microsoft Edge", "com.microsoft.edgemac"),
            ("Firefox", "org.mozilla.firefox")
        ]
    }

    /// Test AppleScript access for a specific browser
    /// Used during onboarding to trigger permission dialogs
    func testBrowserAccess(bundleId: String) -> Bool {
        let testScript: String

        switch bundleId {
        case "com.apple.Safari":
            testScript = "tell application \"Safari\" to return name of front window"
        case "com.google.Chrome":
            testScript = "tell application \"Google Chrome\" to return title of active tab of front window"
        case "com.brave.Browser":
            testScript = "tell application \"Brave Browser\" to return title of active tab of front window"
        case "company.thebrowser.Browser":
            testScript = "tell application \"Arc\" to return name of front window"
        default:
            return false
        }

        // Check if app is running first
        let workspace = NSWorkspace.shared
        let runningApps = workspace.runningApplications
        let isRunning = runningApps.contains { $0.bundleIdentifier == bundleId }

        if !isRunning {
            // App not running, can't test
            return true // Assume permission will be granted when user opens it
        }

        var error: NSDictionary?
        guard let script = NSAppleScript(source: testScript) else { return false }
        _ = script.executeAndReturnError(&error)

        return error == nil
    }
}
