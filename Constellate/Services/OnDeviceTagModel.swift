import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device language model, when this iPhone has Apple Intelligence turned on.
/// It runs entirely on the phone: free, private and offline.
enum OnDeviceTagModel {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability {
            return true
        }
        #endif
        return false
    }

    /// The model's plain-text reply, or nil when no model is available.
    static func reply(instructions: String, prompt: String) async throws -> String? {
        #if canImport(FoundationModels)
        guard isAvailable else { return nil }
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: prompt)
        return response.content
        #else
        return nil
        #endif
    }
}
