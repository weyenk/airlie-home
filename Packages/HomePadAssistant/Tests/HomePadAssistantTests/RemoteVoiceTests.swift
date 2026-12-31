import Foundation
import HomePadCore
import Testing
@testable import HomePadAssistant

/// The server voice's request shape and the speech model discovery on a server's
/// model list. No network: discovery parsing takes the listing as data.
@Suite struct RemoteVoiceTests {
    @MainActor @Test func speechRequestCarriesModelVoiceAndSpeed() {
        let body = RemoteSpeechOutput.body(text: "Hello.", model: "kokoro", voiceKey: "af_heart", speed: 1.15)
        #expect(body["model"]?.stringValue == "kokoro")
        #expect(body["voice"]?.stringValue == "af_heart")
        #expect(body["input"]?.stringValue == "Hello.")
        // Float 1.15 widens to 1.149999976158142 on the wire; the server reads it as 1.15.
        #expect(abs((body["speed"]?.doubleValue ?? 0) - 1.15) < 0.001)
        #expect(body["response_format"]?.stringValue == "mp3")
        #expect(body["instructions"] == nil, "instructions are OpenAI's field, not a Kokoro server's")
    }

    @Test func kokoroVoiceKeysMatchWhatServersExpect() {
        // oMLX reads a Kokoro voice as <lang><gender>_<name>; the Natural voices
        // already use exactly that scheme.
        for voice in NaturalVoice.allCases {
            #expect(voice.fileKey.range(of: "^[abefhijpz][fm]_", options: .regularExpression) != nil,
                    "\(voice.fileKey) is not a Kokoro voice key")
        }
    }

    @Test func discoveryFindsKokoroByItsNameWhenUnmarked() {
        let listing: JSONValue = ["data": [
            ["id": "mlx-community/Qwen3-4B-Instruct-2507-4bit", "model_type": "qwen3"],
            ["id": "mlx-community/Kokoro-82M-bf16"],
        ]]
        #expect(RemoteVoiceDiscovery.speechModelID(in: listing) == "mlx-community/Kokoro-82M-bf16")
    }

    @Test func discoveryPrefersKokoroBecauseOnlyItsVoicesAreSent() {
        // The request always carries a Kokoro voice key, so a Kokoro model wins
        // over another server's speech model even when that one is marked.
        let listing: JSONValue = ["data": [
            ["id": "macos-say", "model_type": "audio_tts"],
            ["id": "voice-model-export", "model_type": "kokoro"],
        ]]
        #expect(RemoteVoiceDiscovery.speechModelID(in: listing) == "voice-model-export")
        let markedOnly: JSONValue = ["data": [
            ["id": "gpt-4o-mini-tts"],
            ["id": "macos-say", "model_type": "audio_tts"],
        ]]
        #expect(RemoteVoiceDiscovery.speechModelID(in: markedOnly) == "macos-say")
    }

    @Test func discoverySkipsSpeechToTextAndNonSpeech() {
        let listing: JSONValue = ["data": [
            ["id": "whisper-large-v3", "model_type": "audio_stt"],
            ["id": "vibevoice-asr"],
            ["id": "embeddinggemma-2", "model_type": "embedding"],
            ["id": "qwen3-32b", "model_type": "qwen3"],
        ]]
        #expect(RemoteVoiceDiscovery.speechModelID(in: listing) == nil)
        #expect(RemoteVoiceDiscovery.speechModelID(in: ["data": []]) == nil)
        #expect(RemoteVoiceDiscovery.speechModelID(in: [:]) == nil)
    }

    @Test func lookupAsksTheModelListWithTheProvidersKey() async {
        let transport = MockTransport(body: #"{"data":[{"id":"mlx-community/Kokoro-82M-bf16"}]}"#)
        let result = await RemoteVoiceDiscovery.lookup(
            baseURL: URL(string: "https://example.com/v1")!, apiKey: "omlx-key", transport: transport
        )
        #expect(result == .model("mlx-community/Kokoro-82M-bf16"))
        #expect(transport.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer omlx-key")
    }

    @Test func lookupReadsAMissingKeyAsAnUnreachableServer() async {
        let result = await RemoteVoiceDiscovery.lookup(
            baseURL: URL(string: "https://example.com/v1")!, apiKey: nil, transport: KeylessTransport()
        )
        if case .unreachable(let message) = result {
            #expect(message.localizedCaseInsensitiveContains("api key"))
        } else {
            #expect(Bool(false), "a 401 must read as unreachable, got \(result)")
        }
    }
}

/// A transport that turns every request away the way a server with a key set does.
private struct KeylessTransport: HTTPTransport {
    func lines(for request: URLRequest) async throws -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { $0.finish(throwing: AssistantError.http(status: 401, message: "API key required")) }
    }

    func data(for request: URLRequest) async throws -> Data {
        throw AssistantError.http(status: 401, message: "API key required")
    }
}