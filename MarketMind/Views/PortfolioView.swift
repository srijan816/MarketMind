//
//  PortfolioView.swift
//  MarketMind
//
//  Portfolio holdings display and management
//

import SwiftUI

struct PortfolioView: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var holdings: [Holding] = []
    @State private var prices: [String: PriceHistory] = [:]
    @State private var showAddHolding: Bool = false
    @State private var showImport: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Summary
            if !holdings.isEmpty {
                portfolioSummary
            }

            // Actions
            HStack {
                Text("Holdings")
                    .font(.headline)
                Spacer()
                Button("Import") { showImport = true }
                    .buttonStyle(.bordered)
                Button("Add") { showAddHolding = true }
                    .buttonStyle(.bordered)
            }

            // Holdings list
            if holdings.isEmpty {
                ContentUnavailableView(
                    "No Holdings",
                    systemImage: "chart.pie",
                    description: Text("Add your portfolio holdings to enable personalized prompts and briefs.")
                )
            } else {
                ForEach(holdings, id: \.id) { holding in
                    HoldingRow(holding: holding, price: prices[holding.ticker])
                }
            }
        }
        .task {
            await loadData()
        }
        .sheet(isPresented: $showAddHolding) {
            AddHoldingView(onSave: {
                Task { await loadData() }
            })
            .environment(coordinator)
        }
        .sheet(isPresented: $showImport) {
            ImportHoldingsView(onImport: {
                Task { await loadData() }
            })
            .environment(coordinator)
        }
    }

    private var portfolioSummary: some View {
        let metrics = calculateMetrics()

        return GroupBox("Portfolio Summary") {
            HStack(spacing: 20) {
                VStack {
                    Text("$\(String(format: "%.0f", metrics.totalValue))")
                        .font(.title3)
                        .fontWeight(.semibold)
                    Text("Total Value")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                VStack {
                    Text("\(String(format: "%+.1f%%", metrics.totalReturn))")
                        .font(.title3)
                        .fontWeight(.semibold)
                        .foregroundColor(metrics.totalReturn >= 0 ? .green : .red)
                    Text("Total Return")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                VStack {
                    Text("\(holdings.count)")
                        .font(.title3)
                        .fontWeight(.semibold)
                    Text("Positions")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func calculateMetrics() -> (totalValue: Double, totalCost: Double, totalReturn: Double) {
        var totalValue: Double = 0
        var totalCost: Double = 0

        for holding in holdings {
            let currentPrice = prices[holding.ticker]?.closePrice ?? holding.costBasisPerShare
            totalValue += holding.shares * currentPrice
            totalCost += holding.shares * holding.costBasisPerShare
        }

        let totalReturn = totalCost > 0 ? ((totalValue - totalCost) / totalCost) * 100 : 0
        return (totalValue, totalCost, totalReturn)
    }

    private func loadData() async {
        holdings = (try? await coordinator.db.fetchAllHoldings()) ?? []
        prices = (try? await coordinator.db.fetchLatestPrices()) ?? [:]
    }
}

struct HoldingRow: View {
    let holding: Holding
    let price: PriceHistory?

    var body: some View {
        let currentPrice = price?.closePrice ?? holding.costBasisPerShare
        let currentValue = holding.currentValue(at: currentPrice)
        let gainLossPct = holding.gainLossPercent(at: currentPrice)

        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(holding.ticker)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("\(formatShares(holding.shares)) shares")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("$\(String(format: "%.0f", currentValue))")
                    .font(.subheadline)
                    .fontWeight(.medium)
                HStack(spacing: 4) {
                    Text("\(String(format: "%+.1f%%", gainLossPct))")
                        .font(.caption)
                        .foregroundColor(gainLossPct >= 0 ? .green : .red)
                    if let change = price?.changePct {
                        Text("(\(String(format: "%+.1f%%", change)) today)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
    }

    private func formatShares(_ shares: Double) -> String {
        if shares == Double(Int(shares)) {
            return String(Int(shares))
        }
        return String(format: "%.2f", shares)
    }
}

struct AddHoldingView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    let onSave: () -> Void

    @State private var ticker: String = ""
    @State private var shares: String = ""
    @State private var costBasis: String = ""
    @State private var accountType: Holding.AccountType = .taxable

    var body: some View {
        VStack(spacing: 16) {
            Text("Add Holding")
                .font(.headline)

            TextField("Ticker (e.g., AAPL)", text: $ticker)
                .textFieldStyle(.roundedBorder)
                .textCase(.uppercase)

            TextField("Shares", text: $shares)
                .textFieldStyle(.roundedBorder)

            TextField("Cost Basis per Share", text: $costBasis)
                .textFieldStyle(.roundedBorder)

            Picker("Account Type", selection: $accountType) {
                ForEach(Holding.AccountType.allCases, id: \.self) { type in
                    Text(type.rawValue.capitalized).tag(type)
                }
            }

            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Save") { saveHolding() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!isValid)
            }
        }
        .padding()
        .frame(width: 300)
    }

    private var isValid: Bool {
        !ticker.isEmpty &&
        Double(shares) != nil &&
        Double(costBasis) != nil
    }

    private func saveHolding() {
        guard let sharesValue = Double(shares),
              let costBasisValue = Double(costBasis) else { return }

        Task {
            var holding = Holding.create(
                ticker: ticker,
                shares: sharesValue,
                costBasisPerShare: costBasisValue,
                accountType: accountType
            )
            _ = try? await coordinator.db.insertHolding(&holding)
            onSave()
            dismiss()
        }
    }
}

struct ImportHoldingsView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    let onImport: () -> Void

    @State private var importText: String = ""
    @State private var importResult: String = ""

    var body: some View {
        VStack(spacing: 16) {
            Text("Import Holdings")
                .font(.headline)

            Text("Enter holdings in CSV format: TICKER, SHARES, COST_BASIS, ACCOUNT_TYPE")
                .font(.caption)
                .foregroundColor(.secondary)

            TextEditor(text: $importText)
                .frame(height: 150)
                .border(Color.secondary.opacity(0.3))

            Text("Example:\nAAPL, 50, 142.50, taxable\nNVDA, 25, 220.00, ira")
                .font(.caption2)
                .foregroundColor(.secondary)

            if !importResult.isEmpty {
                Text(importResult)
                    .font(.caption)
                    .foregroundColor(.green)
            }

            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Import") { performImport() }
                    .buttonStyle(.borderedProminent)
                    .disabled(importText.isEmpty)
            }
        }
        .padding()
        .frame(width: 400)
    }

    private func performImport() {
        Task {
            do {
                let count = try await coordinator.importHoldings(from: importText)
                importResult = "Successfully imported \(count) holdings"
                onImport()
                try? await Task.sleep(for: .seconds(2))
                dismiss()
            } catch {
                importResult = "Import failed: \(error.localizedDescription)"
            }
        }
    }
}
