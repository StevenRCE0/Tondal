//
//  TidalWidget.swift
//  TidalWidget
//
//  Created by 砚渤 on 10/12/2026.
//

import AppIntents
import AppKit
import SwiftUI
import WidgetKit

/// Suggests a random album from the library, another one every interval set under Edit Widget
struct TidalWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: WidgetShared.randomAlbumKind,
            intent: RandomAlbumConfiguration.self,
            provider: RandomAlbumProvider()
        ) { entry in
            RandomAlbumView(entry: entry)
        }
        .configurationDisplayName("Random Album")
        .description("Suggests an album from your library.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

/// The widget's Play button, which plays the album in Tondal without bringing it forward
struct PlayAlbumIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Album in Tondal"
    static let isDiscoverable = false

    @Parameter(title: "Album")
    var albumId: Int

    init() {}

    init(albumId: Int) {
        self.albumId = albumId
    }

    func perform() async throws -> some IntentResult {
        WidgetShared.play(albumId: albumId)
        return .result()
    }
}

struct RandomAlbumEntry: TimelineEntry {
    let date: Date
    let album: WidgetShared.AlbumSnapshot?
    /// Loaded with the timeline, as a widget's view can't load images itself
    let cover: NSImage?

    static let placeholder = RandomAlbumEntry(
        date: .now,
        album: WidgetShared.AlbumSnapshot(
            id: 0,
            title: "Album Title",
            artist: "Artist",
            coverUrl: nil
        ),
        cover: nil
    )
}

struct RandomAlbumProvider: AppIntentTimelineProvider {
    /// A timeline holds the albums of a few hours at most, so a short interval doesn't load many covers at once,
    /// and gets made anew after, a reload WidgetKit's daily budget easily allows
    private static let maxEntries = 12
    private static let timelineMinutes = 180

    func placeholder(in context: Context) -> RandomAlbumEntry {
        .placeholder
    }

    func snapshot(
        for configuration: RandomAlbumConfiguration,
        in context: Context
    ) async -> RandomAlbumEntry {
        let minutes = configuration.refresh.minutes
        let album = Self.album(
            inSlot: Self.slot(of: .now, minutes: minutes),
            minutes: minutes,
            from: Self.libraryAlbums
        )
        return RandomAlbumEntry(
            date: .now,
            album: album,
            cover: await Self.cover(of: album)
        )
    }

    func timeline(
        for configuration: RandomAlbumConfiguration,
        in context: Context
    ) async -> Timeline<RandomAlbumEntry> {
        let minutes = configuration.refresh.minutes
        let count = max(1, min(Self.maxEntries, Self.timelineMinutes / minutes))
        let albums = Self.libraryAlbums
        let firstSlot = Self.slot(of: .now, minutes: minutes)
        var entries: [RandomAlbumEntry] = []
        for slot in firstSlot..<firstSlot + count {
            let album = Self.album(inSlot: slot, minutes: minutes, from: albums)
            entries.append(
                RandomAlbumEntry(
                    date: Self.start(ofSlot: slot, minutes: minutes),
                    album: album,
                    cover: await Self.cover(of: album)
                )
            )
        }
        return Timeline(
            entries: entries,
            policy: .after(
                Self.start(ofSlot: firstSlot + count, minutes: minutes)
            )
        )
    }

    // MARK: - Stable Picks

    // Each interval of local time, cut down from the timestamp, has its album, picked from the slot's number. So the widget
    // keeps it while the timeline is made anew, like when the app starts, and widgets with the same interval agree.

    /// In the order of their IDs, which a new sort order in the app doesn't change
    private static var libraryAlbums: [WidgetShared.AlbumSnapshot] {
        WidgetShared.albums.sorted { $0.id < $1.id }
    }

    /// The number of the interval the date falls in, counted in local time, so a day starts at midnight
    private static func slot(of date: Date, minutes: Int) -> Int {
        let localSeconds =
            date.timeIntervalSince1970
            + TimeInterval(TimeZone.current.secondsFromGMT(for: date))
        return Int((localSeconds / TimeInterval(minutes * 60)).rounded(.down))
    }

    private static func start(ofSlot slot: Int, minutes: Int) -> Date {
        let localSeconds = TimeInterval(slot * minutes * 60)
        let date = Date(timeIntervalSince1970: localSeconds)
        return date.addingTimeInterval(
            -TimeInterval(TimeZone.current.secondsFromGMT(for: date))
        )
    }

    /// The slot's album. One that would repeat the slot before's is the next one instead, as long as there are others.
    private static func album(
        inSlot slot: Int,
        minutes: Int,
        from albums: [WidgetShared.AlbumSnapshot]
    ) -> WidgetShared.AlbumSnapshot? {
        guard !albums.isEmpty else { return nil }
        var index = pick(slot: slot, minutes: minutes, count: albums.count)
        if albums.count > 1,
            index == pick(slot: slot - 1, minutes: minutes, count: albums.count)
        {
            index = (index + 1) % albums.count
        }
        return albums[index]
    }

    /// SplitMix64 of the slot and interval, the same in every process, unlike Swift's `Hasher`
    private static func pick(slot: Int, minutes: Int, count: Int) -> Int {
        var z =
            UInt64(bitPattern: Int64(slot)) &* 31 &+ UInt64(minutes)
            &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Int(z % UInt64(count))
    }

    private static func cover(of album: WidgetShared.AlbumSnapshot?) async
        -> NSImage?
    {
        guard let url = album?.coverUrl,
            let (data, _) = try? await URLSession.shared.data(from: url)
        else {
            return nil
        }
        return NSImage(data: data)
    }
}

struct RandomAlbumView: View {
    let entry: RandomAlbumEntry

    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderMode

    var body: some View {
        Group {
            if let album = entry.album {
                switch family {
                case .systemMedium:
                    medium(album)
                default:
                    small(album)
                }
            } else {
                Text("Add albums to your library in Tondal to see them here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(alignment: .trailing) {
            if family == .systemMedium {
                logo
                    .aspectRatio(1, contentMode: .fit)
                    .widgetAccentable()
                    .foregroundStyle(
                        Color.primary.opacity(
                            renderMode == .fullColor ? 0.05 : 0.1
                        )
                    )
                    .mask {
                        LinearGradient(
                            colors: [.black.opacity(0), .black],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    }
            }
        }
        .containerBackground(for: .widget) {
            Color(nsColor: .windowBackgroundColor)
        }
        // Opens the album, only the Play button plays it
        .widgetURL(entry.album.flatMap { WidgetShared.url(forAlbum: $0.id) })
    }

    /// The cover, with the logo faint over its middle and the title over its bottom
    private func small(_ album: WidgetShared.AlbumSnapshot) -> some View {
        cover
            .overlay(alignment: .topTrailing) {
                // Blended with the cover, so neither step goes in a group of its own:
                // first the exclusion inverts the cover under the button
                ZStack {
                    Button(intent: PlayAlbumIntent(albumId: album.id)) {
                        smallPlayGlyph
                            .foregroundStyle(.white)
                            .blendMode(.exclusion)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play")
                    // then a gray copy takes the colour out of the result, so the button is gray on any cover
                    smallPlayGlyph
                        .foregroundStyle(.gray)
                        .blendMode(.saturation)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .padding(10)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(album.title)
                        .font(.serifHeading(size: 14))
                        .lineLimit(2)
                    Text(album.artist)
                        .font(.system(size: 11))
                        .opacity(0.8)
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .shadow(radius: 2)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .bottom) {
                    logo
                        .mask {
                            LinearGradient(
                                colors: [.black.opacity(0), .black],
                                startPoint: .center,
                                endPoint: .bottom
                            )
                        }
                        .foregroundStyle(.white.opacity(0.16))
                        .blendMode(.plusLighter)
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.4)],
                        startPoint: .center,
                        endPoint: .bottom
                    )

                }
                .widgetAccentable()
            }
    }

    /// The cover next to the title and artist
    private func medium(_ album: WidgetShared.AlbumSnapshot) -> some View {
        HStack(spacing: 14) {
            // A square as tall as the widget, which the cover fills and is cut to. It's laid out first, so the
            // width the text and the spacer share doesn't shrink it.
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .frame(maxHeight: .infinity)
                .overlay {
                    cover
                }
                .clipped()
                .layoutPriority(1)
            VStack(alignment: .leading, spacing: 4) {
                Text(album.title)
                    .font(.serifHeading(size: 17))
                    .lineLimit(3)
                Text(album.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Button(intent: PlayAlbumIntent(albumId: album.id)) {
                    Label("Play", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .foregroundStyle(
                            renderMode == .fullColor ? AnyShapeStyle(
                                .background
                            ) : AnyShapeStyle(
                                .primary
                            )
                        )
                        .background(
                            renderMode == .fullColor ? AnyShapeStyle(
                                .tertiary
                            ) : AnyShapeStyle(
                                .quaternary
                            ), in: .capsule)
                }
                .buttonStyle(.plain)
                .padding(.top)
            }
            .padding(.vertical)
            .padding(.trailing)
            .padding(.leading, 4)
            Spacer(minLength: 0)
        }
    }

    private var smallPlayGlyph: some View {
        Image(systemName: "play.circle.fill")
            .font(.system(size: 28, weight: .semibold))
    }

    private var logo: some View {
        Image("Logo")
            .resizable()
            .widgetAccentedRenderingMode(.accentedDesaturated)
            .scaledToFill()
            .accessibilityHidden(true)
    }

    private var cover: some View {
        Group {
            if let image = entry.cover {
                Image(nsImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.accentedDesaturated)
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.largeTitle)
                            .foregroundStyle(.tertiary)
                    }
            }
        }
        .widgetAccentable()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

#Preview(as: .systemSmall) {
    TidalWidget()
} timeline: {
    RandomAlbumEntry.placeholder
}

#Preview(as: .systemMedium) {
    TidalWidget()
} timeline: {
    RandomAlbumEntry(
        date: .now,
        album: WidgetShared.AlbumSnapshot(
            id: 0,
            title: "大乌苏",
            artist: "王宝 & 正午阳光乐队",
            coverUrl: nil
        ),
        cover: nil
    )
}
