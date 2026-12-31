import Foundation

/// Music control a companion asks an Airlie Home for. Travels inside
/// `RemoteCommand.media(command:)` and runs through the Airlie Home's `services.media`.
public enum MediaCommand: Codable, Equatable, Sendable {
    case play
    case pause
    case nextTrack
    case previousTrack
    /// Jumps to a position in the current item, when the Airlie Home reports `canSeek`.
    case seek(seconds: Double)
    /// Volume of whatever the Airlie Home's music plays on, 0 to 1.
    case setVolume(level: Double)
    /// Moves the music to one of the Airlie Home's outputs (`RemoteMediaStatus.outputs`).
    case selectOutput(id: String)
    /// Searches the Airlie Home's music and plays the best match, as "play jazz" does.
    case playSearch(query: String)

    /// Longest search an Airlie Home accepts.
    public static let maxQueryLength = 200
}
