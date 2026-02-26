//
//  SettingsView.swift
//  MarketMind
//
//  General-purpose settings
//

import SwiftUI
import AppKit

struct SettingsView: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var ollamaStatus: OllamaClient.ServerStatus?
    @State private var dbStats: [String: Int] = [:]
    @State private var selectedGenerationModel: String = OllamaClient.preferredModel
    @State private var selectedEmbeddingModel: String = OllamaClient.preferredEmbeddingModel
    @State private var synthesisProvider: String = "local"
    @State private var openAIKey: String = ""
    @State private var anthropicKey: String = ""
    @State private var googleAPIKey: String = ""
    @State private var saveMessage: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("Service Status") {
                VStack(alignment: .leading, spacing: 8) {
                    ServiceStatusRow(
                        name: "Ollama",
                        isRunning: coordinator.ollamaHealthy,
                        detail: ollamaStatus?.modelName
                    )
                    ServiceStatusRow(
                        name: "TTS",
                        isRunning: coordinator.ttsReady,
                        detail: coordinator.ttsStatusLabel
                    )
                }
            }

            GroupBox("Local Models (Installed via Ollama)") {
                VStack(alignment: .leading, spacing: 8) {
                    if coordinator.availableOllamaModels.isEmpty {
                        Text("No local models detected. Run `ollama list` and download models first.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Picker("Generation Model", selection: $selectedGenerationModel) {
                            ForEach(coordinator.availableOllamaModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .pickerStyle(.menu)

                        Picker("Embedding Model", selection: $selectedEmbeddingModel) {
                            ForEach(coordinator.availableOllamaModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .pickerStyle(.menu)
                    }

                    HStack {
                        Button("Refresh Models") {
                            Task {
                                await coordinator.refreshAvailableOllamaModels()
                            }
                        }
                        .buttonStyle(.bordered)

                        Button("Apply Models") {
                            Task {
                                await coordinator.setGenerationModel(selectedGenerationModel)
                                await coordinator.setEmbeddingModel(selectedEmbeddingModel)
                                saveMessage = "Local model preferences saved."
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(selectedGenerationModel.isEmpty || selectedEmbeddingModel.isEmpty)
                    }
                }
            }

            GroupBox("BYOK Synthesis") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Provider", selection: $synthesisProvider) {
                        Text("Local Only").tag("local")
                        Text("OpenAI").tag("openai")
                        Text("Anthropic").tag("anthropic")
                        Text("Google").tag("google")
                    }
                    .pickerStyle(.segmented)

                    SecureField("OpenAI API Key", text: $openAIKey)
                    SecureField("Anthropic API Key", text: $anthropicKey)
                    SecureField("Google API Key", text: $googleAPIKey)

                    Button("Save Provider Settings") {
                        Task {
                            await coordinator.setSynthesisProvider(synthesisProvider)
                            await coordinator.saveProviderKeys(
                                openAI: openAIKey,
                                anthropic: anthropicKey,
                                google: googleAPIKey
                            )
                            saveMessage = "Provider settings saved."
                        }
                    }
                    .buttonStyle(.bordered)

                    Text("Use your own keys for heavy remote synthesis tasks. Context retrieval remains local by default.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            GroupBox("Database") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(dbStats.keys.sorted()), id: \.self) { table in
                        HStack {
                            Text(formatTableName(table))
                                .font(.caption)
                            Spacer()
                            Text("\(dbStats[table] ?? 0) rows")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            if !saveMessage.isEmpty {
                Text(saveMessage)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            HStack {
                Spacer()
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.bordered)
            }
        }
        .task {
            await loadStatus()
        }
    }

    private func loadStatus() async {
        ollamaStatus = await coordinator.ollama.getStatus()
        dbStats = (try? await coordinator.db.getTableRowCounts()) ?? [:]
        selectedGenerationModel = coordinator.selectedGenerationModel
        selectedEmbeddingModel = coordinator.selectedEmbeddingModel
        synthesisProvider = coordinator.synthesisProviderRaw
        openAIKey = coordinator.openAIKey
        anthropicKey = coordinator.anthropicKey
        googleAPIKey = coordinator.googleAPIKey
    }

    private func formatTableName(_ name: String) -> String {
        name.replacingOccurrences(of: "_", with: " ").capitalized
    }
}

private struct ServiceStatusRow: View {
    let name: String
    let isRunning: Bool
    let detail: String?

    var body: some View {
        HStack {
            Circle()
                .fill(isRunning ? Color.green : Color.red)
                .frame(width: 8, height: 8)
            Text(name)
                .font(.caption)
            Spacer()
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text(isRunning ? "Running" : "Offline")
                .font(.caption)
                .foregroundColor(isRunning ? .green : .red)
        }
    }
}
