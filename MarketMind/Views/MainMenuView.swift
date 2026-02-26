//
//  MainMenuView.swift
//  MarketMind
//
//  Main menu bar popover content
//

import SwiftUI
import AppKit

struct MainMenuView: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var selectedTab: MenuTab = .dashboard

    enum MenuTab: String, CaseIterable {
        case dashboard = "Dashboard"
        case vault = "Vault"
        case clipboards = "Clipboards"
        case context = "Context"
        case settings = "Settings"

        var icon: String {
            switch self {
            case .dashboard: return "square.grid.2x2"
            case .vault: return "archivebox"
            case .clipboards: return "clipboard"
            case .context: return "sparkle.magnifyingglass"
            case .settings: return "gearshape"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            headerView

            Divider()

            // Tab bar
            tabBar

            Divider()

            // Content
            ScrollView {
                contentView
                    .padding()
            }
            .frame(height: 400)

            Divider()

            // Footer
            footerView
        }
        .frame(width: 480)
        .sheet(isPresented: Binding(
            get: { coordinator.showDecisionSheet },
            set: { coordinator.showDecisionSheet = $0 }
        )) {
            DecisionEntryView()
                .environment(coordinator)
        }
        .sheet(isPresented: Binding(
            get: { coordinator.showSearchSheet },
            set: { coordinator.showSearchSheet = $0 }
        )) {
            ContextBuilderView()
                .environment(coordinator)
        }
    }

    // MARK: - Header

    private var headerView: some View {
        VStack(spacing: 4) {
            HStack {
                Text("MarketMind")
                    .font(.headline)

                Spacer()

                // Health indicators
                HStack(spacing: 4) {
                    Circle()
                        .fill(coordinator.ollamaHealthy ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                        .help(coordinator.ollamaHealthy ? "Ollama: Running" : "Ollama: Offline")

                    Circle()
                        .fill(coordinator.ttsReady ? Color.green : Color.red)
                        .frame(width: 8, height: 8)
                        .help("TTS: \(coordinator.ttsStatusLabel)")
                }

                Button("Exit") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundColor(.red)
            }

            Text("Capture once. Keep it immutable. Retrieve context instantly.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Tab Bar

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(MenuTab.allCases, id: \.self) { tab in
                Button {
                    selectedTab = tab
                } label: {
                    Image(systemName: tab.icon)
                        .foregroundColor(selectedTab == tab ? .accentColor : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderless)
                .help(tab.rawValue)
            }
        }
        .padding(.horizontal, 8)
    }

    // MARK: - Content

    @ViewBuilder
    private var contentView: some View {
        switch selectedTab {
        case .dashboard:
            DashboardView()
        case .vault:
            CaptureVaultView()
        case .clipboards:
            ClipboardAudioView()
        case .context:
            ContextBuilderView(showCloseButton: false, isCompact: true)
        case .settings:
            SettingsView()
        }
    }

    // MARK: - Footer

    private var footerView: some View {
        HStack {
            Text("Today: \(coordinator.todaysCaptureCount) captures")
                .font(.caption2)

            Spacer()

            Text(coordinator.captureStatusMessage)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
}

// MARK: - Dashboard View

struct DashboardView: View {
    @Environment(AppCoordinator.self) private var coordinator
    @State private var totalCaptures: Int = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox("Quick Actions") {
                VStack(alignment: .leading, spacing: 10) {
                    Text(coordinator.captureStatusMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack {
                        Button("Capture Selection (⌘⇧C)") {
                            Task { await coordinator.captureSelectionFromAnyApp() }
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Open Context Builder (⌘⇧Space)") {
                            coordinator.showSearchSheet = true
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            GroupBox("Vault Stats") {
                HStack(spacing: 20) {
                    StatItem(title: "Captures Today", value: "\(coordinator.todaysCaptureCount)")
                    StatItem(title: "Total Captures", value: "\(totalCaptures)")
                    StatItem(title: "Ollama", value: coordinator.ollamaHealthy ? "Online" : "Offline")
                }
            }

            GroupBox("Hotkeys") {
                VStack(alignment: .leading, spacing: 4) {
                    HotkeyRow(shortcut: "⌘⇧C", description: "Capture current selection")
                    HotkeyRow(shortcut: "⌘⇧Space", description: "Open context builder")
                    HotkeyRow(shortcut: "⌘⇧F", description: "Convert latest capture to audio")
                    HotkeyRow(shortcut: "⌘⇧S", description: "Open search panel")
                }
            }
        }
        .task {
            let all = (try? await coordinator.db.fetchRecentCaptures(limit: 5000)) ?? []
            totalCaptures = all.count
        }
    }
}

struct StatItem: View {
    let title: String
    let value: String

    var body: some View {
        VStack {
            Text(value)
                .font(.title2)
                .fontWeight(.semibold)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

struct HotkeyRow: View {
    let shortcut: String
    let description: String

    var body: some View {
        HStack {
            Text(shortcut)
                .font(.system(.caption, design: .monospaced))
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.2))
                .cornerRadius(4)
            Text(description)
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}
