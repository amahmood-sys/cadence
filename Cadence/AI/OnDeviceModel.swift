import Foundation
import FoundationModels

/// Apple's on-device model — free, private, no key, no network call. Tried before the
/// DeepSeek client everywhere an AI feature exists, so every user gets working AI with zero
/// setup on eligible hardware; `LocalTaskParser`'s deterministic fallback still covers the rest.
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
    static func respond<Content: Generable>(
        instructions: String,
        prompt: String,
        as type: Content.Type
    ) async throws -> Content {
        guard case .available = availability else {
            guard case .unavailable(let reason) = availability else { fatalError("unreachable") }
            throw ModelError.unavailable(reason)
        }

        let session = LanguageModelSession(model: SystemLanguageModel.default, instructions: instructions)
        do {
            let response = try await session.respond(to: prompt, generating: Content.self)
            return response.content
        } catch let error as LanguageModelSession.GenerationError {
            throw ModelError.generationFailed(error.errorDescription ?? "The on-device model couldn't answer that.")
        }
    }
}
