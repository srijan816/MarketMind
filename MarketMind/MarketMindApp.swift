//
//  MarketMindApp.swift
//  MarketMind
//
//  Personal Investment Intelligence for macOS
//

import SwiftUI

@main
struct MarketMindApp: App {

    @State private var coordinator = AppCoordinator()

    var body: some Scene {
        // Menu bar app
        MenuBarExtra {
            if coordinator.showOnboarding {
                OnboardingView()
                    .environment(coordinator)
            } else {
                MainMenuView()
                    .environment(coordinator)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: coordinator.isMonitoring
                    ? "chart.line.uptrend.xyaxis.circle.fill"
                    : "chart.line.uptrend.xyaxis.circle")
                Text(coordinator.statusText)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
            }
        }
        .menuBarExtraStyle(.window)

        // Settings window
        Settings {
            SettingsWindowView()
                .environment(coordinator)
        }
    }
}

// MARK: - Settings Window

struct SettingsWindowView: View {
    @Environment(AppCoordinator.self) private var coordinator

    var body: some View {
        TabView {
            GeneralSettingsView()
                .environment(coordinator)
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            ServicesSettingsView()
                .environment(coordinator)
                .tabItem {
                    Label("Services", systemImage: "cpu")
                }

            AboutView()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
        }
        .frame(width: 450, height: 300)
    }
}

struct GeneralSettingsView: View {
    @Environment(AppCoordinator.self) private var coordinator

    var body: some View {
        Form {
            Section {
                Toggle("Start monitoring on launch", isOn: .constant(true))
                Toggle("Show notifications", isOn: .constant(true))
            }

            Section("Hotkeys") {
                VStack(alignment: .leading, spacing: 8) {
                    HotkeySettingsRow(shortcut: "⌘⇧C", action: "Capture Selection")
                    HotkeySettingsRow(shortcut: "⌘⇧Space", action: "Context Builder")
                    HotkeySettingsRow(shortcut: "⌘⇧S", action: "Search")
                }
            }
        }
        .padding()
    }
}

struct HotkeySettingsRow: View {
    let shortcut: String
    let action: String

    var body: some View {
        HStack {
            Text(shortcut)
                .font(.system(.body, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.2))
                .cornerRadius(4)
            Text(action)
            Spacer()
        }
    }
}

struct ServicesSettingsView: View {
    @Environment(AppCoordinator.self) private var coordinator

    var body: some View {
        Form {
            Section("Ollama LLM") {
                HStack {
                    Text("Status")
                    Spacer()
                    Circle()
                        .fill(coordinator.ollamaHealthy ? Color.green : Color.red)
                        .frame(width: 10, height: 10)
                    Text(coordinator.ollamaHealthy ? "Running" : "Offline")
                }

                if !coordinator.ollamaHealthy {
                    Text("Run: ollama serve")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }

            Section("Synthesis") {
                Text("Use Settings in the menu bar popover to configure local model selection and BYOK providers.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
    }
}

struct AboutView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.line.uptrend.xyaxis.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(.accentColor)

            Text("MarketMind")
                .font(.title)
                .fontWeight(.bold)

            Text("Personal Knowledge Capture")
                .foregroundColor(.secondary)

            Text("Version 1.0")
                .font(.caption)
                .foregroundColor(.secondary)

            Divider()

            Text(DailyBriefGenerator.disclaimer)
                .font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
        }
        .padding()
    }
}
