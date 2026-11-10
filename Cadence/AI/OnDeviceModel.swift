import Foundation
import FoundationModels

/// Apple's on-device model — free, private, no key, no network call. The only AI tier in the
/// app, tried everywhere an AI feature exists; `LocalTaskParser`'s deterministic fallback still
/// covers task capture on hardware where this isn't available.
enum OnDeviceModel {
    enum Availability {
        case available
        case unavailable(String)
    }

    static var availability: Availability {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(.deviceNotEligible):
            return .unavailable("This device can't run Apple's on-device model.")
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable("Turn on Apple Intelligence in Settings to use the on-device model.")
        case .unavailable(.modelNotReady):
            return .unavailable("The on-device model is still downloading. Try again shortly.")
        case .unavailable:
            return .unavailable("The on-device model isn't available right now.")
        }
    }

    static var isAvailable: Bool {
        if case .available = availability { return true }
        return false
    }

    enum ModelError: LocalizedError {
        case unavailable(String)
        case generationFailed(String)

        var errorDescription: String? {
            switch self {
            case .unavailable(let reason): reason
            case .generationFailed(let reason): reason
            }
        }
    }

    /// One-shot structured generation. A fresh session per call — nothing here is a multi-turn
    /// conversation, so there's no reason to keep a session (or its transcript) alive between calls.
    ///
    /// Bounded by `timeout`: with no network the model has been seen to stall rather than fail,
    /// and every caller shows a spinner in place of its action button until this returns — so an
    /// unbounded wait meant a task literally couldn't be added offline. Timing out throws, and
    /// every caller already falls back to its deterministic on-device path on a throw.
    static func respond<Content: Generable & Sendable>(
        instructions: String,
        prompt: String,
        as type: Content.Type,
        timeout: Duration = .seconds(8)
    ) async throws -> Content {
        guard case .available = availability else {
            guard case .unavailable(let reason) = availability else { fatalError("unreachable") }
            throw ModelError.unavailable(reason)
        }

        return try await withThrowingTaskGroup(of: Content.self) { group in
            group.addTask {
                let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: instructions)
                do {
                    return try await session.respond(to: prompt, generating: Content.self).content
                } catch let error as LanguageModelSession.GenerationError {
                    throw ModelError.generationFailed(error.errorDescription ?? "The on-device model couldn't answer that.")
                }
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw ModelError.generationFailed("The on-device model took too long, so Cadence used its offline parser instead.")
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else {
                throw ModelError.generationFailed("The on-device model couldn't answer that.")
            }
            return first
        }
    }
}
