import AVFoundation
import Foundation
import HomePadCore

/// Reads text with a server's text to speech (`/audio/speech`, the OpenAI shape):
/// the Natural Kokoro voice computed on a machine you run instead of the device's
/// GPU. A Kokoro voice key (`af_heart`) names the voice and the speaking rate is
/// the server's `speed`. Only providers that serve a speech model get here; the
/// server needs no key of its own unless you gave its provider one.
@MainActor
final class RemoteSpeechOutput: NSObject, SpeechOutput {
    private let baseURL: URL
    private let apiKey: String?
    private let model: String
    private let voiceKey: String
    private let speed: Float
    private let transport: HTTPTransport
    private var player: AVAudioPlayer?
    private var finished: CheckedContinuation<Void, Never>?

    init(baseURL: URL, apiKey: String?, model: String, voiceKey: String, speed: Float,
         transport: HTTPTransport = URLSessionTransport()) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.voiceKey = voiceKey
        self.speed = speed
        self.transport = transport
    }

    /// The request body, separate for testing. No `instructions`: that field is
    /// OpenAI's, and Kokoro servers do not take it.
    static func body(text: String, model: String, voiceKey: String, speed: Float) -> JSONValue {
        [
            "model": .string(model), "voice": .string(voiceKey), "input": .string(text),
            "speed": .number(Double(speed)), "response_format": .string("mp3"),
        ]
    }

    func speak(_ text: String) async throws {
        var headers: [String: String] = [:]
        if let apiKey, !apiKey.isEmpty { headers["Authorization"] = "Bearer \(apiKey)" }
        var request = URLRequest.jsonPost(baseURL.appending(path: "audio/speech"),
                                          body: Self.body(text: text, model: model, voiceKey: voiceKey, speed: speed),
                                          headers: headers)
        request.setValue("audio/mpeg", forHTTPHeaderField: "Accept")
        let audio = try await transport.data(for: request)
        try Task.checkCancellation()
        let player = try AVAudioPlayer(data: audio)
        player.delegate = self
        self.player = player
        await withCheckedContinuation { continuation in
            finished = continuation
            if !player.play() { finish() }
        }
    }

    func stop() {
        player?.stop()
        finish()
    }

    private func finish() {
        player = nil
        finished?.resume()
        finished = nil
    }
}

extension RemoteSpeechOutput: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finish() }
    }
}