//
//  ThesesListView.swift
//  MarketMind
//
//  List of investment theses
//

import SwiftUI

struct ThesesListView: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var theses: [Thesis] = []
    @State private var showArchived: Bool = false
    @State private var selectedThesis: Thesis?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let selectedThesis {
                ThesisDetailView(
                    thesis: selectedThesis,
                    onClose: {
                        self.selectedThesis = nil
                    }
                )
                .environment(coordinator)
            } else {
                // Filter toggle
                HStack {
                    Text("Active Theses")
                        .font(.headline)
                    Spacer()
                    Toggle("Show Archived", isOn: $showArchived)
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }

                if theses.isEmpty {
                    ContentUnavailableView(
                        "No Theses Yet",
                        systemImage: "lightbulb",
                        description: Text("Theses are automatically extracted from your research captures.")
                    )
                } else {
                    ForEach(displayedTheses, id: \.id) { thesis in
                        ThesisRow(thesis: thesis)
                            .onTapGesture {
                                selectedThesis = thesis
                            }
                    }
                }
            }
        }
        .task {
            await loadTheses()
        }
    }

    private var displayedTheses: [Thesis] {
        if showArchived {
            return theses
        }
        return theses.filter { $0.status == "active" }
    }

    private func loadTheses() async {
        theses = (try? await coordinator.db.fetchAllTheses()) ?? []
    }
}

struct ThesisRow: View {
    let thesis: Thesis

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                // Direction badge
                Text(thesis.direction.uppercased())
                    .font(.caption2)
                    .fontWeight(.bold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(directionColor.opacity(0.2))
                    .foregroundColor(directionColor)
                    .cornerRadius(4)

                // Ticker
                Text(thesis.ticker)
                    .font(.subheadline)
                    .fontWeight(.semibold)

                Spacer()

                // Status badge
                if thesis.status != "active" {
                    Text(thesis.status)
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.2))
                        .cornerRadius(4)
                }

                // Contradiction warning
                if thesis.hasContradictions {
                    HStack(spacing: 2) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.yellow)
                        Text("\(thesis.contradictionCount)")
                            .font(.caption2)
                            .foregroundColor(.yellow)
                    }
                    .help("\(thesis.contradictionCount) contradiction(s) detected")
                }
            }

            // Title
            Text(thesis.title)
                .font(.caption)
                .lineLimit(2)

            // Confidence meter
            HStack {
                Text("Confidence:")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                ProgressView(value: thesis.confidence)
                    .frame(width: 60)

                Text("\(thesis.confidencePercentage)%")
                    .font(.caption2)
                    .fontWeight(.medium)

                Spacer()

                Text(thesis.createdDate?.relativeString ?? "")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }

    private var directionColor: Color {
        switch thesis.direction.lowercased() {
        case "bullish": return .green
        case "bearish": return .red
        default: return .gray
        }
    }
}

struct ThesisDetailView: View {
    @Environment(AppCoordinator.self) private var coordinator

    let thesis: Thesis
    let onClose: () -> Void
    @State private var showInvalidateConfirm: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Text(thesis.ticker)
                    .font(.title2)
                    .fontWeight(.bold)

                Text(thesis.direction.uppercased())
                    .font(.caption)
                    .fontWeight(.bold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(directionColor.opacity(0.2))
                    .foregroundColor(directionColor)
                    .cornerRadius(4)

                Spacer()

                Button("Close") {
                    onClose()
                }
            }

            Divider()

            // Thesis content
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(thesis.title)
                        .font(.headline)

                    Text(thesis.fullRationale)
                        .font(.body)

                    // Metadata
                    GroupBox("Details") {
                        VStack(alignment: .leading, spacing: 8) {
                            MetadataRow(label: "Confidence", value: "\(thesis.confidencePercentage)%")
                            MetadataRow(label: "Status", value: thesis.status.capitalized)
                            MetadataRow(label: "Created", value: thesis.createdDate?.displayDateString ?? "Unknown")
                            if let target = thesis.targetPrice {
                                MetadataRow(label: "Target Price", value: "$\(String(format: "%.2f", target))")
                            }
                            if let horizon = thesis.timeHorizon {
                                MetadataRow(label: "Time Horizon", value: horizon.capitalized)
                            }
                            MetadataRow(label: "Contradictions", value: "\(thesis.contradictionCount)")
                        }
                    }

                    // Actions
                    if thesis.status == "active" {
                        HStack {
                            Button("Generate Counter-Argument") {
                                Task {
                                    let prompt = try? await coordinator.promptBuilder.buildCounterArgumentPrompt(thesis: thesis)
                                    if let p = prompt {
                                        ClipboardMonitor.copyToClipboard(p)
                                    }
                                }
                            }
                            .buttonStyle(.bordered)

                            Spacer()

                            Button("Invalidate Thesis") {
                                showInvalidateConfirm = true
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                        }
                    }
                }
            }
        }
        .padding()
        .frame(width: 500, height: 500)
        .alert("Invalidate Thesis?", isPresented: $showInvalidateConfirm) {
            Button("Cancel", role: .cancel) { }
            Button("Invalidate", role: .destructive) {
                Task {
                    try? await coordinator.db.updateThesisStatus(
                        thesisId: thesis.id!,
                        status: .invalidated,
                        invalidationReason: "Manually invalidated"
                    )
                    onClose()
                }
            }
        } message: {
            Text("This will mark the thesis as invalidated. This action cannot be undone.")
        }
    }

    private var directionColor: Color {
        switch thesis.direction.lowercased() {
        case "bullish": return .green
        case "bearish": return .red
        default: return .gray
        }
    }
}

struct MetadataRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
        .font(.caption)
    }
}
