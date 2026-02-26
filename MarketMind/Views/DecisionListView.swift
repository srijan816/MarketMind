//
//  DecisionListView.swift
//  MarketMind
//
//  List of investment decisions with outcome tracking
//

import SwiftUI

struct DecisionListView: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var decisions: [Decision] = []
    @State private var selectedDecision: Decision?
    @State private var outcomeStats: OutcomeReviewer.OutcomeStats?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let selectedDecision {
                DecisionDetailView(
                    decision: selectedDecision,
                    onClose: {
                        self.selectedDecision = nil
                    }
                )
                .environment(coordinator)
            } else {
                // Stats summary
                if let stats = outcomeStats, stats.total30dReviews > 0 {
                    GroupBox("Outcome Stats") {
                        HStack(spacing: 20) {
                            VStack {
                                Text("\(Int(stats.hitRate30d * 100))%")
                                    .font(.title3)
                                    .fontWeight(.semibold)
                                    .foregroundColor(stats.hitRate30d >= 0.5 ? .green : .red)
                                Text("30d Hit Rate")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }

                            VStack {
                                Text("\(String(format: "%+.1f%%", stats.avgReturn30d))")
                                    .font(.title3)
                                    .fontWeight(.semibold)
                                    .foregroundColor(stats.avgReturn30d >= 0 ? .green : .red)
                                Text("Avg Return")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }

                            VStack {
                                Text("\(stats.total30dReviews)")
                                    .font(.title3)
                                    .fontWeight(.semibold)
                                Text("Reviewed")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                // Decisions list
                if decisions.isEmpty {
                    ContentUnavailableView(
                        "No Decisions Yet",
                        systemImage: "checkmark.circle",
                        description: Text("Press ⌘⇧D or click + to record your first investment decision.")
                    )
                } else {
                    ForEach(decisions, id: \.id) { decision in
                        DecisionRow(decision: decision)
                            .onTapGesture {
                                selectedDecision = decision
                            }
                    }
                }
            }
        }
        .task {
            await loadDecisions()
            outcomeStats = try? await coordinator.outcomeReviewer.getOutcomeStats()
        }
    }

    private func loadDecisions() async {
        decisions = (try? await coordinator.db.fetchAllDecisions()) ?? []
    }
}

struct DecisionRow: View {
    let decision: Decision

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                // Action badge
                Text(decision.action.uppercased())
                    .font(.caption2)
                    .fontWeight(.bold)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(actionColor.opacity(0.2))
                    .foregroundColor(actionColor)
                    .cornerRadius(4)

                Text(decision.ticker)
                    .font(.subheadline)
                    .fontWeight(.semibold)

                Spacer()

                // Review status indicators
                HStack(spacing: 4) {
                    ReviewIndicator(hasReview: decision.review30dPrice != nil, label: "30d")
                    ReviewIndicator(hasReview: decision.review60dPrice != nil, label: "60d")
                    ReviewIndicator(hasReview: decision.review90dPrice != nil, label: "90d")
                }

                Text(decision.createdDate?.relativeString ?? "")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            // Price and return info
            if let price = decision.priceAtDecision {
                HStack {
                    Text("@ $\(String(format: "%.2f", price))")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    if let return30d = decision.returnAtReview(reviewType: "30d") {
                        Text("30d: \(String(format: "%+.1f%%", return30d))")
                            .font(.caption)
                            .foregroundColor(return30d >= 0 ? .green : .red)
                    }
                }
            }

            // Reasoning preview
            Text(decision.reasoning.prefix(80) + (decision.reasoning.count > 80 ? "..." : ""))
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
        }
        .padding(8)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }

    private var actionColor: Color {
        switch decision.action.lowercased() {
        case "buy", "increase": return .green
        case "sell", "decrease": return .red
        case "hold": return .blue
        default: return .gray
        }
    }
}

struct ReviewIndicator: View {
    let hasReview: Bool
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 9))
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(hasReview ? Color.green.opacity(0.2) : Color.secondary.opacity(0.1))
            .foregroundColor(hasReview ? .green : .secondary)
            .cornerRadius(3)
    }
}

struct DecisionDetailView: View {
    let decision: Decision
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack {
                Text("\(decision.action.uppercased()) \(decision.ticker)")
                    .font(.title2)
                    .fontWeight(.bold)
                Spacer()
                Button("Close") { onClose() }
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Original Decision
                    GroupBox("Original Decision") {
                        VStack(alignment: .leading, spacing: 8) {
                            MetadataRow(label: "Date", value: decision.createdDate?.displayDateString ?? "Unknown")
                            if let price = decision.priceAtDecision {
                                MetadataRow(label: "Price", value: "$\(String(format: "%.2f", price))")
                            }
                            if let amount = decision.amount {
                                MetadataRow(label: "Amount", value: "$\(String(format: "%.0f", amount))")
                            }
                            MetadataRow(label: "Confidence", value: "\(decision.confidencePercentage)%")

                            Text("Reasoning:")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(decision.reasoning)
                                .font(.caption)
                        }
                    }

                    // Reviews
                    if decision.review30dPrice != nil || decision.review60dPrice != nil || decision.review90dPrice != nil {
                        GroupBox("Outcome Reviews") {
                            VStack(alignment: .leading, spacing: 12) {
                                if let return30d = decision.returnAtReview(reviewType: "30d") {
                                    ReviewSection(
                                        period: "30 Day",
                                        returnPct: return30d,
                                        notes: decision.review30dNotes
                                    )
                                }

                                if let return60d = decision.returnAtReview(reviewType: "60d") {
                                    ReviewSection(
                                        period: "60 Day",
                                        returnPct: return60d,
                                        notes: decision.review60dNotes
                                    )
                                }

                                if let return90d = decision.returnAtReview(reviewType: "90d") {
                                    ReviewSection(
                                        period: "90 Day",
                                        returnPct: return90d,
                                        notes: decision.review90dNotes
                                    )
                                }
                            }
                        }
                    } else {
                        Text("Reviews will be generated automatically at 30, 60, and 90 days.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding()
        .frame(width: 500, height: 500)
    }
}

struct ReviewSection: View {
    let period: String
    let returnPct: Double
    let notes: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(period)
                    .font(.subheadline)
                    .fontWeight(.medium)
                Text("\(String(format: "%+.1f%%", returnPct))")
                    .font(.subheadline)
                    .fontWeight(.bold)
                    .foregroundColor(returnPct >= 0 ? .green : .red)
            }

            if let notes = notes {
                Text(notes)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
