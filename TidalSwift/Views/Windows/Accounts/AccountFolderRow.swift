#if os(macOS)
import SwiftUI

struct AccountFolderRow: View {
    let title: LocalizedStringKey
    let folder: URL?
    let isDefaultFolder: Bool
    var isBusy = false
    let resetTitle: LocalizedStringKey
    let moreLabel: LocalizedStringKey
    let onShow: () -> Void
    let onChange: () -> Void
    let onReset: () -> Void

    var body: some View {
        LabeledContent(title) {
            Button(
                "Show in Finder",
                systemImage: "magnifyingglass.circle.fill",
                action: onShow
            )
            .buttonStyle(.plain)
            .labelStyle(.iconOnly)
            .disabled(folder == nil)

            Text(folder?.path(percentEncoded: false) ?? "–")
                .lineLimit(1)
                .truncationMode(.middle)

            Menu {
                Button("Change…", action: onChange)
                    .disabled(isBusy)
                Button(resetTitle, action: onReset)
                    .disabled(isDefaultFolder || isBusy)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .tint(.secondary)
            .fixedSize()
            .help("More")
            .accessibilityLabel(moreLabel)
        }
    }
}

#Preview {
    Form {
        AccountFolderRow(
            title: "Folder",
            folder: URL(filePath: "/Users/alex/Music/Tidal"),
            isDefaultFolder: false,
            resetTitle: "Move Back to Default Folder",
            moreLabel: "More download folder settings",
            onShow: {},
            onChange: {},
            onReset: {}
        )
    }
    .formStyle(.grouped)
    .frame(width: 560, height: 120)
}
#endif
