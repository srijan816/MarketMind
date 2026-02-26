//
//  CaptureVaultView.swift
//  MarketMind
//
//  Universal immutable vault for captured research
//

import SwiftUI

struct CaptureVaultView: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var captures: [Capture] = []
    @State private var searchText: String = ""
    @State private var isLoading: Bool = true
    @State private var showClearConfirm: Bool = false
    @State private var selectedCaptureId: Int64?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Capture Vault")
                    .font(.headline)

                Spacer()

                Button("Capture Selection (⌘⇧C)") {
                    Task {
                        await coordinator.captureSelectionFromAnyApp()
                        await loadCaptures()
                    }
                }
                .buttonStyle(.bordered)

                Button("Clear Vault", role: .destructive) {
                    showClearConfirm = true
                }
                .buttonStyle(.bordered)
                .disabled(captures.isEmpty)
            }

            Text(coordinator.captureStatusMessage)
                .font(.caption2)
                .foregroundColor(.secondary)

            dropzone

            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Search captures...", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                        Task { await loadCaptures() }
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

            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
            } else if captures.isEmpty {
                ContentUnavailableView(
                    "No Captures Yet",
                    systemImage: "archivebox",
                    description: Text("Capture text from any app or drop files into the dropzone.")
                )
            } else {
                ForEach(captures, id: \.id) { capture in
                    CaptureRow(
                        capture: capture,
                        isExpanded: selectedCaptureId == capture.id
                    )
                    .onTapGesture {
                        if selectedCaptureId == capture.id {
                            selectedCaptureId = nil
                        } else {
                            selectedCaptureId = capture.id
                        }
                    }
                }
            }
        }
        .task {
            await loadCaptures()
        }
        .onChange(of: searchText) { _, value in
            Task { await searchCaptures(query: value) }
        }
        .alert("Clear all captures?", isPresented: $showClearConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Clear", role: .destructive) {
                Task {
                    _ = await coordinator.clearUniversalCaptures()
                    selectedCaptureId = nil
                    await loadCaptures()
                }
            }
        } message: {
            Text("This removes everything from the universal capture vault.")
        }
    }

    private var dropzone: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Dropzone", systemImage: "tray.and.arrow.down")
                .font(.subheadline)
                .fontWeight(.medium)
            Text("Drop PDFs, images, or text files to add them to your vault.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(8)
        .dropDestination(for: URL.self) { items, _ in
            Task {
                await coordinator.importDroppedFiles(items)
                await loadCaptures()
            }
            return true
        }
    }

    private func loadCaptures() async {
        isLoading = true
        captures = (try? await coordinator.db.fetchRecentCaptures(limit: 300)) ?? []
        isLoading = false
    }

    private func searchCaptures(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            await loadCaptures()
            return
        }
        captures = (try? await coordinator.db.searchCaptures(query: trimmed, limit: 300)) ?? []
    }
}

private struct CaptureRow: View {
    let capture: Capture
    let isExpanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(capture.contentType.replacingOccurrences(of: "_", with: " ").capitalized)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15))
                    .foregroundColor(.accentColor)
                    .cornerRadius(4)

                if let ts = capture.timestampDate {
                    Text(ts.relativeString)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                Spacer()

                if capture.embeddingVector != nil {
                    Text("Indexed")
                        .font(.caption2)
                        .foregroundColor(.green)
                } else {
                    Text("Pending index")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            if isExpanded {
                Text(capture.content)
                    .font(.caption)
                    .lineLimit(nil)
                    .textSelection(.enabled)
            } else {
                Text(capture.previewText)
                    .font(.caption)
                    .lineLimit(5)
            }

            if isExpanded {
                if let topic = capture.topic, !topic.isEmpty {
                    Text("Topic: \(topic)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                if let source = capture.sourceURL, !source.isEmpty {
                    Text(source)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                }

                if let filePath = capture.filePath, !filePath.isEmpty {
                    Text(filePath)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                }

                if !capture.tagsArray.isEmpty {
                    HStack {
                        ForEach(capture.tagsArray, id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }
}
