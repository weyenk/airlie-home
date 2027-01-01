import Foundation

/// A document each Airlie Home keeps about itself and shares with the household's
/// other Airlie Homes, such as the names it knows its HomeKit accessories by.
///
/// It is the setup's third kind of owner, beside the household and each
/// person (`SharedDocumentDescriptor`): one per Airlie Home. Only the Airlie Home it
/// describes ever writes it, so two Airlie Homes never overwrite each other's,
/// and every Airlie Home holds the latest one of every other. Connect carries
/// them with the shared setup, versions included, so an Airlie Home that was off
/// catches up, and passes on what it holds of an Airlie Home that is off now.
public struct HomePadDocumentDescriptor: Identifiable {
    /// The kind, named `<module>.<thing>`, for example `smarthome.homeKitDirectory`.
    public let id: String
    /// This Airlie Home's own document now. `.onlyThisHomePad` while it is not
    /// known yet (Apple Home still loading, say), which keeps the copy shared
    /// before. `.none` deletes it on the other Airlie Homes.
    public let read: @MainActor () -> SharedDocumentValue
    /// Another Airlie Home's document arrived, with that Airlie Home's peer-link
    /// device ID. Nil content means it has none any more.
    public let apply: @MainActor (_ homePadID: String, _ content: JSONValue?) -> Void

    public init(id: String,
                read: @escaping @MainActor () -> SharedDocumentValue,
                apply: @escaping @MainActor (_ homePadID: String, _ content: JSONValue?) -> Void) {
        self.id = id
        self.read = read
        self.apply = apply
    }
}
