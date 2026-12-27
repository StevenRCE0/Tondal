import Foundation
import TidalSwiftLib

/// The reference ``StreamingService``, built on TidalSwiftLib's `Session`
final class TidalStreamingService: StreamingService {
    /// For code that still uses TidalSwiftLib directly. New code goes through the ``StreamingService`` requirements.
    let session: Session
    var pendingWebLogin: PKCEAuthorization?
    /// The session's logins as of the last ``updateLogins()``, for views, which can't wait for the session
    var loginKinds: Set<LoginKind> = []
    /// The tracks loaded lately, so playing one by its ID doesn't load it again
    private var knownTracks: [Int: Track] = [:]
    private static let knownTracksLimit = 5000

    static let descriptor = StreamingProviderDescriptor(
        id: .tidal,
        displayName: "Tidal",
        iconSystemName: "square.grid.3x3",
        capabilities: [
            .library, .playlistEditing, .videos, .mixes, .newReleases, .radio,
            .lyrics, .credits, .artistBios, .spatialAudio, .downloads, .libraryEditing,
        ],
        qualities: AudioQualityTier.allCases,
        loginMethods: [.deviceCode, .webRedirect]
    )

    var descriptor: StreamingProviderDescriptor {
        Self.descriptor
    }

    init(session: Session) {
        self.session = session
    }

    /// Maps tracks to ``MediaTrack``s and keeps them for ``knownTrack(_:)``
    func media(_ tracks: [Track]) async -> [MediaTrack] {
        remember(tracks)
        return await tracks.mappedInBackground(\.media)
    }

    func remember(_ tracks: [Track]) {
        if knownTracks.count + tracks.count > Self.knownTracksLimit {
            knownTracks.removeAll(keepingCapacity: true)
        }
        for track in tracks {
            knownTracks[track.id] = track
        }
    }

    func knownTrack(_ id: Int) -> Track? {
        knownTracks[id]
    }

    func intValue(of id: MediaID, kind: MediaKind) throws -> Int {
        guard let value = Int(try ownValue(of: id, kind: kind)) else {
            throw StreamingServiceError.foreignID(id)
        }
        return value
    }

    func updateLogins() async {
        loginKinds = await session.loginKinds
    }

    func favorites() async throws -> Favorites {
        guard let favorites = await session.favorites else {
            throw StreamingServiceError.notLoggedIn
        }
        return favorites
    }
}
