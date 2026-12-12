import SwiftUI

struct VideoRow: View {
    let video: MediaVideo
    let showArtist: Bool
    let showAlbum: Bool
    let rowWidth: CGFloat
    var editing: RowEditing? = nil

    @Environment(ViewState.self) private var viewState
    @Environment(Offline.self) private var offline: Offline?
    @Environment(LibraryState.self) private var library
    @Environment(AccountBrowser.self) private var browser

    @State private var isHovered = false

    private var widths: ColumnWidths {
        ColumnWidths(
            rowWidth: rowWidth - (editing != nil ? ColumnWidths.editingControlsWidth : 0),
            showArtist: showArtist,
            showAlbum: showAlbum,
            showCover: true
        )
    }

    var body: some View {
        HStack {
            if let editing {
                RowDragHandle(editing: editing)
            }
            HStack {
                HStack {
                    if widths.showsCover, let imageUrl = browser.artworkURL(video.artwork, size: 160) {
                        AsyncImage(url: imageUrl, maxPixelSize: 80)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 30, height: 30)
                            .clipped()
                            .cornerRadius(Artwork.cornerRadius)
                            .accessibilityHidden(true)
                    } else if widths.showsCover {
                        Rectangle()
                            .fill(.black)
                            .frame(width: 30, height: 30)
                            .cornerRadius(Artwork.cornerRadius)
                    }
                    titleTextWithBadges(
                        video.title,
                        badges: Badges(for: video, showsVideoIcon: true, isOffline: offline?.isOffline(video: video.id) ?? false)
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.trailing, ListRow.columnGap)
                .frame(width: widths.title, alignment: .leading)
                .help("\(video.title) – \(video.artists.formArtistString())")
                if widths.showsArtist {
                    Text(video.artists.formArtistString())
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, ListRow.columnGap)
                        .frame(
                            width: widths.artist,
                            alignment: .leading
                        )
                        .help(video.artists.formArtistString())
                }
                if widths.showsAlbum {
                    Spacer(minLength: 0)
                        .frame(width: widths.album)
                }
            }
            Spacer(minLength: 0)
            RowDurationCell(
                duration: Int(video.duration.rounded()),
                isInLibrary: !library.isEditable || library.contains(video.id),
                isHovered: isHovered && editing == nil
            ) {
                library.add(video: video)
            }
            if let editing {
                RowRemoveButton(title: video.title, editing: editing)
            }
        }
        .foregroundStyle(video.availability.isPlayable ? .primary : .secondary)
        .frame(minHeight: 30)
        .padding(.vertical, ListRow.verticalPadding)
        .contentShape(.rect)
        .onHover { hovering in
            withAnimation(Hover.animation) {
                isHovered = hovering
            }
        }
    }
}
