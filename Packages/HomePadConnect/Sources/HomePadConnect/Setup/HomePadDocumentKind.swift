import Foundation

/// How an Airlie Home's own document (Core's `HomePadDocumentDescriptor`) travels in
/// the shared setup: as a household document whose kind also names the
/// Airlie Home, `<kind>@<device ID>`, for example
/// `smarthome.homeKitDirectory@<UUID>/household`.
///
/// Each Airlie Home writes only the one with its own device ID, so the last
/// writer rule never has two Airlie Homes competing for one document. An Airlie Home
/// from before these documents reads the key as usual and leaves it out as a
/// kind it does not know.
enum HomePadDocumentKind {
    static func make(_ kind: String, homePad: String) -> String {
        "\(kind)@\(homePad)"
    }

    /// The descriptor's kind and the Airlie Home's device ID, or nil for a kind
    /// that is not an Airlie Home's own.
    static func split(_ kind: String) -> (kind: String, homePad: String)? {
        guard let at = kind.lastIndex(of: "@") else { return nil }
        let base = String(kind[..<at])
        let homePad = String(kind[kind.index(after: at)...])
        guard !base.isEmpty, !homePad.isEmpty else { return nil }
        return (base, homePad)
    }
}
