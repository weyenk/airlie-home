import Foundation

public extension CoreSettings {
    /// The room this Airlie Home lives in ("Kitchen"), picked in Settings > Devices &
    /// Sharing. Other Airlie Homes and Home Assistant know this Airlie Home by it. Not
    /// synced, so each Airlie Home keeps its own. Connect owns the setting, and the
    /// key keeps Connect's name so saved rooms still load.
    static let roomName = SettingKey<String>("connect.roomName", default: "")
}
