# Streaming services

The app reaches music providers through one contract, `StreamingService`, so adding a provider means implementing that protocol, not touching the views. Tidal, through TidalSwiftLib, is the first implementation and the reference for others.

## Layout

```
TidalSwift/Streaming/
├── Core/                       provider-neutral, never imports a provider SDK
│   ├── StreamingService.swift          the protocol a provider implements
│   ├── StreamingProvider.swift         makes a provider's service per account
│   ├── StreamingServiceRegistry.swift  the services of one account's window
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
    ├── StreamingServiceRegistry+Providers.swift   StreamingProviders.all, every provider
    ├── Tidal/                  TidalProvider, TidalStreamingService and the TidalSwiftLib ↔ Media mapping
    ├── Netease/                NeteaseProvider, NeteaseStreamingService (experimental), see below
    └── MusicLibrary/           MusicLibraryProvider, MusicLibraryStreamingService (macOS), see below
```

`Core` must stay free of provider SDKs: `grep -r "import TidalSwiftLib" TidalSwift/Streaming/Core` finds nothing.

## The contract

`StreamingService` combines six protocols. Everything is `async throws` and fails with `StreamingServiceError`. `restoreSession` and `logout` are `async` as well, as reading the Keychain can take a while; a provider that has nothing to wait for implements them without. An account's window opens once its login is restored, see `AccountModel.activate()`.

| Protocol | Required | Capability-gated, with a default that throws `.unsupported` |
| --- | --- | --- |
| `StreamingAuthentication` | `isLoggedIn`, `restoreSession`, `persistSession`, `refreshCredentialsIfNeeded`, `logout`, `account` | `startDeviceLogin`, `startWebLogin`/`finishWebLogin`, per `descriptor.loginMethods` |
| `StreamingCatalog` | artist, album, track, playlist, album tracks, playlist items, artist albums, artist top tracks, search | `.videos`, `.mixes`, `.newReleases`, `.radio`, `.lyrics`, `.credits`, `.artistBios` |
| `StreamingLibrary` | – | `.library` |
| `StreamingPlaylistEditing` | – | `.playlistEditing` |
| `StreamingPlayback` | `playbackSource(for:quality:preferSpatialAudio:)` | `videoURL(for:)`, `.videos` |
| `StreamingArtwork` | – | `artworkURL(for:size:)` resolves `.url` and `.variants` by default, so only providers issuing `.providerToken` implement it |

A provider claims capabilities in its `StreamingProviderDescriptor`, and the UI asks `service.supports(_:)` before it shows a feature. Claiming a capability without implementing its requirements leaves the throwing defaults in place, so the feature fails visibly rather than silently.

### IDs

`MediaID` is `(provider, kind, value)`. `value` is opaque outside the provider that issued it: Tidal's numeric IDs become strings, another provider can put URIs or UUIDs there. An implementation checks every ID it receives with `ownValue(of:kind:)`, which throws `.foreignID` for another provider's or another kind's ID. `StreamingServiceRegistry.service(owning:)` finds the service of any ID, which a queue that mixes providers needs.

### Playlist entries

`playlistItems(_:)` returns `MediaPlaylistEntry` values: the item plus an entry ID that only the service reads. `StreamingPlaylistEditing` removes and moves entries by that ID, never by position, as a playlist can hold the same track twice and can change between loading and editing it. Tidal's entry ID is the entry's UUID, which its official API edits by; a provider that can't hold duplicates can use the item's own ID.

### Availability

`MediaTrack.availability` and `MediaVideo.availability` say whether the account can stream an item and, if not, why: `.available`, `.previewOnly`, `.requiresSubscription`, `.requiresPurchase` or `.unavailable`. `isPlayable` is true for the first two. A preview stream sets `PlaybackSource.isPreview`.

### Artwork

`MediaArtwork` is either a fixed `.url`, a set of `.variants` by width, or a `.providerToken` the provider turns into a URL for the asked size. Tidal uses tokens, as it builds sized image URLs from an image ID.

### Playback

`PlaybackSource` carries the stream URL plus two closures, `makeAsset` for AVPlayer and `download` for offline copies, so providers with segmented or encrypted streams wrap their own asset. A plain HTTP or file stream only needs `PlaybackSource(url:pathExtension:)`. Resolve a source right before using it: providers sign stream URLs with short lifetimes.

### Staying off the main actor

Services are main-actor classes, so whatever takes long belongs elsewhere. Tidal's requests, tokens and decoding run in TidalSwiftLib's `Session`, an actor, which stores its logins through `AccountCredentials` on its own. `TidalStreamingService.loginKinds` is the copy views read, as they can't wait for the session. Map long lists with `mappedInBackground(_:)`. `LibraryState` and `OfflineDatabase` encode and decode their items in the background, too.

### Logging in

A descriptor lists its `loginMethods`. `.deviceCode` and `.qrCode` both run through `startDeviceLogin()`, whose stream reports `.pending(loginURL:expiration:)`: a device code login opens the URL, a QR code login shows it as a QR code that the provider's phone app scans, then reports `.scanned` until the user confirms on the phone. `.webRedirect` runs through `startWebLogin()` and `finishWebLogin(_:callbackURL:)`. Each provider registers its login view in `StreamingLoginViews`; `QRCodeLoginView` works for any provider with `.qrCode`.

A provider that only works in part sets `isExperimental` in its descriptor, and Add Account marks it. Keep that out of `displayName`, which also names the account's download folder.

## NetEase Cloud Music (experimental)

`NeteaseStreamingService` is built on [a sanitized version of NeteaseCloudMusicAPI-Swift](https://github.com/StevenRCE0/NeteaseCloudMusicAPI-Swift), which signs requests the way NetEase's own apps do. It implements the whole contract for its capabilities: library (liked songs, collected albums and artists, own and collected playlists), playlist editing, the daily recommendations as a mix, similar songs as radio, lyrics and artist bios. It logs in by QR code and keeps the login cookies and the user ID in the account's `AccountCredentials`.

What to know:

- Its accounts open in the same main window as Tidal's, see Accounts. That's untested with NetEase so far.
- NetEase licenses much of its catalog for mainland China only. Elsewhere, many tracks come back with `availability == .unavailable` and no stream URL.
- A NetEase playlist holds each track once, so an entry's ID is its track's ID, `addTracks` leaves out tracks the playlist has, and moving an entry sends the playlist's whole new order.
- NetEase answers some failures with HTTP 200 and its own `code`; `call(_:)` checks it, and code 301 means the login is gone.
- Image URLs take a size suffix, so artwork is a `.providerToken` holding the URL. Stream and image URLs are moved to HTTPS, which NetEase's servers serve, as App Transport Security blocks plain HTTP.
- The package is sanitized: "unblock" (third-party sources for tracks NetEase can't stream), download links, address spoofing and proxying are removed from its code. Don't add them back.

## Music Library (macOS)

`MusicLibraryStreamingService` reads the Music app's library on this Mac through Apple's iTunesLibrary framework. It's read-only and claims only `.library`: songs stored as files on this Mac, with their albums, artists and user playlists (smart ones included, folders, Genius and playlists without such songs left out). Search, an artist's albums and top tracks (by play count) run over the loaded library.

What to know:

- There's no login. `.localAccess` shows `MusicLibraryAccessView`, whose button reads the library, which asks for Media & Apple Music access the first time (`NSAppleMusicUsageDescription` in `Info.plist`). The credentials only hold that the account uses the library.
- The library is read off the main thread into a `MusicLibrarySnapshot` and read again once it's a minute old.
- Only songs stored as files on this Mac that aren't copy-protected are in it at all. Cloud-only songs and Apple Music downloads are left out: downloads are encrypted `.movpkg` HLS packages, which iTunesLibrary doesn't report as DRM-protected, so they're recognized by their extension. iTunesLibrary may not tell the media folder, so it falls back to the deepest folder holding every song file. The sandbox reads ~/Music through `com.apple.security.assets.music.read-write`, so songs elsewhere are listed but don't play until the user picks their folder in the account's settings.
- `MusicLibraryMediaFolder` keeps the picked folder as a read-only security-scoped bookmark in UserDefaults. A song is played from there if it has it, at its own location or at the same place relative to the library's media folder (for a folder that was moved or copied), else from where the library says it is. The folder must hold at least one of the library's songs. If its drive isn't connected, it's tried again at the next playback.
- IDs: tracks, albums and playlists use the library's persistent IDs in hex; artists use their name, as albums only name their artist.
- Artwork is a `.providerToken` holding a song's ID. `artworkURL(for:size:)` writes the library's image data to `Caches/MusicLibraryArtwork` the first time and returns that file.
- Adding to or removing from the library throws `.readOnly`.
- iTunesLibrary exists only on macOS, so the provider, its login view and its account section are behind `#if os(macOS)`.

## Adding a provider

1. Add a folder `TidalSwift/Streaming/Providers/<Name>/`. The Xcode project picks up new files by itself.
2. Add the provider's SDK as a Swift package (File › Add Package Dependencies), and import it only in that folder.
3. Implement `StreamingService`. Split it by concern, as `TidalStreamingService+Catalog.swift` and its siblings do, and keep the SDK → `Media…` mapping in one file, like `TidalMediaMapping.swift`.
4. Add a `StreamingProvider` that makes the service for an account, and register it in `StreamingProviders.all`. The service keeps its credentials in the `AccountCredentials` it gets, as named values, never in UserDefaults or Keychain items of its own (see Accounts below).
5. Check that it still builds for macOS and iOS.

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
		iconSystemName: "music.note",
		capabilities: [.library],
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
	func playlistItems(_ id: MediaID) async throws -> [MediaPlaylistEntry] { [] }
	func artistAlbums(_ id: MediaID, filter: ArtistReleaseFilter) async throws -> [MediaAlbum] { [] }
	func artistTopTracks(_ id: MediaID) async throws -> [MediaTrack] { [] }
	func search(_ term: String) async throws -> MediaSearchResults { .empty }
	
	func libraryTracks() async throws -> [MediaTrack] { [] }
	
	func playbackSource(for track: MediaID, quality: AudioQualityTier, preferSpatialAudio: Bool) async throws -> PlaybackSource {
		let value = try ownValue(of: track, kind: .track)
		return PlaybackSource(url: URL(string: "https://example.com/stream/\(value)")!, pathExtension: "m4a")
	}
}
```

## Accounts

The user adds accounts in the Accounts section of Settings, which lists the accounts and has an Add Account button. Each account belongs to one provider and has at most one main window: `WindowGroup(for: AccountWindowValue.self)`, whose value is the account, so opening an account that has a window brings that window forward. The window's columns, history and dialogs are a `BrowserWindow`, saved in the account's `State` folder; its library, sorting and downloads are the account's `AccountBrowser`. File › New Window lists the accounts: the ones that have a window are greyed out, and the one in front is checked. The app tracks windows by their `NSWindow` closing and keeps the open ones in UserDefaults (`OpenWindows`), so they open again at launch when the system doesn't restore them itself; a window restored twice closes itself. While another account plays, a window shows the same player bar, with "‹account› is playing", or "On ‹account›" while paused, in place of the artist and album, no context menu, and the cover bringing that account's window forward.

- `AccountStore` keeps the list in `Application Support/TidalSwift/Accounts.json`, which holds no secrets.
- `AccountCredentials` is one generic password item per account (service `<bundle ID>.accounts`, account the account's UUID) holding named values only the provider reads. Tidal stores its two logins there through TidalSwiftLib's `CredentialStore`, see `TidalCredentialStore`.
- `AccountStorage` says where an account's state, offline database, settings and downloads live. The account copied from the login of a version before accounts keeps that version's locations; the others get `Accounts/<UUID>/`, prefixed UserDefaults keys and a downloads folder named like `~/Music/Alex's Tidal Library`, which `AccountStore` picks once when the account is added and stores as `downloadFolderName`, so it stays when the display name changes. Accounts added before folders had names keep `~/Music/Tondal/<UUID>`. The old Keychain items stay until that account is logged out, so an older version still finds its login.
- `AccountModel` is a protocol for one account while the app runs: its `service`, its `info`, and what the app calls as windows open and close, it saves or the account is removed. Every account whose provider claims `.library` has an `AccountBrowser`, the state of its main window: the columns (`ViewState`) and their cache, sorting, the library (`LibraryState`) and playlist editing, all on the `Media…` types and loaded through the service. Every provider's account shows the same main window (`ContentView`), and the window offers what the service's capabilities allow: the sidebar's News and Videos, the artist's Videos and Bio, the track's Lyrics and Credits, radio, adding to and removing from the library (`.libraryEditing`) and playlist editing. `TidalAccountModel` gives its browser Tidal's session and downloads (`Offline`), which add downloads, playlist folders and the visibility of playlists; views read `Offline` and `DownloadStatus` as optional environment values. Every other provider gets the generic `ServiceAccountModel<Service>`, which logs in, keeps the credentials and loads the account's information. Every model gives the player a `PlaybackContext`, whose Tidal session and offline store are nil for other providers. `TidalSwiftAppModel.model(for:)` returns `any AccountModel`; code that needs one provider's model asks for it by type with `focusedModel(as:)` or a cast, and per-provider views register for their model type, as `StreamingAccountSections` and `StreamingLoginViews` do. `TidalSwiftAppModel` holds the accounts, the models and the one `Player`, which all windows share. The player plays for the account whose window last changed the queue (`Player.ownerAccountID`); doing that from another account's window takes the player over with a new queue.
- The widget extension gets the accounts and each one's library albums through the app group, see `WidgetBridge`. The Random Album widget has an Account setting.

## Migration status

The main window, its state and the player are provider-neutral: they hold `Media…` types and go through `StreamingService`. TidalSwiftLib is left outside `Streaming/Providers/Tidal/` for what only Tidal has:

- Downloads: `Offline`, `OfflineSyncEngine` and the offline database store Tidal's objects keyed by Tidal's IDs. Views ask them by `MediaID` (`Offline.isOffline(album:)` and its siblings), and adding a download loads the Tidal object first.
- Playlist folders (`PlaylistFolderEditing`, `LibraryPlaylistItem.folder`) and the visibility of playlists, through `ViewState.session`.
- Login: `TidalLoginView`, `LoginInfo` and Tidal's second login, which adds Dolby Atmos or Hi-Res to the first.
- Sorting keeps TidalSwiftLib's sort enums (`AlbumSorting` and its siblings), as they're saved with the sorting state; `MediaSorting.swift` sorts the `Media…` types by them.
- `Player` keeps Tidal's `AudioQuality` for its quality setting, and names qualities in Tidal's words only for Tidal's tracks; other providers' tracks show their codec.

The player queues `MediaTrack`s and resolves every stream through the service that owns the track. Tidal's service remembers the tracks it loaded lately, so playing one by its ID doesn't load it again. A stream whose URL is a local file plays as it is, also in exclusive mode. Saved queues from before load as `MediaTrack`s (`SavedTrack`).

State saved by earlier versions holds TidalSwiftLib types: the column stack, history and view cache don't load once and start over, and the library's rows in the database are loaded again from the service.
