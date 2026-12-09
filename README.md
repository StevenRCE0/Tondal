<img src="README.assets/Icon.png" alt="Tondal icon" width="128">

# Tondal

A native Tidal client for macOS, written in Swift and SwiftUI.

Tondal is a fork of [TidalSwift](https://github.com/melgu/TidalSwift) by Melvin Gundlach ([@melgu](https://github.com/melgu)), and runs on his [TidalSwiftLib](https://github.com/melgu/TidalSwiftLib). Streaming, Hi-Res and Dolby Atmos playback, downloads, offline playback, new releases from your favorite artists, lyrics, credits and playlist management are his work. Tondal builds on that with an interface leaning toward classical music, bit-perfect playback, and a rebuilt offline library.

> [!NOTE]
> Tondal is an unofficial client and isn't affiliated with TIDAL. You need a TIDAL subscription to use it.

## What Tondal adds

- **Classical works.** Track titles are split into composer, work and movement, so the movements of a work are grouped under it, and shuffle keeps a work's movements together and in order. The look takes its cue from [Tonal](https://ton.al), the International Classical Music Database.
- **Direct Mode.** Pick the output device and let Tondal match its sample rate and bit depth to each stream, with exclusive (hog) access where the device allows it, for bit-perfect playback. An inspector shows the device's formats and what's playing.
- **Track inspector.** Synced lyrics and credits in a column beside the library.
- **Filters and sorting.** Narrow albums, tracks, playlists, videos and artists by release era, audio format, release type, length, explicit content and more.
- **Rebuilt offline library.** Favorites and offline content live in a SQLite database ([GRDB](https://github.com/groue/GRDB.swift)), synced in the background, so the interface stays responsive with large libraries.
- **Ready for more services.** The app talks to providers through one protocol. Tidal is the first; adding another means implementing that protocol, see [docs/streaming-services.md](docs/streaming-services.md).

## Building

There are no prebuilt releases yet, so build it yourself:

1. Install [Git LFS](https://git-lfs.com): images, including the app icon, are stored with it.
2. Clone the repository and open `TidalSwift.xcodeproj` in Xcode 26 or later.
3. Run the `TidalSwift` scheme. The app needs macOS 15 or later.

Xcode fetches the dependencies, [TidalSwiftLib](https://github.com/StevenRCE0/TidalSwiftLib) (Tondal's fork of it) and GRDB, by itself.

## Contributing

Read [AGENTS.md](AGENTS.md) for the project's structure and conventions, and [docs](docs) for notes on larger areas. To add a streaming service, start with [docs/streaming-services.md](docs/streaming-services.md).

## Acknowledgements

- **Melvin Gundlach ([@melgu](https://github.com/melgu))** wrote [TidalSwift](https://github.com/melgu/TidalSwift), the app Tondal is built on, [TidalSwiftLib](https://github.com/melgu/TidalSwiftLib), its Tidal library, and [UpdateNotification](https://github.com/melgu/UpdateNotification). If you enjoy Tondal, consider [supporting him](https://github.com/sponsors/melgu). For the original app, or the `tidal` command line tool and MCP server, see [TidalSwiftCLI](https://github.com/melgu/TidalSwiftCLI).
- **[Tonal](https://ton.al)**, the International Classical Music Database, inspired the interface.
- **[GRDB](https://github.com/groue/GRDB.swift)** by Gwendal Roué stores the offline library.

## License

Tondal is licensed under the [GNU General Public License v3.0](LICENSE), like TidalSwift.
