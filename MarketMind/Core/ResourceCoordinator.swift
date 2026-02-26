//
//  ResourceCoordinator.swift
//  MarketMind
//
//  Memory/service arbitration between Ollama and Chatterbox
//  On 16GB M4 Mini, these services should not run simultaneously under heavy load
//

import Foundation

actor ResourceCoordinator {

    enum ActiveService: Sendable {
        case none
        case ollama
        case chatterbox
    }

    private(set) var activeService: ActiveService = .none
    private var waiters: [CheckedContinuation<Bool, Never>] = []

    /// Acquire exclusive access to Ollama
    /// Returns true if acquired, false if another service is active
    func acquireOllama() async -> Bool {
        if activeService == .chatterbox {
            // Wait for chatterbox to finish or timeout
            let acquired = await waitForRelease(timeout: 60)
            if !acquired { return false }
        }
        activeService = .ollama
        return true
    }

    /// Acquire exclusive access to Chatterbox TTS
    /// Returns true if acquired, false if another service is active
    func acquireChatterbox() async -> Bool {
        if activeService == .ollama {
            // Wait for ollama to finish or timeout
            let acquired = await waitForRelease(timeout: 120)
            if !acquired { return false }
        }
        activeService = .chatterbox
        return true
    }

    /// Release the currently active service
    func release() {
        activeService = .none
        // Resume any waiters
        let currentWaiters = waiters
        waiters.removeAll()
        for waiter in currentWaiters {
            waiter.resume(returning: true)
        }
    }

    /// Check if any service is currently active
    var isServiceActive: Bool {
        activeService != .none
    }

    /// Get the currently active service name
    var activeServiceName: String {
        switch activeService {
        case .none: return "None"
        case .ollama: return "Ollama LLM"
        case .chatterbox: return "Chatterbox TTS"
        }
    }

    private func waitForRelease(timeout: TimeInterval) async -> Bool {
        await withCheckedContinuation { continuation in
            waiters.append(continuation)

            // Set up timeout
            Task {
                try? await Task.sleep(for: .seconds(timeout))
                // If still waiting, resume with false
                if let index = waiters.firstIndex(where: { $0 == continuation }) {
                    waiters.remove(at: index)
                    continuation.resume(returning: false)
                }
            }
        }
    }
}

// Extension for checking continuation equality
extension CheckedContinuation: @retroactive Equatable where T == Bool, E == Never {
    public static func == (lhs: CheckedContinuation<T, E>, rhs: CheckedContinuation<T, E>) -> Bool {
        // Use object identity for continuations stored in arrays
        withUnsafePointer(to: lhs) { lhsPtr in
            withUnsafePointer(to: rhs) { rhsPtr in
                lhsPtr == rhsPtr
            }
        }
    }
}
