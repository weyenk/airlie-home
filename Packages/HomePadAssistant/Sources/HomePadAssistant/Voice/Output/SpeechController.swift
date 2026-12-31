import Foundation
import HomePadCore
import Observation

/// Speaks answer sentences one after another as they stream in, and can be
/// stopped at once. The Apple voice has its own system audio session. The
/// Natural and cloud voices play through Airlie Home's, so they claim `.playback`.
@MainActor
@Observable
final class SpeechController {
    private(set) var isSpeaking = false
    /// The sentence being spoken, used to ignore Airlie Home's own voice when listening for "stop".
    private(set) var currentSentence = ""

    @ObservationIgnored private var queue: [String] = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var active: (any SpeechOutput)?
    @ObservationIgnored private let system = SystemSpeechOutput()
    /// The Natural voice's model file. Downloads only once that voice is chosen.
    @ObservationIgnored let naturalModel = NaturalVoiceModel()
    @ObservationIgnored private let kokoro = KokoroEngine()
    @ObservationIgnored private lazy var natural = NaturalSpeechOutput(engine: kokoro)
    /// True once Kokoro is loaded and warmed up. Until then the Apple voice speaks.
    private(set) var isNaturalLoaded = false
    @ObservationIgnored private var naturalLoad: Task<Void, Never>?
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let audioSession: AudioSessionCoordinator
    /// OpenAI address and key when OpenAI voices are chosen and a key exists.
    @ObservationIgnored private let cloudCredentials: @MainActor () -> (URL, String)?
    /// The server voice's provider address and key; a local server may have none.
    @ObservationIgnored private let remoteCredentials: @MainActor () -> (URL, String?)?
    private static let owner = "assistant.speech"

    /// Where the server's speech model stands while Natural runs on a server.
    enum RemoteVoiceState: Equatable {
        /// No provider chosen, or nothing looked up yet.
        case idle
        case checking
        case found(String)
        /// The server serves no speech model.
        case none
        /// The server could not be asked, with the reason for the status line.
        case unreachable(String)
    }

    /// The server's speech model, for the Settings status line and the router.
    private(set) var remoteVoiceState: RemoteVoiceState = .idle
    @ObservationIgnored private var remoteLookup: Task<Void, Never>?

    init(settings: SettingsStore, audioSession: AudioSessionCoordinator,
         cloudCredentials: @escaping @MainActor () -> (URL, String)?,
         remoteCredentials: @escaping @MainActor () -> (URL, String?)?) {
        self.settings = settings
        self.audioSession = audioSession
        self.cloudCredentials = cloudCredentials
        self.remoteCredentials = remoteCredentials
    }

    /// Resolves the server's speech model: a hand-typed ID wins, else the server's
    /// model list is asked once. The answer needs a network round trip, so Settings
    /// calls this when the toggle, provider or model field changes.
    func refreshRemoteVoiceModel() {
        guard let (url, key) = remoteCredentials() else {
            remoteVoiceState = .idle
            return
        }
        let typed = settings[AssistantSettings.voiceServerModel].trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty {
            remoteVoiceState = .found(typed)
            return
        }
        guard remoteLookup == nil else { return }
        remoteVoiceState = .checking
        remoteLookup = Task { [weak self] in
            let result = await RemoteVoiceDiscovery.lookup(baseURL: url, apiKey: key, transport: URLSessionTransport())
            guard let self, !Task.isCancelled else { return }
            self.remoteLookup = nil
            switch result {
            case .model(let id): self.remoteVoiceState = .found(id)
            case .noSpeechModel: self.remoteVoiceState = .none
            case .unreachable(let message): self.remoteVoiceState = .unreachable(message)
            }
        }
    }

    /// The chosen server changed: forget its model and look again.
    func remoteProviderChanged() {
        remoteLookup?.cancel()
        remoteLookup = nil
        refreshRemoteVoiceModel()
    }

    /// Queues a sentence. Answer Markdown (the bold key facts) is dropped, so no voice reads asterisks.
    func enqueue(_ text: String) {
        let trimmed = AnswerMarkdown.plain(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        queue.append(trimmed)
        // The Natural voice starts on each sentence as it arrives, so it is ready
        // by the time the one before it has been spoken.
        naturalIfReady()?.prepare(trimmed)
        guard worker == nil else { return }
        // Speaking from the moment a sentence is queued. Set only once the task
        // ran, a one-sentence answer looked silent to the caller, which then
        // listened for a follow-up and stopped the answer before it was said.
        isSpeaking = true
        worker = Task { [weak self] in await self?.drain() }
    }

    /// Stops talking now and drops anything queued.
    func stop() {
        queue.removeAll()
        worker?.cancel()
        active?.stop()
        // Sentences made ahead of time are dropped too.
        if isNaturalLoaded { natural.stop() }
    }

    /// Waits until everything queued has been spoken or stopped.
    func waitUntilDone() async {
        await worker?.value
    }

    private func drain() async {
        isSpeaking = true
        var claimed = false
        while !queue.isEmpty, !Task.isCancelled {
            let sentence = queue.removeFirst()
            currentSentence = sentence
            let output = makeOutput()
            if output !== system, !claimed {
                audioSession.claim(.playback, owner: Self.owner)
                claimed = true
            }
            AssistantTrace.trace.log("speaking with \(output === system ? "the Apple voice" : "Airlie Home's audio"): \"\(sentence)\"")
            active = output
            do {
                try await output.speak(sentence)
            } catch {
                // A cloud voice failure falls back to the on-device voice for this sentence.
                if output !== system, !Task.isCancelled { try? await system.speak(sentence) }
            }
        }
        active = nil
        currentSentence = ""
        isSpeaking = false
        if claimed { audioSession.release(owner: Self.owner) }
        AssistantTrace.trace.log("speaking done")
        worker = nil
    }

    /// Downloads and loads the Natural voice when it is chosen. Safe to call often.
    /// The simulator has no GPU for it and keeps the Apple voice.
    func prepareNaturalVoice() {
        #if !targetEnvironment(simulator)
        // On a server, the voice never loads here: no download, no GPU, no crash.
        guard settings[AssistantSettings.voiceEngine] == .natural,
              !settings[AssistantSettings.voiceServerOn],
              !isNaturalLoaded, naturalLoad == nil else { return }
        naturalModel.onReady = { [weak self] in self?.prepareNaturalVoice() }
        guard naturalModel.state == .ready else {
            // A load that crashed the app leaves this device alone: the Apple
            // voice speaks, and Settings offers another try.
            if naturalModel.state != .crashed { naturalModel.downloadIfNeeded() }
            return
        }
        let modelURL = naturalModel.fileURL
        // The marker survives a crash mid-load, so the next launch knows this
        // device could not run the model instead of crashing again.
        naturalModel.beginLoadAttempt()
        naturalLoad = Task { [weak self, kokoro] in
            let loaded = (try? await kokoro.load(modelURL: modelURL)) != nil
            // The load ran to its end, so no crash is in play: drop the marker.
            self?.naturalModel.finishLoadAttempt()
            self?.isNaturalLoaded = loaded
            self?.naturalLoad = nil
        }
        #endif
    }

    /// The Natural voice, set to the chosen voice and rate, when it is chosen and loaded.
    private func naturalIfReady() -> NaturalSpeechOutput? {
        guard settings[AssistantSettings.voiceEngine] == .natural else { return nil }
        guard isNaturalLoaded else {
            prepareNaturalVoice()
            return nil
        }
        natural.voice = settings[AssistantSettings.naturalVoice]
        natural.rate = settings[AssistantSettings.speakingRate]
        return natural
    }

    private func makeOutput() -> any SpeechOutput {
        if settings[AssistantSettings.voiceEngine] == .openAI, let (url, key) = cloudCredentials() {
            return CloudSpeechOutput(baseURL: url, apiKey: key, voice: settings[AssistantSettings.cloudVoice])
        }
        if let remote = remoteIfReady() { return remote }
        if let natural = naturalIfReady() { return natural }
        system.voiceIdentifier = settings[AssistantSettings.voiceIdentifier]
        system.rate = settings[AssistantSettings.speakingRate]
        return system
    }

    /// The server's Kokoro voice when Natural runs on a server and its speech model
    /// is known. Nil falls through to the device or the Apple voice; a first ask
    /// with nothing resolved yet starts the lookup, so later sentences can use it.
    private func remoteIfReady() -> RemoteSpeechOutput? {
        guard settings[AssistantSettings.voiceEngine] == .natural,
              settings[AssistantSettings.voiceServerOn],
              let (url, key) = remoteCredentials() else { return nil }
        guard case .found(let model) = remoteVoiceState else {
            if remoteVoiceState == .idle { refreshRemoteVoiceModel() }
            return nil
        }
        return RemoteSpeechOutput(
            baseURL: url, apiKey: key, model: model,
            voiceKey: settings[AssistantSettings.naturalVoice].fileKey,
            speed: settings[AssistantSettings.speakingRate].multiplier
        )
    }
}
