<img src="docs/assets/icon.png" alt="Tondal icon" width="128">

# Tondal

**Native music software for macOS — built for serious listening and free expedition across streaming services.**

Download Tondal at **[tondal.rcex.live](https://tondal.rcex.live)**.

> [!NOTE]
> **Shoutouts & Roots**
> Tondal stands on the shoulders of [TidalSwift](https://github.com/melgu/TidalSwift) and [TidalSwiftLib](https://github.com/melgu/TidalSwiftLib). Its visual style owe their inspiration to **[Tonal](https://ton.al)**, the International Classical Music Database.

---

## Philosophy

Most streaming apps treat music as a feed to scroll past — and every click replaces what you were just looking at. **Tondal** is designed around two ideas that belong together:

- **Free expedition.** Built around a **horizontal multi-column navigation model** inspired by Miller columns and [Tonal](https://ton.al), every artist, album, playlist, and track opens in a resizable column beside where you came from. Your trail stays open side by side, so you can follow a conductor, a mastering engineer, or a featured artist without ever losing your place.
- **Serious listening.** Bit-perfect hardware output, transparent signal-path inspection, classical work & movement structure, full production credits, and distraction-free synced lyrics — all presented with the clarity of a reference catalog.

> [!IMPORTANT]
> Tondal is an unofficial client and is not affiliated with TIDAL. A TIDAL subscription is required for TIDAL playback.

---

## The Navigation Model

Tondal replaces single-page drill-down with a **spatial, multi-column stack** organized into four hierarchy tiers:

1. **Collections & Search** — Search, New Releases, My Mixes, and your Favorites.
2. **Artist** — Discography, top tracks, and biography.
3. **Album / Playlist / Mix** — Tracklists, release metadata, and credits.
4. **Track Inspector** — Synced lyrics, full liner notes, and track info.

- **Never lose context:** Opening an album from your library places it right next to the grid. Opening a track's lyrics or clicking a credited artist extends or updates the trail from that column without blowing away where you started.
- **Hierarchy-aware jumps:** Jumping from a leaf (like an artist link in a track's credits) automatically places the intermediate tiers in order so your path stays coherent.
- **Resizable & keyboard-friendly:** Drag any column divider to resize it, scroll horizontally across your session, press `Esc` to step back, or snap back to your root collection in one click.

---

## Screenshots

### Library & Expedition
Browse thousands of saved albums, tracks, playlists, and artists in a clean native grid with live counts, instant sorting, and multi-criteria filters (era, audio format, release type, explicit status, and more).

![Favorite Albums Grid](docs/screenshots/collections.png)

### Multi-Column Album View
Opening an album keeps your collection right beside it — tracklist, Hi-Res Lossless format metadata, release date, total runtime, and clickable artist and label credits all visible at once.

![Album View](docs/screenshots/album.png)

### Live Lyrics & Full Credits
Follow time-synced lyrics in a dedicated serif reading view while inspecting complete liner notes — from primary artists and composers to mastering, mixing, A&R, and artwork credits.

![Live Lyrics and Credits](docs/screenshots/lyrics.png)

### Direct Mode & Audio Device Inspector
Take full control of your macOS audio output. Inspect every connected device's supported bit depths and sample rates, see what is currently playing versus what the hardware is set to, and enable **Direct Mode** (automatic sample-rate & bit-depth matching) and **Exclusive (Hog) Mode** for bit-perfect playback.

![Audio Device Inspector](docs/screenshots/device.png)

---

## Highlights

- **Bit-Perfect Audio Output:** Built-in CoreAudio device manager with per-stream sample rate and bit depth matching, Exclusive (Hog) Mode, and a live Audio Device Inspector.
- **Hi-Res Lossless & Spatial Audio:** Full support for Hi-Res Lossless (MAX) and Dolby Atmos playback.
- **Classical Music Aware:** Automatically parses composer, work, and movement from track titles, groups multi-movement works together, and keeps movements intact and in order during shuffle.
- **Rich Liner Notes & Live Lyrics:** Dedicated inspector views for time-synced lyrics, detailed production credits with clickable artist navigation, and artist biographies.
- **Fast Filtering & Sorting:** Filter collections by release era, audio format (Hi-Res, Dolby Atmos, 360 RA), release type, explicit content, duration, and more.
- **SQLite-Backed Offline Library:** Favorites and offline media are stored in a local SQLite database via [GRDB](https://github.com/groue/GRDB.swift) and synced in the background, keeping the UI smooth even with large libraries — alongside direct local downloads.
- **Multi-Provider Architecture:** The app communicates with music services through a provider-neutral `StreamingService` protocol. TIDAL is the first implemented provider; the architecture is built to welcome more (see [docs/streaming-services.md](docs/streaming-services.md)).

---

## Building from Source

Prebuilt releases are not distributed yet. To build Tondal locally:

1. Install [Git LFS](https://git-lfs.com) (images and the app icon are tracked with LFS).
2. Clone the repository and open `TidalSwift.xcodeproj` in **Xcode 26** or later.
3. Select and run the `TidalSwift` scheme (**macOS 15** or later).

Xcode resolves Swift Package Manager dependencies automatically, including Tondal's fork of [TidalSwiftLib](https://github.com/StevenRCE0/TidalSwiftLib) and [GRDB.swift](https://github.com/groue/GRDB.swift).

---

## NetEase Cloud Music

NetEase support is experimental and uses [a sanitized version of NeteaseCloudMusicAPI-Swift](https://github.com/StevenRCE0/NeteaseCloudMusicAPI-Swift). The features meant to get around NetEase's restrictions, such as "unblocking" tracks through third-party sources, download links and address spoofing, are removed from its code, not just turned off. Tondal plays only what NetEase streams to your own account. It is not affiliated with NetEase.

---

## Contributing

- Browse [docs/](docs) for architecture notes on offline sync, audio loudness, and UI patterns.
- To add a new streaming provider, start with [docs/streaming-services.md](docs/streaming-services.md).

---

## Acknowledgements

- **Melvin Gundlach ([@melgu](https://github.com/melgu))** — creator of [TidalSwift](https://github.com/melgu/TidalSwift) and [TidalSwiftLib](https://github.com/melgu/TidalSwiftLib).
- **[Tonal](https://ton.al)** — the International Classical Music Database, whose design language inspired Tondal's interface.
- **[GRDB.swift](https://github.com/groue/GRDB.swift)** by Gwendal Roué — powers the local offline database.
- **Lincb522** — author of the original NeteaseCloudMusicAPI-Swift.
- **[OpenSonos](https://github.com/omerkunul/opensonos)** by [@omerkunul](https://github.com/omerkunul) — powers Sonos playback.

---

## License

Tondal is licensed under the [GNU General Public License v3.0](LICENSE).

Tondal is its own app, but it shares some code with [TidalSwift](https://github.com/melgu/TidalSwift) by Melvin Gundlach, which is also licensed under GPLv3. Source files that contain his code keep his copyright notice.
