//
//  DecisionEntryView.swift
//  MarketMind
//
//  Form for recording investment decisions
//

import SwiftUI

struct DecisionEntryView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    @State private var ticker: String = ""
    @State private var action: Decision.Action = .buy
    @State private var amount: String = ""
    @State private var price: String = ""
    @State private var reasoning: String = ""
    @State private var confidence: Double = 0.5
    @State private var verified: Bool = false
    @State private var relatedTheses: [Thesis] = []
    @State private var selectedThesisIds: Set<Int64> = []
    @State private var isSaving: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            Text("Record Investment Decision")
                .font(.headline)

            // Ticker and Action
            HStack {
                TextField("Ticker", text: $ticker)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                    .textCase(.uppercase)
                    .onChange(of: ticker) { _, newValue in
                        ticker = newValue.uppercased()
                        loadRelatedTheses()
                    }

                Picker("Action", selection: $action) {
                    ForEach(Decision.Action.allCases, id: \.self) { action in
                        Text(action.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                            .tag(action)
                    }
                }
                .frame(width: 180)
            }

            // Amount and Price
            HStack {
                TextField("Amount ($)", text: $amount)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)

                TextField("Price", text: $price)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
            }

            // Reasoning
            VStack(alignment: .leading, spacing: 4) {
                Text("Your reasoning (required, minimum 20 characters):")
                    .font(.subheadline)

                TextEditor(text: $reasoning)
                    .frame(height: 100)
                    .border(Color.secondary.opacity(0.3))
                    .overlay(alignment: .bottomTrailing) {
                        Text("\(reasoning.count) chars")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .padding(4)
                    }
            }

            // Confidence slider
            HStack {
                Text("Confidence:")
                Slider(value: $confidence, in: 0...1, step: 0.1)
                Text("\(Int(confidence * 100))%")
                    .monospacedDigit()
                    .frame(width: 40)
            }

            // Related theses
            if !relatedTheses.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Related theses:")
                        .font(.subheadline)

                    ForEach(relatedTheses, id: \.id) { thesis in
                        Toggle(isOn: Binding(
                            get: { selectedThesisIds.contains(thesis.id ?? 0) },
                            set: { isSelected in
                                if isSelected {
                                    selectedThesisIds.insert(thesis.id ?? 0)
                                } else {
                                    selectedThesisIds.remove(thesis.id ?? 0)
                                }
                            }
                        )) {
                            Text("[\(thesis.direction.uppercased())] \(thesis.title)")
                                .font(.caption)
                        }
                    }
                }
            }

            Divider()

            // Verification checkbox
            Toggle(isOn: $verified) {
                Text("I have independently verified the facts behind this decision and accept full responsibility.")
                    .font(.caption)
                    .foregroundColor(verified ? .primary : .red)
            }

            // Buttons
            HStack {
                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Save Decision") {
                    saveDecision()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid || isSaving)
            }

            // Disclaimer
            Text(DailyBriefGenerator.disclaimer)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding()
        .frame(width: 500)
        .onAppear {
            loadRelatedTheses()
        }
    }

    private var isValid: Bool {
        !ticker.isEmpty &&
        !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        reasoning.count >= 20 &&
        verified
    }

    private func loadRelatedTheses() {
        Task {
            if !ticker.isEmpty {
                relatedTheses = (try? await coordinator.db.fetchActiveTheses(forTicker: ticker)) ?? []
            } else {
                relatedTheses = (try? await coordinator.db.fetchActiveTheses()) ?? []
            }
        }
    }

    private func saveDecision() {
        guard isValid else { return }
        isSaving = true

        Task {
            do {
                // Get portfolio snapshot
                let holdings = try await coordinator.db.fetchAllHoldings()
                let snapshot = try? JSONEncoder().encode(holdings)
                let snapshotString = snapshot.flatMap { String(data: $0, encoding: .utf8) }

                var decision = Decision.create(
                    ticker: ticker,
                    action: action,
                    amount: Double(amount),
                    priceAtDecision: Double(price),
                    reasoning: reasoning,
                    confidence: confidence,
                    relatedThesisIds: selectedThesisIds.isEmpty ? nil : Array(selectedThesisIds),
                    portfolioSnapshot: snapshotString
                )

                _ = try await coordinator.db.insertDecision(&decision)
                dismiss()
            } catch {
                print("DecisionEntryView: Failed to save decision: \(error)")
            }
            isSaving = false
        }
    }
}
