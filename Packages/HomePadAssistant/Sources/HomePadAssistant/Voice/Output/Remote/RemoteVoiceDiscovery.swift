import Foundation
import HomePadCore

/// Finds the text to speech model a server serves, from its OpenAI-shaped model
/// list. oMLX marks speech models with `model_type: "audio_tts"`; Kokoro exports
/// carry "kokoro" in the ID and omit the marker, so both shapes count. Speech to
/// text models never qualify, whatever else their ID looks like.
enum RemoteVoiceDiscovery {
    /// What a server's model list said about speech.
    enum Lookup: Equatable {
        /// The server's speech model, by ID.
        case model(String)
        /// The server answered, but serves no speech model.
        case noSpeechModel
        /// The server could not be asked: unreachable, or its key is missing or wrong.
        case unreachable(String)
    }

    /// Asks `GET {baseURL}/models` and reads the answer.
    static func lookup(baseURL: URL, apiKey: String?, transport: HTTPTransport) async -> Lookup {
        var headers: [String: String] = [:]
        if let apiKey, !apiKey.isEmpty { headers["Authorization"] = "Bearer \(apiKey)" }
        do {
            let data = try await transport.data(for: .get(baseURL.appending(path: "models"), headers: headers))
            guard let listing = try? JSONValue(data: data) else {
                return .unreachable("The server's model list could not be read.")
            }
            return speechModelID(in: listing).map(Lookup.model) ?? .noSpeechModel
        } catch {
            // A server with a key set turns every keyless request away; that is a
            // settings fix, not a missing model, so it reads differently.
            if case AssistantError.http(let status, _) = error, status == 401 || status == 403 {
                return .unreachable("The server asked for its API key. Save it under that provider's settings, then look again.")
            }
            return .unreachable("The server could not be reached.")
        }
    }

    /// The best speech model in a `/v1/models` listing, or nil.
    static func speechModelID(in listing: JSONValue) -> String? {
        guard let models = listing["data"]?.arrayValue else { return nil }
        var best: (id: String, score: Int)?
        for model in models {
            guard let id = model["id"]?.stringValue, !id.isEmpty else { continue }
            let type = model["model_type"]?.stringValue?.lowercased() ?? ""
            let lower = id.lowercased()
            if isSpeechToText(type: type, id: lower) { continue }
            // Kokoro wins when present: this path always sends Kokoro voice keys,
            // so another server's speech model cannot speak them.
            let score: Int
            if lower.contains("kokoro") || type.contains("kokoro") {
                score = 3
            } else if type.contains("tts") {
                score = 2
            } else if lower.contains("tts") {
                score = 1
            } else {
                continue
            }
            if best == nil || score > (best?.score ?? 0) { best = (id, score) }
        }
        return best?.id
    }

    /// Transcription and embedding models are never the voice, by marker or by name.
    private static func isSpeechToText(type: String, id: String) -> Bool {
        type.contains("stt") || type.contains("asr") || type.contains("transcri") || type.contains("whisper")
            || id.contains("whisper") || id.contains("-asr") || id.contains("transcribe")
    }
}