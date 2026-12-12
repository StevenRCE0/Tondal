import AppIntents
import AppKit
import SwiftUI
import WidgetKit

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

struct PlayAlbumIntent: AppIntent {
    static let title: LocalizedStringResource = "Play Album in Tondal"
    static let isDiscoverable = false

    @Parameter(title: "Album")
    var albumId: Int

    @Parameter(title: "Account")
    var accountId: String?

    init() {}

    init(albumId: Int, accountId: UUID?) {
        self.albumId = albumId
        self.accountId = accountId?.uuidString
    }

    func perform() async throws -> some IntentResult {
        WidgetShared.play(albumId: albumId, accountID: accountId.flatMap(UUID.init(uuidString:)))
        return .result()
    }
}

struct RandomAlbumEntry: TimelineEntry {
    let date: Date
    let accountId: UUID?
    let album: WidgetShared.AlbumSnapshot?
    let cover: NSImage?

    static let placeholder = RandomAlbumEntry(
        date: .now,
        accountId: nil,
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
        let accountId = WidgetShared.resolvedAccountID(configuration.account?.id)
        let album = Self.album(
            inSlot: Self.slot(of: .now, minutes: minutes),
            minutes: minutes,
            from: Self.libraryAlbums(for: accountId)
        )
        return RandomAlbumEntry(
            date: .now,
            accountId: accountId,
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
        let accountId = WidgetShared.resolvedAccountID(configuration.account?.id)
        let albums = Self.libraryAlbums(for: accountId)
        let firstSlot = Self.slot(of: .now, minutes: minutes)
        var entries: [RandomAlbumEntry] = []
        for slot in firstSlot..<firstSlot + count {
            let album = Self.album(inSlot: slot, minutes: minutes, from: albums)
            entries.append(
                RandomAlbumEntry(
                    date: Self.start(ofSlot: slot, minutes: minutes),
                    accountId: accountId,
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

    private static func libraryAlbums(for accountId: UUID?) -> [WidgetShared.AlbumSnapshot] {
        WidgetShared.albums(for: accountId).sorted { $0.id < $1.id }
    }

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
        .widgetURL(entry.album.flatMap { WidgetShared.url(forAlbum: $0.id) })
    }

    private func small(_ album: WidgetShared.AlbumSnapshot) -> some View {
        cover
            .overlay(alignment: .topTrailing) {
                ZStack {
                    Button(intent: PlayAlbumIntent(albumId: album.id, accountId: entry.accountId)) {
                        smallPlayGlyph
                            .foregroundStyle(.white)
                            .blendMode(.exclusion)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Play")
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

    private func medium(_ album: WidgetShared.AlbumSnapshot) -> some View {
        HStack(spacing: 14) {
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
                Button(intent: PlayAlbumIntent(albumId: album.id, accountId: entry.accountId)) {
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
        accountId: nil,
        album: WidgetShared.AlbumSnapshot(
            id: 0,
            title: "大乌苏",
            artist: "王宝 & 正午阳光乐队",
            coverUrl: nil
        ),
        cover: nil
    )
}
