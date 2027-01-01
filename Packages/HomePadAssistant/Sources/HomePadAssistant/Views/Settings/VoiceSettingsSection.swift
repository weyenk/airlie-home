import AVFoundation
import HomePadCore
import HomePadUI
import SwiftUI

/// How answers sound: on or off, which voice, and how fast.
struct VoiceSettingsSection: View {
    @Environment(AppServices.self) private var services
    @State private var personalVoice = VoiceCatalog.personalVoiceStatus

    var body: some View {
        let settings = services.settings
        let hasOpenAIKey = services.keychain.has(ProviderCatalog.openAI.keychainAccount)
        let engine = settings[AssistantSettings.voiceEngine]
        let serverOn = settings[AssistantSettings.voiceServerOn]
        let speech = (services.assistant as? AssistantRuntime)?.speech
        // The voice server is a chat provider: whichever are connected and speak
        // the OpenAI shape. Discovery says which actually serve a speech model.
        let serverProviders = ProviderStore(settings: services.settings, keychain: services.keychain)
            .readyProviders
            .filter { $0.wireFormat == .openAIChat || $0.wireFormat == .openAIResponses }
        Section {
            Toggle("Speak Answers", isOn: settings.binding(AssistantSettings.speakResponses))
            LabeledSegmentedPicker(
                "Voices", selection: settings.binding(AssistantSettings.voiceEngine),
                options: VoiceEngine.allCases.filter { $0 != .openAI || hasOpenAIKey }
            ) { $0.displayName }
            .onChange(of: engine) { speech?.prepareNaturalVoice() }
            switch engine {
            case .openAI where hasOpenAIKey:
                Picker("Voice", selection: settings.binding(AssistantSettings.cloudVoice)) {
                    ForEach(CloudVoice.allCases) { Text($0.displayName).tag($0) }
                }
            case .natural:
                Picker("Voice", selection: settings.binding(AssistantSettings.naturalVoice)) {
                    ForEach(NaturalVoice.allCases) { Text($0.displayName).tag($0) }
                }
                Toggle("Run on a Server", isOn: settings.binding(AssistantSettings.voiceServerOn))
                    .onChange(of: serverOn) { _, on in
                        guard on, let speech else { return }
                        if settings[AssistantSettings.voiceServerProvider].isEmpty, let first = serverProviders.first {
                            settings[AssistantSettings.voiceServerProvider] = first.id
                        }
                        speech.refreshRemoteVoiceModel()
                    }
                if serverOn, let speech {
                    Picker("Server", selection: settings.binding(AssistantSettings.voiceServerProvider)) {
                        ForEach(serverProviders) { provider in
                            Text(provider.displayName).tag(provider.id)
                        }
                    }
                    .onChange(of: settings[AssistantSettings.voiceServerProvider]) { _, _ in
                        speech.remoteProviderChanged()
                    }
                    RemoteVoiceStatus(speech: speech)
                    TextField("Voice Model ID", text: settings.binding(AssistantSettings.voiceServerModel))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit { speech.refreshRemoteVoiceModel() }
                } else if let speech {
                    NaturalVoiceStatus(speech: speech)
                }
            default:
                Picker("Voice", selection: settings.binding(AssistantSettings.voiceIdentifier)) {
                    Text("Automatic").tag("")
                    ForEach(VoiceCatalog.options()) { option in
                        Text("\(option.name) (\(option.detail))").tag(option.id)
                    }
                }
                if personalVoice == .notDetermined {
                    Button("Use My Personal Voice") {
                        Task {
                            _ = await VoiceCatalog.requestPersonalVoice()
                            personalVoice = VoiceCatalog.personalVoiceStatus
                        }
                    }
                }
            }
            LabeledSegmentedPicker(
                "Speaking Rate", selection: settings.binding(AssistantSettings.speakingRate), options: SpeakingRate.allCases
            ) { $0.displayName }
            Button("Play Sample") {
                speech?.enqueue("Hi, I'm Airlie Home. This is how I'll sound when I answer.")
            }
        } header: {
            Text("Voice")
        } footer: {
            Text(footer(engine))
        }
    }

    private func footer(_ engine: VoiceEngine) -> String {
        switch engine {
        case .system:
            "Apple voices are private and work offline. Automatic uses the best one on this iPad. Download Premium voices in the Settings app under Accessibility, Read & Speak, Voices."
        case .natural:
            "Natural is a neural voice that runs on this iPad: private and offline after a one-time 330 MB download. The Apple voice speaks until it is ready. Or run it on a server you control: the same voice, computed on your machine, with nothing to download here."
        case .openAI:
            "OpenAI voices send answers to OpenAI to be read aloud."
        }
    }
}

/// Where the Natural voice stands: downloading, getting ready, ready, or unable
/// to run on this device.
private struct NaturalVoiceStatus: View {
    let speech: SpeechController

    var body: some View {
        #if targetEnvironment(simulator)
        Label("The Natural voice needs an iPad. The simulator uses the Apple voice.", systemImage: "info.circle")
            .foregroundStyle(.secondary)
        #else
        switch speech.naturalModel.state {
        case .downloading(let fraction):
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Downloading the Natural voice, \(Int(fraction * 100))%")
                ProgressView(value: fraction)
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(message).foregroundStyle(.secondary)
                Button("Try Again") { speech.prepareNaturalVoice() }
            }
        case .crashed:
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("The Natural voice cannot run on this iPad, so the Apple voice speaks. A software update may make it work.")
                    .foregroundStyle(.secondary)
                Button("Try Again") {
                    speech.naturalModel.clearCrash()
                    speech.prepareNaturalVoice()
                }
            }
        case .missing:
            Button("Download Natural Voice (330 MB)") { speech.prepareNaturalVoice() }
        case .ready:
            if speech.isNaturalLoaded {
                Label("Natural voice ready", systemImage: "checkmark.circle.fill")
            } else {
                HStack(spacing: Theme.Spacing.xs) {
                    ProgressView()
                    Text("Getting the Natural voice ready")
                }
            }
        }
        #endif
    }
}

/// Where the server's speech model stands: being found, found, or why not.
private struct RemoteVoiceStatus: View {
    let speech: SpeechController

    var body: some View {
        switch speech.remoteVoiceState {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: Theme.Spacing.xs) {
                ProgressView()
                Text("Looking for a voice model on the server")
            }
        case .found(let model):
            Label("Voice model: \(model)", systemImage: "checkmark.circle.fill")
        case .none:
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("No voice model found on this server. Pick another server, or type a model ID below.")
                    .foregroundStyle(.secondary)
                Button("Look Again") { speech.refreshRemoteVoiceModel() }
            }
        case .unreachable(let message):
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(message).foregroundStyle(.secondary)
                Button("Look Again") { speech.refreshRemoteVoiceModel() }
            }
        }
    }
}
