import CoreGraphics

/// How a row's width is shared out among its columns, in points.
///
/// The duration keeps the width it needs, and the text columns share the rest by weight,
/// the title getting the most. A column that would get narrower than it reads well goes, the album first,
/// then the artist, and in a very narrow list the artwork goes too.
struct ColumnWidths {
    let title: CGFloat
    /// Zero while hidden
    let artist: CGFloat
    /// Zero while hidden
    let album: CGFloat
    let showsArtist: Bool
    let showsAlbum: Bool
    let showsCover: Bool

    /// The row's padding, the duration and the gaps around it
    private static let reservedWidth: CGFloat = 84
    static let editingControlsWidth: CGFloat = 52
    private static let minTitleWidth: CGFloat = 180
    private static let minArtistWidth: CGFloat = 110
    private static let minAlbumWidth: CGFloat = 110
    private static let titleWeight: CGFloat = 1.4
    /// Narrower lists leave out the artwork, so the title keeps its room
    private static let compactWidth: CGFloat = 400

    init(rowWidth: CGFloat, showArtist: Bool, showAlbum: Bool, showCover: Bool = false) {
        showsCover = showCover && rowWidth >= Self.compactWidth
        let available = max(rowWidth - Self.reservedWidth, 0)

        var showsArtist = showArtist
        var showsAlbum = showAlbum
        func fits() -> Bool {
            Self.minTitleWidth
                + (showsArtist ? Self.minArtistWidth : 0)
                + (showsAlbum ? Self.minAlbumWidth : 0) <= available
        }
        if !fits() { showsAlbum = false }
        if !fits() { showsArtist = false }
        self.showsArtist = showsArtist
        self.showsAlbum = showsAlbum

        let totalWeight = Self.titleWeight + (showsArtist ? 1 : 0) + (showsAlbum ? 1 : 0)
        let share = available / totalWeight
        title = share * Self.titleWeight
        artist = showsArtist ? share : 0
        album = showsAlbum ? share : 0
    }
}
