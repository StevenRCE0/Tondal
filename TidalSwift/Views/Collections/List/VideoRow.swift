//
//  VideoRow.swift
//  TidalSwift
//

import SwiftUI
import TidalSwiftLib

struct VideoRow: View {
    let video: Video
    let showArtist: Bool
    let showAlbum: Bool
    let rowWidth: CGFloat
    let session: Session

    @Environment(ViewState.self) private var viewState
    @Environment(Offline.self) private var offline
    @Environment(LibraryState.self) private var library

    @State private var isHovered = false

    private var widths: ColumnWidths {
        ColumnWidths(
            rowWidth: rowWidth,
            showArtist: showArtist,
            showAlbum: showAlbum,
            showCover: true
        )
    }

    var body: some View {
        HStack {
            HStack {
                HStack {
                    if !widths.showsCover {
                        // Too narrow for the artwork
                    } else if let imageUrl = video.imageUrl(
                        session: session,
                        resolution: 160
                    ) {
                        AsyncImage(url: imageUrl, maxPixelSize: 80)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 30, height: 30)
                            .clipped()
                            .cornerRadius(Artwork.cornerRadius)
                            .accessibilityHidden(true)
                    } else {
                        Rectangle()
                            .fill(.black)
                            .frame(width: 30, height: 30)
                            .cornerRadius(Artwork.cornerRadius)
                    }
                    titleTextWithBadges(
                        video.title,
                        badges: Badges(for: video, showsVideoIcon: true, isOffline: offline.isVideoOffline(video: video))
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
                duration: video.duration,
                isInLibrary: library.contains(video: video),
                isHovered: isHovered
            ) {
                library.add(video: video)
            }
        }
        .foregroundStyle(video.streamReady ? .primary : .secondary)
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
