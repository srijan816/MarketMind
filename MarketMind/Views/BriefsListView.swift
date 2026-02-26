//
//  BriefsListView.swift
//  MarketMind
//
//  List of generated briefs with in-menu playback and audio regeneration
//

import SwiftUI
import AVFoundation
import AppKit

struct BriefsListView: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var briefs: [DailyBrief] = []
    @State private var selectedBrief: DailyBrief?
    @State private var filterType: DailyBrief.BriefType?
    @State private var showClearConfirm: Bool = false
    @State private var conversionMessage: String = ""
    @State private var convertingBriefId: Int64?
    @State private var isConvertingMissingAudio: Bool = false

    @State private var audioPlayer: AVAudioPlayer?
    @State private var playingBriefId: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let selectedBrief {
                BriefDetailView(
                    brief: selectedBrief,
                    isPlaying: playingBriefId == selectedBrief.id,
                    isConvertingAudio: convertingBriefId == selectedBrief.id,
                    onPlayPause: {
                        await togglePlayback(for: selectedBrief)
                    },
                    onGenerateAudio: {
                        await regenerateAudio(for: selectedBrief)
                    },
                    onClose: {
                        self.selectedBrief = nil
                    }
                )
            } else {
                listView
            }
        }
        .task {
            await loadBriefs()
        }
        .onDisappear {
            audioPlayer?.stop()
            playingBriefId = nil
        }
        .alert("Clear all briefs?", isPresented: $showClearConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Clear", role: .destructive) {
                Task {
                    let success = await coordinator.clearAllBriefHistory()
                    conversionMessage = success ? "All briefs cleared." : "Failed to clear briefs."
                    selectedBrief = nil
                    await loadBriefs()
                }
            }
        } message: {
            Text("This removes brief records and related audio files.")
        }
    }

    private var listView: some View {
        Group {
            HStack {
                Text("Briefs")
                    .font(.headline)

                Spacer()

                Picker("Filter", selection: $filterType) {
                    Text("All").tag(nil as DailyBrief.BriefType?)
                    Text("Morning").tag(DailyBrief.BriefType.morning as DailyBrief.BriefType?)
                    Text("Weekly").tag(DailyBrief.BriefType.weekly as DailyBrief.BriefType?)
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            HStack {
                Button("Convert Missing Audio") {
                    Task {
                        isConvertingMissingAudio = true
                        let converted = await coordinator.generateMissingBriefAudio()
                        conversionMessage = converted > 0
                            ? "Converted \(converted) brief(s) to audio."
                            : "No missing-audio briefs found."
                        isConvertingMissingAudio = false
                        await loadBriefs()
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isConvertingMissingAudio || briefs.isEmpty)

                Button("Clear All", role: .destructive) {
                    showClearConfirm = true
                }
                .buttonStyle(.bordered)
                .disabled(briefs.isEmpty)

                Spacer()

                if isConvertingMissingAudio {
                    ProgressView()
                        .controlSize(.small)
                }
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

            if briefs.isEmpty {
                ContentUnavailableView(
                    "No Briefs Yet",
                    systemImage: "headphones",
                    description: Text("Your first morning brief will be generated automatically at 6:00 AM, or press ⌘⇧B to generate one now.")
                )
            } else {
                ForEach(displayedBriefs, id: \.id) { brief in
                    BriefRow(
                        brief: brief,
                        isPlaying: playingBriefId == brief.id,
                        isConvertingAudio: convertingBriefId == brief.id,
                        onPlayPause: {
                            await togglePlayback(for: brief)
                        }
                    )
                    .onTapGesture {
                        selectedBrief = brief
                    }
                }
            }
        }
    }

    private var displayedBriefs: [DailyBrief] {
        if let type = filterType {
            return briefs.filter { $0.briefType == type.rawValue }
        }
        return briefs
    }

    private func loadBriefs() async {
        briefs = (try? await coordinator.db.fetchRecentBriefs(limit: 200)) ?? []
        if let selectedId = selectedBrief?.id {
            selectedBrief = briefs.first { $0.id == selectedId }
        }
    }

    private func togglePlayback(for brief: DailyBrief) async {
        guard let briefId = brief.id else { return }

        if playingBriefId == briefId {
            audioPlayer?.pause()
            playingBriefId = nil
            return
        }

        guard let url = brief.audioURL, FileManager.default.fileExists(atPath: url.path) else {
            conversionMessage = "Audio file is missing. Regenerate audio for this brief."
            return
        }

        do {
            audioPlayer?.stop()
            audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer?.prepareToPlay()
            audioPlayer?.play()
            playingBriefId = briefId

            try? await coordinator.db.markBriefAsListened(briefId: briefId)
            await loadBriefs()
        } catch {
            conversionMessage = "Unable to play audio: \(error.localizedDescription)"
        }
    }

    private func regenerateAudio(for brief: DailyBrief) async {
        convertingBriefId = brief.id
        let success = await coordinator.generateAudioForBrief(brief)
        conversionMessage = success ? "Audio generated for this brief." : "Audio generation failed for this brief."
        convertingBriefId = nil
        await loadBriefs()
    }
}

struct BriefRow: View {
    let brief: DailyBrief
    let isPlaying: Bool
    let isConvertingAudio: Bool
    let onPlayPause: () async -> Void

    var body: some View {
        HStack {
            Image(systemName: brief.briefType == "weekly" ? "calendar" : "sun.max")
                .foregroundColor(brief.briefType == "weekly" ? .purple : .orange)
                .font(.title3)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(brief.briefType.capitalized)
                    .font(.subheadline)
                    .fontWeight(.medium)

                Text(brief.createdDate?.displayDateString ?? "Unknown")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if brief.hasAudio {
                Button {
                    Task {
                        await onPlayPause()
                    }
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.plain)
            } else if isConvertingAudio {
                ProgressView()
                    .controlSize(.small)
            } else {
                Text("No Audio")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            if brief.hasAudio {
                Text(brief.formattedDuration)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            if brief.hasBeenListened {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .font(.caption)
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }
}

struct BriefDetailView: View {
    let brief: DailyBrief
    let isPlaying: Bool
    let isConvertingAudio: Bool
    let onPlayPause: () async -> Void
    let onGenerateAudio: () async -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button {
                    onClose()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .buttonStyle(.borderless)

                Text("\(brief.briefType.capitalized) Brief")
                    .font(.title3)
                    .fontWeight(.bold)

                Text(brief.createdDate?.displayDateString ?? "")
                    .foregroundColor(.secondary)

                Spacer()
            }

            if brief.hasAudio {
                HStack {
                    Button {
                        Task {
                            await onPlayPause()
                        }
                    } label: {
                        Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.largeTitle)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading) {
                        Text("Duration: \(brief.formattedDuration)")
                            .font(.caption)
                        if brief.hasBeenListened {
                            Text("Listened")
                                .font(.caption2)
                                .foregroundColor(.green)
                        }
                    }

                    Spacer()

                    Button("Open in Finder") {
                        openInFinder()
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
                .background(Color.secondary.opacity(0.1))
                .cornerRadius(8)
            } else {
                HStack {
                    Text("No audio generated for this brief.")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Spacer()

                    Button("Generate Audio") {
                        Task {
                            await onGenerateAudio()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isConvertingAudio)

                    if isConvertingAudio {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .padding()
                .background(Color.secondary.opacity(0.1))
                .cornerRadius(8)
            }

            Divider()

            ScrollView {
                Text(brief.markdownContent.markdownToPlainText)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !brief.tickersCoveredArray.isEmpty {
                HStack {
                    Text("Tickers:")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    ForEach(brief.tickersCoveredArray, id: \.self) { ticker in
                        Text(ticker)
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundColor(.accentColor)
                    }
                }
            }
        }
    }

    private func openInFinder() {
        guard let url = brief.audioURL else { return }
        let fileManager = FileManager.default

        if fileManager.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }
}
