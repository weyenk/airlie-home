import HomePadCore
import HomePadUI
import SwiftUI

/// The server address. Prominent for local servers (Ollama, LM Studio, oMLX), tucked
/// under Advanced for cloud providers where it is only for proxies.
struct ProviderAddressSection: View {
    let descriptor: ProviderDescriptor
    @Binding var draft: String
    let save: (String) -> Void
    @State private var showsAdvanced = false

    var body: some View {
        Section {
            if descriptor.allowsCustomBaseURL {
                field
            } else {
                DisclosureGroup("Advanced", isExpanded: $showsAdvanced) { field }
            }
        } header: {
            Text(descriptor.allowsCustomBaseURL ? "Server Address" : "Address")
        } footer: {
            Text(footer)
        }
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            TextField(descriptor.defaultBaseURL?.absoluteString ?? "https://", text: $draft)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                // Saved as typed: an address kept only until the keyboard's return is
                // a trap — tap anything else and it silently falls back to the default.
                .onChange(of: draft) { _, value in save(value.trimmingCharacters(in: .whitespaces)) }
            if !draft.trimmingCharacters(in: .whitespaces).isEmpty, !draftIsValid {
                // The same test ProviderStore.baseURL applies. An address that fails
                // it is ignored silently — the preset's default is used instead —
                // so the field has to say so.
                Text("Addresses start with http:// or https://.")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var draftIsValid: Bool {
        guard let url = URL(string: draft.trimmingCharacters(in: .whitespaces)) else { return false }
        return url.scheme?.hasPrefix("http") == true && url.host?.isEmpty == false
    }

    private var footer: String {
        if descriptor.allowsCustomBaseURL {
            return "Use the computer's network address, for example http://192.168.1.20\(descriptor.defaultBaseURL.map { ":\($0.port ?? 80)\($0.path())" } ?? ""). The server must accept connections from other devices."
        }
        return "Only for proxies or compatible gateways. Leave empty to use \(descriptor.defaultBaseURL?.absoluteString ?? "the default")."
    }
}
