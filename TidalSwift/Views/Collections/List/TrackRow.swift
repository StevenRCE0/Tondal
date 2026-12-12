import SwiftUI

struct TrackRow: View {
    let track: MediaTrack
    let showCover: Bool
    let showsTrackNumber: Bool
    let showArtist: Bool
    let showAlbum: Bool
    let trackNumber: Int?
    let rowWidth: CGFloat
    let isCurrentTrack: Bool
    let isOffline: Bool
    let isInLibrary: Bool
    let movementTitle: String?
    let opensLinks: Bool
    let editing: RowEditing?

    private let widths: ColumnWidths

    @State private var isHovered = false

    @Environment(ViewState.self) private var viewState
    @Environment(\.columnID) private var columnID
    @Environment(LibraryState.self) private var library
    @Environment(AccountBrowser.self) private var browser

    init(
        track: MediaTrack,
        showCover: Bool = false,
        showsTrackNumber: Bool = true,
        showArtist: Bool,
        showAlbum: Bool,
        trackNumber: Int? = nil,
        rowWidth: CGFloat,
        isCurrentTrack: Bool,
        isOffline: Bool,
        isInLibrary: Bool,
        movementTitle: String? = nil,
        opensLinks: Bool = true,
        editing: RowEditing? = nil
    ) {
        self.editing = editing
        self.track = track
        self.showCover = showCover
        self.showsTrackNumber = showsTrackNumber
        self.showArtist = showArtist
        self.showAlbum = showAlbum
        if let trackNumber = trackNumber {
            self.trackNumber = trackNumber + 1
        } else {
            self.trackNumber = nil
        }
        self.rowWidth = rowWidth
        self.isCurrentTrack = isCurrentTrack
        self.isOffline = isOffline
        self.isInLibrary = isInLibrary
        self.movementTitle = movementTitle
        self.opensLinks = opensLinks
        self.widths = ColumnWidths(
            rowWidth: rowWidth - (editing != nil ? ColumnWidths.editingControlsWidth : 0),
            showArtist: showArtist,
            showAlbum: showAlbum,
            showCover: showCover
        )
    }

    var body: some View {
        HStack {
            if let editing {
                RowDragHandle(editing: editing)
            }
            HStack {
                HStack(spacing: ListRow.spacing) {
                    leadingIndicator
                    titleText
                        .lineSpacing(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.trailing, ListRow.columnGap)
                .frame(width: widths.title, alignment: .leading)
                .help(movementTitle != nil ? track.title : "")
                if widths.showsArtist {
                    artistColumn
                        .padding(.trailing, ListRow.columnGap)
                        .frame(
                            width: widths.artist,
                            alignment: .leading
                        )
                }
                if widths.showsAlbum {
                    albumColumn
                        .padding(.trailing, ListRow.columnGap)
                        .frame(
                            width: widths.album,
                            alignment: .leading
                        )
                }
            }
            Spacer(minLength: 0)
            RowDurationCell(
                duration: Int(track.duration.rounded()),
                isInLibrary: isInLibrary,
                isHovered: isHovered && editing == nil
            ) {
                library.add(track: track)
            }
            if let editing {
                RowRemoveButton(title: track.title, editing: editing)
            }
        }
        .foregroundStyle(track.isPlayable ? .primary : .secondary)
        .frame(minHeight: widths.showsCover ? 32 : 24)
        .padding(8)
        .padding(.leading, movementTitle != nil ? 12 : 0)
        .contentShape(.rect)
        .onHover { hovering in
            withAnimation(Hover.animation) {
                isHovered = hovering
            }
        }
    }

    @ViewBuilder private var leadingIndicator: some View {
        if widths.showsCover {
            ZStack {
                if let coverUrl = browser.artworkURL(track.album?.artwork, size: 80) {
                    AsyncImage(url: coverUrl, maxPixelSize: 80)
                        .frame(width: 30, height: 30)
                        .cornerRadius(Artwork.cornerRadius)
                        .accessibilityHidden(true)
                } else {
                    Rectangle()
                        .fill(Artwork.placeholder)
                        .frame(width: 30, height: 30)
                        .cornerRadius(Artwork.cornerRadius)
                }
                if isCurrentTrack {
                    Artwork.scrim
                        .frame(width: 30, height: 30)
                        .cornerRadius(Artwork.cornerRadius)
                    Image(systemName: "waveform.mid")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.white)
                        .symbolEffect(
                            .variableColor.iterative
                                .dimInactiveLayers.nonReversing,
                            options: .repeat(.continuous)
                        )
                        .help("Now Playing")
                        .accessibilityLabel("Now Playing")
                        .frame(width: 16, height: 16)
                }
            }
        } else if isCurrentTrack {
            Image(systemName: "waveform.mid")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .symbolEffect(
                    .variableColor.iterative.dimInactiveLayers
                        .nonReversing,
                    options: .repeat(.continuous)
                )
                .help("Now Playing")
                .accessibilityLabel("Now Playing")
                .frame(width: 16, height: 16)
        } else if showsTrackNumber {
            Text("\(trackNumber ?? track.trackNumber ?? 0)")
                .font(
                    .system(size: 10, weight: .medium).monospaced()
                )
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
                .overlay(
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(.secondary, lineWidth: 1)
                )
        } else {
            Color.clear
                .frame(width: 16, height: 16)
        }
    }

    @ViewBuilder private var artistColumn: some View {
        if opensLinks && editing == nil {
            HeaderArtistsLink(artists: track.artists, placement: .listRow)
        } else {
            Text(track.artists.formArtistString())
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var albumColumn: some View {
        if let album = track.album {
            if opensLinks && editing == nil {
                Button {
                    viewState.navigate(
                        to: [.album(album)],
                        from: columnID
                    )
                } label: {
                    Text(album.title)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.hoverUnderline)
            } else {
                Text(album.title)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var titleText: Text {
        titleTextWithBadges(
            movementTitle ?? track.title,
            subtitle: track.version,
            badges: Badges(for: track, isOffline: isOffline)
        )
    }
}
