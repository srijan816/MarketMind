//
//  ResearchListView.swift
//  MarketMind
//
//  List of captured research entries with search
//

import SwiftUI

struct ResearchListView: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var entries: [ResearchEntry] = []
    @State private var searchText: String = ""
    @State private var isLoading: Bool = true
    @State private var selectedEntry: ResearchEntry?
    @State private var showOnlyProcessed: Bool = false
    @State private var showClearConfirm: Bool = false
    @State private var convertingEntryId: Int64?
    @State private var conversionMessage: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Research & Clipboards")
                    .font(.headline)

                Spacer()

                Toggle("Processed only", isOn: $showOnlyProcessed)
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Button("Clear All", role: .destructive) {
                    showClearConfirm = true
                }
                .buttonStyle(.bordered)
                .disabled(entries.isEmpty || isLoading)
            }

            if coordinator.ttsConversionInProgress {
                VStack(alignment: .leading, spacing: 4) {
                    Text(coordinator.ttsConversionLabel.isEmpty ? "Converting text to speech..." : coordinator.ttsConversionLabel)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    ProgressView(value: coordinator.ttsConversionProgress)
                }
            }

            if !conversionMessage.isEmpty {
                Text(conversionMessage)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            promptGuide

            // Search bar
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Search clipboards...", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.1))
            .cornerRadius(8)

            // Entries list
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
            } else if entries.isEmpty {
                ContentUnavailableView(
                    "No Research Yet",
                    systemImage: "doc.text",
                    description: Text("Copy text from Claude, ChatGPT, Gemini, Perplexity, or Genspark to capture research.")
                )
            } else {
                Text("Click an entry to expand full text.")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                ForEach(filteredEntries, id: \.id) { entry in
                    ResearchEntryRow(
                        entry: entry,
                        isSelected: selectedEntry?.id == entry.id,
                        isExpanded: selectedEntry?.id == entry.id,
                        isConvertingAudio: convertingEntryId == entry.id,
                        onConvertToAudio: {
                            await convertEntryToAudio(entry)
                        }
                    )
                        .onTapGesture {
                            if selectedEntry?.id == entry.id {
                                selectedEntry = nil
                            } else {
                                selectedEntry = entry
                            }
                        }
                }
            }
        }
        .task {
            await loadEntries()
        }
        .onChange(of: searchText) { _, newValue in
            Task {
                await search(query: newValue)
            }
        }
        .alert("Clear all research and clipboard captures?", isPresented: $showClearConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Clear", role: .destructive) {
                Task {
                    _ = await coordinator.clearAllResearchHistory()
                    selectedEntry = nil
                    conversionMessage = ""
                    await loadEntries()
                }
            }
        } message: {
            Text("This removes all items from the Research tab.")
        }
    }

    private var filteredEntries: [ResearchEntry] {
        let base = showOnlyProcessed ? entries.filter { $0.isProcessed == 1 } : entries
        guard !searchText.isEmpty else { return base }

        return base.filter { entry in
            entry.rawText.markdownToPlainText.localizedCaseInsensitiveContains(searchText) ||
            entry.summary?.markdownToPlainText.localizedCaseInsensitiveContains(searchText) == true ||
            entry.sourceLLM.localizedCaseInsensitiveContains(searchText) ||
            entry.category.localizedCaseInsensitiveContains(searchText)
        }
    }

    private func loadEntries() async {
        isLoading = true
        entries = (try? await coordinator.db.fetchAllResearchEntries()) ?? []
        isLoading = false
    }

    private func search(query: String) async {
        guard !query.isEmpty, query.count >= 2 else {
            await loadEntries()
            return
        }
        entries = (try? await coordinator.db.searchResearch(query: query)) ?? []
    }

    private func convertEntryToAudio(_ entry: ResearchEntry) async {
        convertingEntryId = entry.id
        let success = await coordinator.generateAudioForResearchEntry(entry)
        conversionMessage = success ? "Audio generated for this clipboard entry." : "Audio conversion failed for this clipboard entry."
        convertingEntryId = nil
    }

    private var promptGuide: some View {
        GroupBox("Next Prompt Assistant") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Use ⌘⇧Space when you are about to ask your next question in Claude/ChatGPT/Gemini/Perplexity.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Text("Best timing: after at least one capture is processed, or anytime you want MarketMind to suggest your next research question.")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                HStack {
                    Button("Copy Next Research Question (⌘⇧Space)") {
                        Task {
                            await coordinator.generatePromptToClipboard()
                        }
                    }
                    .buttonStyle(.bordered)

                    Spacer()
                }

                Text(coordinator.promptStatusMessage)
                    .font(.caption2)
                    .foregroundColor(coordinator.promptStatusIsWarning ? .orange : .secondary)
            }
        }
    }
}

struct ResearchEntryRow: View {
    let entry: ResearchEntry
    let isSelected: Bool
    let isExpanded: Bool
    let isConvertingAudio: Bool
    let onConvertToAudio: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                // Source badge
                Text(entry.sourceLLM)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(sourceColor.opacity(0.2))
                    .foregroundColor(sourceColor)
                    .cornerRadius(4)

                // Category badge
                if entry.category != "research" {
                    Text(entry.category)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.purple.opacity(0.2))
                        .foregroundColor(.purple)
                        .cornerRadius(4)
                }

                // Direction badge
                if let direction = entry.thesisDirection {
                    Text(direction)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(directionColor(direction).opacity(0.2))
                        .foregroundColor(directionColor(direction))
                        .cornerRadius(4)
                }

                Spacer()

                // Confidence indicator
                if entry.isLowConfidence {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.yellow)
                        .font(.caption)
                        .help("Low confidence - verify independently")
                }

                // Timestamp
                Text(entry.createdDate?.relativeString ?? "")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            // Summary or truncated text
            if isExpanded {
                if let summary = renderedSummary, !summary.isEmpty {
                    GroupBox("Summary") {
                        Text(summary)
                            .font(.caption)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                GroupBox("Captured Text") {
                    ScrollView {
                        Text(renderedRawText)
                            .font(.caption)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 220)
                }

                HStack {
                    Button {
                        Task {
                            await onConvertToAudio()
                        }
                    } label: {
                        if isConvertingAudio {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Converting...")
                            }
                        } else {
                            Label("Convert to Audio", systemImage: "waveform")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isConvertingAudio)

                    Spacer()
                }
            } else {
                if let summary = renderedSummary, !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .lineLimit(4)
                } else if entry.isProcessed == 0 {
                    Text("Processing...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .italic()
                } else {
                    Text(String(renderedRawText.prefix(100)) + "...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(4)
                }
            }

            // Tickers
            if !entry.tickersArray.isEmpty {
                HStack {
                    ForEach(entry.tickersArray, id: \.self) { ticker in
                        Text(ticker)
                            .font(.caption2)
                            .fontWeight(.medium)
                            .foregroundColor(.accentColor)
                    }
                }
            }
        }
        .padding(8)
        .background(isSelected ? Color.accentColor.opacity(0.1) : Color.clear)
        .cornerRadius(8)
    }

    private var renderedSummary: String? {
        entry.summary?.markdownToPlainText
    }

    private var renderedRawText: String {
        entry.rawText.markdownToPlainText
    }

    private var sourceColor: Color {
        switch entry.sourceLLM.lowercased() {
        case "claude": return .orange
        case "chatgpt": return .green
        case "gemini": return .blue
        case "perplexity": return .purple
        case "genspark": return .pink
        default: return .gray
        }
    }

    private func directionColor(_ direction: String) -> Color {
        switch direction.lowercased() {
        case "bullish": return .green
        case "bearish": return .red
        case "neutral": return .gray
        default: return .gray
        }
    }
}
