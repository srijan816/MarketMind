//
//  OnboardingView.swift
//  MarketMind
//
//  First-run setup wizard
//

import SwiftUI

struct OnboardingView: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var currentStep: OnboardingStep = .welcome

    enum OnboardingStep: Int, CaseIterable {
        case welcome
        case permissions
        case services
        case profile
        case portfolio
        case complete

        var title: String {
            switch self {
            case .welcome: return "Welcome to MarketMind"
            case .permissions: return "Permissions"
            case .services: return "Services"
            case .profile: return "Your Profile"
            case .portfolio: return "Portfolio"
            case .complete: return "You're All Set"
            }
        }
    }

    var body: some View {
        VStack(spacing: 20) {
            // Progress indicator
            HStack(spacing: 4) {
                ForEach(OnboardingStep.allCases, id: \.self) { step in
                    Circle()
                        .fill(step.rawValue <= currentStep.rawValue ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
            }

            // Title
            Text(currentStep.title)
                .font(.title2)
                .fontWeight(.bold)

            Divider()

            // Content
            stepContent

            Spacer()

            // Navigation
            HStack {
                if currentStep != .welcome {
                    Button("Back") {
                        withAnimation {
                            currentStep = OnboardingStep(rawValue: currentStep.rawValue - 1) ?? .welcome
                        }
                    }
                }

                Spacer()

                Button(currentStep == .complete ? "Get Started" : "Continue") {
                    if currentStep == .complete {
                        Task {
                            await coordinator.completeOnboarding()
                        }
                    } else {
                        withAnimation {
                            currentStep = OnboardingStep(rawValue: currentStep.rawValue + 1) ?? .complete
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(30)
        .frame(width: 500, height: 450)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch currentStep {
        case .welcome:
            WelcomeStep()
        case .permissions:
            PermissionsStep()
        case .services:
            ServicesStep()
                .environment(coordinator)
        case .profile:
            ProfileStep()
                .environment(coordinator)
        case .portfolio:
            PortfolioStep()
                .environment(coordinator)
        case .complete:
            CompleteStep()
        }
    }
}

struct WelcomeStep: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "chart.line.uptrend.xyaxis.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(.accentColor)

            Text("MarketMind is your private investment research radar.")
                .font(.headline)
                .multilineTextAlignment(.center)

            Text("Everything stays on this Mac. No cloud. No subscriptions. Zero ongoing cost.")
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                FeatureRow(icon: "doc.on.clipboard", text: "Captures research from LLM chats")
                FeatureRow(icon: "brain", text: "Processes with local AI (Ollama)")
                FeatureRow(icon: "waveform", text: "Generates audio briefs (Chatterbox)")
                FeatureRow(icon: "checkmark.circle", text: "Tracks decisions with outcome reviews")
            }
        }
    }
}

struct FeatureRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack {
            Image(systemName: icon)
                .frame(width: 24)
                .foregroundColor(.accentColor)
            Text(text)
                .font(.caption)
        }
    }
}

struct PermissionsStep: View {
    @State private var accessibilityGranted: Bool = false

    var body: some View {
        VStack(spacing: 16) {
            Text("MarketMind needs a few permissions to work properly.")
                .foregroundColor(.secondary)

            GroupBox {
                HStack {
                    Image(systemName: "keyboard")
                        .frame(width: 30)
                    VStack(alignment: .leading) {
                        Text("Accessibility")
                            .fontWeight(.medium)
                        Text("Required for global hotkeys")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if accessibilityGranted {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                    } else {
                        Button("Grant") {
                            HotkeyManager.requestAccessibilityPermissions()
                            // Check again after a moment
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                                accessibilityGranted = HotkeyManager.checkAccessibilityPermissions()
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }

            GroupBox {
                HStack {
                    Image(systemName: "globe")
                        .frame(width: 30)
                    VStack(alignment: .leading) {
                        Text("Automation")
                            .fontWeight(.medium)
                        Text("Detects which LLM tab is active")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Text("Prompted when needed")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Text("You can change these in System Settings → Privacy & Security")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .onAppear {
            accessibilityGranted = HotkeyManager.checkAccessibilityPermissions()
        }
    }
}

struct ServicesStep: View {
    @Environment(AppCoordinator.self) private var coordinator

    var body: some View {
        VStack(spacing: 16) {
            Text("Check that the local services are running.")
                .foregroundColor(.secondary)

            GroupBox {
                HStack {
                    Image(systemName: "cpu")
                        .frame(width: 30)
                    VStack(alignment: .leading) {
                        Text("Ollama (Local LLM)")
                            .fontWeight(.medium)
                        Text(OllamaClient.preferredModel)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Circle()
                        .fill(coordinator.ollamaHealthy ? Color.green : Color.red)
                        .frame(width: 12, height: 12)
                    Text(coordinator.ollamaHealthy ? "Running" : "Offline")
                        .font(.caption)
                }
            }

            if !coordinator.ollamaHealthy {
                Text("Run: ollama serve && ollama pull \(OllamaClient.preferredModel)")
                    .font(.caption2)
                    .foregroundColor(.orange)
            }

            GroupBox {
                HStack {
                    Image(systemName: "waveform")
                        .frame(width: 30)
                    VStack(alignment: .leading) {
                        Text("Chatterbox TTS")
                            .fontWeight(.medium)
                        Text("Text-to-speech server")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Circle()
                        .fill(coordinator.ttsReady ? Color.green : Color.red)
                        .frame(width: 12, height: 12)
                    Text(coordinator.ttsStatusLabel)
                        .font(.caption)
                }
            }

            if !coordinator.ttsReady {
                Text("Start Chatterbox to use predefined or cloned voices. macOS system voice is used as fallback when available.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }
}

struct ProfileStep: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var riskTolerance: UserProfile.RiskTolerance = .moderate
    @State private var horizon: UserProfile.InvestmentHorizon = .longTerm
    @State private var goals: String = ""
    @State private var constraints: String = ""

    var body: some View {
        VStack(spacing: 16) {
            Text("Tell us about your investment style.")
                .foregroundColor(.secondary)

            Picker("Risk Tolerance", selection: $riskTolerance) {
                ForEach(UserProfile.RiskTolerance.allCases, id: \.self) { level in
                    Text(level.rawValue.capitalized).tag(level)
                }
            }

            Picker("Investment Horizon", selection: $horizon) {
                ForEach(UserProfile.InvestmentHorizon.allCases, id: \.self) { h in
                    Text(h.description).tag(h)
                }
            }

            TextField("Goals (e.g., retirement, college fund)", text: $goals)
                .textFieldStyle(.roundedBorder)

            TextField("Constraints (e.g., no tobacco, ESG only)", text: $constraints)
                .textFieldStyle(.roundedBorder)
        }
        .onDisappear {
            saveProfile()
        }
    }

    private func saveProfile() {
        Task {
            var profile = UserProfile.createDefault()
            profile.riskTolerance = riskTolerance.rawValue
            profile.investmentHorizon = horizon.rawValue
            profile.goals = goals.isEmpty ? nil : goals
            profile.constraints = constraints.isEmpty ? nil : constraints
            try? await coordinator.db.saveUserProfile(profile)
        }
    }
}

struct PortfolioStep: View {
    @Environment(AppCoordinator.self) private var coordinator

    @State private var importText: String = ""
    @State private var importResult: String = ""

    var body: some View {
        VStack(spacing: 16) {
            Text("Add your current holdings (optional).")
                .foregroundColor(.secondary)

            Text("Format: TICKER, SHARES, COST_BASIS, ACCOUNT")
                .font(.caption)
                .foregroundColor(.secondary)

            TextEditor(text: $importText)
                .frame(height: 120)
                .border(Color.secondary.opacity(0.3))

            Text("Example:\nAAPL, 50, 142.50, taxable\nVTI, 100, 210.00, ira")
                .font(.caption2)
                .foregroundColor(.secondary)

            if !importResult.isEmpty {
                Text(importResult)
                    .font(.caption)
                    .foregroundColor(.green)
            }

            Button("Import Holdings") {
                Task {
                    do {
                        let count = try await coordinator.importHoldings(from: importText)
                        importResult = "Imported \(count) holdings"
                    } catch {
                        importResult = "Error: \(error.localizedDescription)"
                    }
                }
            }
            .disabled(importText.isEmpty)
        }
    }
}

struct CompleteStep: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 60))
                .foregroundColor(.green)

            Text("You're ready to go!")
                .font(.headline)

            VStack(alignment: .leading, spacing: 8) {
                HotkeyRow(shortcut: "⌘⇧Space", description: "Copy your next research prompt")
                HotkeyRow(shortcut: "⌘⇧D", description: "Record a decision")
                HotkeyRow(shortcut: "⌘⇧B", description: "Generate a brief now")
            }

            Divider()

            Text(DailyBriefGenerator.disclaimer)
                .font(.caption2)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
    }
}
