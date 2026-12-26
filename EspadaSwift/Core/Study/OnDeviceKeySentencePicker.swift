#if ESPADA_BETA
import FoundationModels

/// Apple's on-device model only. Espada has no cloud AI, so this must never use the Private
/// Cloud Compute model the same framework offers.
struct OnDeviceKeySentencePicker: KeySentencePicking {
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    /// The permissive setting is needed: the default filter refuses Scripture's violent and
    /// sexual passages (Jue 19:25, 1 S 15:3). The answer is parsed as numbers and nothing else.
    func choose(instructions: String, prompt: String) async throws -> String {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions)
        // Room for four numbers: a cut answer could read as a different sentence number.
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 24)
        return try await session.respond(to: prompt, options: options).content
    }
}
#endif
