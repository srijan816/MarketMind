//
//  ClipboardAudioView.swift
//  MarketMind
//
//  Clipboard capture list with convert/play/finder controls
//

import SwiftUI
import AVFoundation
import AppKit

struct ClipboardAudioView: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var entries: [Capture] = []
    @State private var searchText: String = ""
    @State private var isLoading: Bool = true
    @State private var selectedEntryId: Int64?
    @State private var selectedEntryIDs: Set<Int64> = []
    @State private var convertingEntryId: Int64?
    @State private var playingEntryId: Int64?
    @State private var isGeneratingKnowledgeBoxAudio: Bool = false
    @State private var message: String = ""
    @State private var audioPlayer: AVAudioPlayer?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Clipboards")
                    .font(.headline)

                Spacer()

                Button("Capture Now (⌘⇧C)") {
                    Task {
                        await coordinator.captureSelectionFromAnyApp()
                        await loadEntries()
                    }
                }
                .buttonStyle(.bordered)

                Button("Open Clipboard Audio") {
                    Task {
                        let folder = await coordinator.clipboardAudioDirectoryURL()
                        NSWorkspace.shared.open(folder)
                    }
                }
                .buttonStyle(.bordered)

                Button("Open Knowledge Audio") {
                    Task {
                        let folder = await coordinator.knowledgeBoxAudioDirectoryURL()
                        NSWorkspace.shared.open(folder)
                    }
                }
                .buttonStyle(.bordered)
            }

            if coordinator.ttsConversionInProgress {
                VStack(alignment: .leading, spacing: 4) {
                    Text(coordinator.ttsConversionLabel.isEmpty ? "Converting text to speech..." : coordinator.ttsConversionLabel)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    ProgressView(value: coordinator.ttsConversionProgress)
                }
            }

            if !message.isEmpty {
                Text(message)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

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

            if !selectedEntries.isEmpty {
                knowledgeBoxBuilder
            }

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
            } else if displayedEntries.isEmpty {
                ContentUnavailableView(
                    "No Clipboard Captures",
                    systemImage: "clipboard",
                    description: Text("Copy in ChatGPT/Claude/Perplexity/Grok/Genspark to auto-capture, or use Cmd+Shift+C.")
                )
            } else {
                ForEach(displayedEntries, id: \.id) { entry in
                    CaptureClipboardRow(
                        entry: entry,
                        isExpanded: selectedEntryId == entry.id,
                        isSelected: entry.id.map { selectedEntryIDs.contains($0) } ?? false,
                        isConverting: convertingEntryId == entry.id,
                        isPlaying: playingEntryId == entry.id,
                        onToggleExpanded: {
                            if selectedEntryId == entry.id {
                                selectedEntryId = nil
                            } else {
                                selectedEntryId = entry.id
                            }
                        },
                        onToggleSelected: {
                            guard let id = entry.id else { return }
                            if selectedEntryIDs.contains(id) {
                                selectedEntryIDs.remove(id)
                            } else {
                                selectedEntryIDs.insert(id)
                            }
                        },
                        onConvert: {
                            await convertToAudio(entry)
                        },
                        onPlayPause: {
                            await togglePlayback(for: entry)
                        },
                        onOpenInFinder: {
                            openInFinder(entry)
                        }
                    )
                }
            }
        }
        .task {
            await loadEntries()
        }
        .onDisappear {
            audioPlayer?.stop()
            playingEntryId = nil
        }
    }

    private var displayedEntries: [Capture] {
        guard !searchText.isEmpty else { return entries }
        return entries.filter { entry in
            entry.content.markdownToPlainText.localizedCaseInsensitiveContains(searchText) ||
            entry.sourceURL?.localizedCaseInsensitiveContains(searchText) == true ||
            entry.tagsArray.joined(separator: " ").localizedCaseInsensitiveContains(searchText) ||
            entry.contentType.localizedCaseInsensitiveContains(searchText)
        }
    }

    private var selectedEntries: [Capture] {
        entries.filter { entry in
            guard let id = entry.id else { return false }
            return selectedEntryIDs.contains(id)
        }
    }

    private var knowledgeBoxBuilder: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Knowledge Box")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                Text("\(selectedEntries.count) selected")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            Text(knowledgePreview)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(6)

            HStack {
                Button("Clear Selection") {
                    selectedEntryIDs.removeAll()
                }
                .buttonStyle(.bordered)

                Button {
                    Task {
                        await generateKnowledgeBoxAudio()
                    }
                } label: {
                    if isGeneratingKnowledgeBoxAudio {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Converting...")
                        }
                    } else {
                        Label("Create Consolidated Audio", systemImage: "rectangle.stack.badge.play")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isGeneratingKnowledgeBoxAudio)
            }
        }
        .padding(10)
        .background(Color.accentColor.opacity(0.08))
        .cornerRadius(8)
    }

    private var knowledgePreview: String {
        let joined = selectedEntries
            .sorted { ($0.timestampDate ?? .distantPast) < ($1.timestampDate ?? .distantPast) }
            .map(\.previewText)
            .joined(separator: "\n\n")
        let clean = joined.ttsPreparedText
        if clean.count > 500 {
            return String(clean.prefix(500)) + "..."
        }
        return clean
    }

    private func loadEntries() async {
        isLoading = true
        entries = ((try? await coordinator.db.fetchRecentCaptures(limit: 1000)) ?? [])
            .filter { $0.contentType != "file" }

        let validIDs = Set(entries.compactMap(\.id))
        selectedEntryIDs.formIntersection(validIDs)
        isLoading = false
    }

    private func convertToAudio(_ entry: Capture) async {
        convertingEntryId = entry.id
        let success = await coordinator.generateAudioForCapture(entry)
        message = success ? "Clipboard audio generated." : "Clipboard audio conversion failed."
        convertingEntryId = nil
        await loadEntries()
    }

    private func generateKnowledgeBoxAudio() async {
        guard !selectedEntries.isEmpty else {
            message = "Select at least one clipboard capture."
            return
        }
        isGeneratingKnowledgeBoxAudio = true
        let success = await coordinator.generateKnowledgeBoxAudio(from: selectedEntries)
        message = success ? "Knowledge box audio generated." : "Knowledge box conversion failed."
        isGeneratingKnowledgeBoxAudio = false
        selectedEntryIDs.removeAll()
        await loadEntries()
    }

    private func togglePlayback(for entry: Capture) async {
        guard let entryId = entry.id else { return }

        if playingEntryId == entryId {
            audioPlayer?.pause()
            playingEntryId = nil
            return
        }

        guard let url = entry.audioURL, FileManager.default.fileExists(atPath: url.path) else {
            message = "No audio found. Convert this capture first."
            return
        }

        do {
            audioPlayer?.stop()
            audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer?.prepareToPlay()
            audioPlayer?.play()
            playingEntryId = entryId
        } catch {
            message = "Unable to play audio: \(error.localizedDescription)"
        }
    }

    private func openInFinder(_ entry: Capture) {
        if let audioURL = entry.audioURL, FileManager.default.fileExists(atPath: audioURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([audioURL])
            return
        }

        if let filePath = entry.filePath, FileManager.default.fileExists(atPath: filePath) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: filePath)])
            return
        }

        message = "No local file available yet for this capture."
    }
}

private struct CaptureClipboardRow: View {
    let entry: Capture
    let isExpanded: Bool
    let isSelected: Bool
    let isConverting: Bool
    let isPlaying: Bool
    let onToggleExpanded: () -> Void
    let onToggleSelected: () -> Void
    let onConvert: () async -> Void
    let onPlayPause: () async -> Void
    let onOpenInFinder: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    onToggleSelected()
                } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(isSelected ? .accentColor : .secondary)
                }
                .buttonStyle(.borderless)

                Text(entry.contentType.capitalized)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.2))
                    .foregroundColor(.accentColor)
                    .cornerRadius(4)

                Text(entry.timestampDate?.relativeString ?? "")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                Spacer()

                if entry.hasAudio {
                    Text(entry.formattedAudioDuration)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } else {
                    Text("No Audio")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            Text(entry.previewText)
                .font(.caption)
                .lineLimit(isExpanded ? nil : 4)
                .onTapGesture {
                    onToggleExpanded()
                }

            HStack {
                Button {
                    Task { await onConvert() }
                } label: {
                    if isConverting {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Converting...")
                        }
                    } else {
                        Label(entry.hasAudio ? "Reconvert Audio" : "Convert to Audio", systemImage: "waveform")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isConverting)

                if entry.hasAudio {
                    Button {
                        Task { await onPlayPause() }
                    } label: {
                        Label(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(.bordered)
                }

                Button("Open in Finder") {
                    onOpenInFinder()
                }
                .buttonStyle(.bordered)

                Spacer()
            }
        }
        .padding(10)
        .background(isSelected ? Color.accentColor.opacity(0.1) : Color.secondary.opacity(0.06))
        .cornerRadius(8)
    }
}
