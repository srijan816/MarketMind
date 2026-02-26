//
//  ContextBuilderView.swift
//  MarketMind
//
//  Spotlight-like semantic search + context assembly
//

import SwiftUI

struct ContextBuilderView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    let showCloseButton: Bool
    let isCompact: Bool

    @State private var query: String = ""
    @State private var results: [AppCoordinator.CaptureSearchResult] = []
    @State private var isSearching: Bool = false
    @State private var message: String = ""
    @State private var resultLimit: Int = 5

    init(showCloseButton: Bool = true, isCompact: Bool = false) {
        self.showCloseButton = showCloseButton
        self.isCompact = isCompact
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Context Builder")
                    .font(.headline)
                Spacer()
                if showCloseButton {
                    Button("Close") { dismiss() }
                        .buttonStyle(.borderless)
                }
            }

            Text("Type a query, retrieve the top relevant captures, then copy a formatted context block.")
                .font(.caption2)
                .foregroundColor(.secondary)

            HStack {
                TextField("What context do you need?", text: $query)
                    .textFieldStyle(.roundedBorder)

                Picker("Top", selection: $resultLimit) {
                    Text("Top 3").tag(3)
                    Text("Top 5").tag(5)
                    Text("Top 8").tag(8)
                }
                .pickerStyle(.menu)
                .frame(width: 80)

                Button("Search") {
                    Task { await runSearch() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if isSearching {
                ProgressView("Searching semantically...")
            }

            if !message.isEmpty {
                Text(message)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            if results.isEmpty && !isSearching {
                ContentUnavailableView(
                    "No Results Yet",
                    systemImage: "sparkle.magnifyingglass",
                    description: Text("Run a semantic search to assemble context from your vault.")
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(results) { result in
                            ContextResultRow(result: result)
                        }
                    }
                }
            }

            HStack {
                Button("Copy Context Block (⌘⇧Space)") {
                    Task {
                        await coordinator.copyContextBlockToClipboard(query: query, limit: resultLimit)
                        message = "Context block copied to clipboard."
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()
            }
        }
        .padding()
        .frame(width: isCompact ? nil : 700, height: isCompact ? nil : 560)
        .onSubmit {
            Task { await runSearch() }
        }
    }

    private func runSearch() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isSearching = true
        results = await coordinator.semanticSearchCaptures(query: trimmed, limit: resultLimit)
        isSearching = false

        if results.isEmpty {
            message = "No matching captures found."
        } else if let top = results.first {
            let score = top.score > 0 ? String(format: "%.3f", top.score) : "keyword"
            message = "Found \(results.count) matches. Top score: \(score)."
        }
    }
}

private struct ContextResultRow: View {
    let result: AppCoordinator.CaptureSearchResult

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(result.capture.contentType.replacingOccurrences(of: "_", with: " ").capitalized)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundColor(.accentColor)
                    .cornerRadius(4)

                if result.score > 0 {
                    Text("score: \(String(format: "%.3f", result.score))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } else {
                    Text("keyword fallback")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Spacer()
            }

            Text(result.capture.previewText)
                .font(.caption)
                .lineLimit(5)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let source = result.capture.sourceURL ?? result.capture.filePath {
                Text(source)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }
}
