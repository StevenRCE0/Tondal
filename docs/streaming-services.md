# Streaming services

The app reaches music providers through one contract, `StreamingService`, so adding a provider means implementing that protocol, not touching the views. Tidal, through TidalSwiftLib, is the first implementation and the reference for others.

## Layout

```
TidalSwift/Streaming/
├── Core/                       provider-neutral, never imports a provider SDK
│   ├── StreamingService.swift          the protocol a provider implements
│   ├── StreamingServiceRegistry.swift  the registered services and the active one
│   ├── StreamingCapabilities.swift     optional features a provider can claim
│   ├── StreamingProviderDescriptor.swift
│   ├── StreamingServiceError.swift
│   ├── Contracts/              the protocol split by concern
│   │   ├── StreamingAuthentication.swift
│   │   ├── StreamingCatalog.swift
│   │   ├── StreamingLibrary.swift
│   │   ├── StreamingPlaylistEditing.swift
│   │   ├── StreamingPlayback.swift
│   │   └── StreamingArtwork.swift
│   └── Models/                 MediaTrack, MediaAlbum, MediaID, PlaybackSource, …
└── Providers/
    ├── StreamingServiceRegistry+Providers.swift   registers every provider
    └── Tidal/                  TidalStreamingService and the TidalSwiftLib ↔ Media mapping
```

`Core` must stay free of provider SDKs: `grep -r "import TidalSwiftLib" TidalSwift/Streaming/Core` finds nothing.

## The contract

`StreamingService` combines six protocols. Everything is `async throws` and fails with `StreamingServiceError`.

| Protocol | Required | Capability-gated, with a default that throws `.unsupported` |
| --- | --- | --- |
| `StreamingAuthentication` | `isLoggedIn`, `restoreSession`, `persistSession`, `refreshCredentialsIfNeeded`, `logout`, `account` | `startDeviceLogin`, `startWebLogin`/`finishWebLogin`, per `descriptor.loginMethods` |
| `StreamingCatalog` | artist, album, track, playlist, album tracks, playlist items, artist albums, artist top tracks, search | `.videos`, `.mixes`, `.newReleases`, `.radio`, `.lyrics`, `.credits`, `.artistBios` |
| `StreamingLibrary` | – | `.favorites` |
| `StreamingPlaylistEditing` | – | `.playlistEditing` |
| `StreamingPlayback` | `playbackSource(for:quality:preferSpatialAudio:)` | `videoURL(for:)`, `.videos` |
| `StreamingArtwork` | – | `artworkURL(for:size:)` resolves `.url` and `.variants` by default, so only providers issuing `.providerToken` implement it |

A provider claims capabilities in its `StreamingProviderDescriptor`, and the UI asks `service.supports(_:)` before it shows a feature. Claiming a capability without implementing its requirements leaves the throwing defaults in place, so the feature fails visibly rather than silently.

### IDs

`MediaID` is `(provider, kind, value)`. `value` is opaque outside the provider that issued it: Tidal's numeric IDs become strings, another provider can put URIs or UUIDs there. An implementation checks every ID it receives with `ownValue(of:kind:)`, which throws `.foreignID` for another provider's or another kind's ID. `StreamingServiceRegistry.service(owning:)` finds the service of any ID, which a queue that mixes providers needs.

### Artwork

`MediaArtwork` is either a fixed `.url`, a set of `.variants` by width, or a `.providerToken` the provider turns into a URL for the asked size. Tidal uses tokens, as it builds sized image URLs from an image ID.

### Playback

`PlaybackSource` carries the stream URL plus two closures, `makeAsset` for AVPlayer and `download` for offline copies, so providers with segmented or encrypted streams wrap their own asset. A plain HTTP or file stream only needs `PlaybackSource(url:pathExtension:)`. Resolve a source right before using it: providers sign stream URLs with short lifetimes.

## Adding a provider

1. Add a folder `TidalSwift/Streaming/Providers/<Name>/`. The Xcode project picks up new files by itself.
2. Add the provider's SDK as a Swift package (File › Add Package Dependencies), and import it only in that folder.
3. Implement `StreamingService`. Split it by concern, as `TidalStreamingService+Catalog.swift` and its siblings do, and keep the SDK → `Media…` mapping in one file, like `TidalMediaMapping.swift`.
4. Register it in `StreamingServiceRegistry.makeDefault(keychainService:)`. Store credentials in the keychain under the `keychainService` it gets, never in UserDefaults.
5. Check that it still builds for macOS, iOS and visionOS, see `AGENTS.md`.

The smallest service that compiles against the contract:

```swift
import Foundation

extension StreamingProviderID {
	static let example: StreamingProviderID = "example"
}

final class ExampleStreamingService: StreamingService {
	let descriptor = StreamingProviderDescriptor(
		id: .example,
		displayName: "Example",
		capabilities: [.favorites],
		qualities: [.lossyHigh, .lossless],
		loginMethods: [.webRedirect]
	)
	
	private var accessToken: String?
	
	var isLoggedIn: Bool {
		accessToken != nil
	}
	
	func restoreSession() -> Bool {
		accessToken != nil
	}
	
	func persistSession() {}
	
	func refreshCredentialsIfNeeded() async throws {}
	
	func logout() {
		accessToken = nil
	}
	
	func account() async throws -> MediaAccount {
		throw StreamingServiceError.notLoggedIn
	}
	
	func startWebLogin() throws -> WebLoginRequest {
		WebLoginRequest(loginURL: URL(string: "https://example.com/authorize")!, redirectURL: URL(string: "tidalswift://example")!)
	}
	
	func finishWebLogin(_ request: WebLoginRequest, callbackURL: URL) async throws {
		accessToken = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "code" }?.value
	}
	
	func artist(_ id: MediaID) async throws -> MediaArtist {
		MediaArtist(id: id, name: try ownValue(of: id, kind: .artist))
	}
	
	func album(_ id: MediaID) async throws -> MediaAlbum {
		MediaAlbum(id: id, title: try ownValue(of: id, kind: .album))
	}
	
	func track(_ id: MediaID) async throws -> MediaTrack {
		MediaTrack(id: id, title: try ownValue(of: id, kind: .track), duration: 0)
	}
	
	func playlist(_ id: MediaID) async throws -> MediaPlaylist {
		MediaPlaylist(id: id, title: try ownValue(of: id, kind: .playlist), trackCount: 0)
	}
	
	func albumTracks(_ id: MediaID) async throws -> [MediaTrack] { [] }
	func playlistItems(_ id: MediaID) async throws -> [MediaPlaylistItem] { [] }
	func artistAlbums(_ id: MediaID, filter: ArtistReleaseFilter) async throws -> [MediaAlbum] { [] }
	func artistTopTracks(_ id: MediaID) async throws -> [MediaTrack] { [] }
	func search(_ term: String) async throws -> MediaSearchResults { .empty }
	
	func favoriteTracks() async throws -> [MediaTrack] { [] }
	
	func playbackSource(for track: MediaID, quality: AudioQualityTier, preferSpatialAudio: Bool) async throws -> PlaybackSource {
		let value = try ownValue(of: track, kind: .track)
		return PlaybackSource(url: URL(string: "https://example.com/stream/\(value)")!, pathExtension: "m4a")
	}
}
```

## Migration status

The contract is in place, but most of the app still speaks TidalSwiftLib. `TidalSwiftAppModel` owns the registry and puts it in the environment (`@Environment(StreamingServiceRegistry.self)`), and takes the Tidal `Session` from the registered `TidalStreamingService` for the code below that still needs it.

Going through `StreamingService` today:

- Credentials: saving them (`persistSession`) and logging out, for every registered service
- Favorites: every add, remove and playlist deletion in `FavoritesState` asks the service that owns the item
- Playback: `Player` resolves streams as `PlaybackSource`. It still calls the Tidal-typed overload `TidalStreamingService.playbackSource(for: Track, …)`, as its queue holds TidalSwiftLib tracks, which saves looking each track up again.

Still on TidalSwiftLib directly, roughly in the order to move them:

1. Writes that only need IDs: playlist sheets (`AddToPlaylistView`, `EditPlaylistView`, `RemoveFromPlaylistView`, `DeletePlaylistView`) and `PlaylistFolderEditing`. They map one to one onto `StreamingPlaylistEditing`.
2. Login: `LoginView` and `LoginInfo` onto `StreamingAuthentication`. Tidal's second login, which adds Dolby Atmos or Hi-Res to the first, stays a Tidal-only extra on `TidalStreamingService`.
3. Model types: the views, `ViewState`, `ViewCache` and `QueueInfo` store `Track`, `Album`, `Artist`, `Playlist`, `Video` and `MixesItem`. Moving them to the `Media…` types is the big step that makes the views provider-neutral. Do it per screen: a refresh in `Services/ViewRefreshing` loads through the catalog, its view takes `Media…` types, and artwork goes through `artworkURL(for:size:)` in place of `getCoverUrl(session:resolution:)`.
4. Offline: `Offline`, `OfflineSyncEngine` and the offline database key rows by Tidal IDs. They need `MediaID` keys and a migration of the stored rows, and download through `PlaybackSource.download`.
5. Tidal-only features without a neutral counterpart yet: playlist folders, the home feed and account backups. Add them to the contract once a second provider has them, as a new capability, rather than shaping the contract after Tidal alone.

Once nothing outside `Streaming/Providers/Tidal/` imports TidalSwiftLib, `TidalSwiftAppModel.session` and `StreamingServiceRegistry.tidal` go away.
