import SwiftUI

struct CollectionSortOption<Selection: Hashable>: Identifiable {
    let id = UUID()
    let title: String
    let value: Selection
}

struct CollectionControlBar<
    TitleContent: View,
    TrailingContent: View,
    FilterColumns: View
>: View {
    let subtitle: String?
    var hasActiveFilters: Bool = false
    var showsGridSizeSlider: Bool = true
    var showsCovers: Binding<Bool>? = nil
    var onResetFilters: (() -> Void)? = nil
    @ViewBuilder let titleContent: () -> TitleContent
    @ViewBuilder let trailingContent: () -> TrailingContent
    @ViewBuilder let filterColumns: () -> FilterColumns

    @State private var isExpanded = false
    @AppStorage("GridItemSize") private var gridItemSize: Double = 170
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isFirstColumn) private var isFirstColumn
    @Environment(\.leadingTitlebarControlsEnd) private var titlebarControlsEnd

    private var headerLeadingPadding: CGFloat {
        HeaderTitleStack<EmptyView, EmptyView>.leadingPadding(
            isFirstColumn: isFirstColumn,
            titlebarControlsEnd: titlebarControlsEnd
        )
    }

    private var solidBackground: Color {
        #if canImport(AppKit)
            Color(nsColor: .windowBackgroundColor)
        #else
            Color(.systemBackground)
        #endif
    }

    private static var shadowExtent: CGFloat {
        PlayerBar.panelDominantShadow.blur * 3
    }

    var body: some View {
        VStack(spacing: 0) {
            headerRow
                .background(solidBackground)
            Divider()
        }
        .background(alignment: .bottom) {
            ZStack(alignment: .top) {
                if isExpanded {
                    VStack(spacing: 0) {
                        expandedPanel
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Divider()
                    }
                    .background {
                        Rectangle()
                            .fill(solidBackground)
                            .padding(.horizontal, -Self.shadowExtent)
                            .shadow(
                                color: PlayerBar.panelDominantShadow.colour,
                                radius: PlayerBar.panelDominantShadow.blur
                            )
                    }
                    .padding(.bottom, Self.shadowExtent)
                    .transition(.move(edge: .top))
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .clipped()
            .fixedSize(horizontal: false, vertical: true)
            .alignmentGuide(.bottom) { $0[.top] }
            .allowsHitTesting(isExpanded)
        }
        .zIndex(1)
    }

    private var headerRow: some View {
        HStack(spacing: Header.spacing) {
            HeaderTitleStack {
                titleContent()
            } subtitle: {
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)

            HStack(spacing: Header.itemSpacing) {
                trailingContent()

                if !isExpanded && hasActiveFilters, let onResetFilters {
                    Button("Reset", action: onResetFilters)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .font(.system(size: 12))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .help("Clear all active filters")
                }

                expandButton
            }
            .foregroundStyle(.secondary)
        }
        .dimsInInactiveWindow()
        .padding(.leading, headerLeadingPadding)
        .padding(.trailing, Column.contentInset)
        .frame(height: Column.headerHeight)
    }

    private var expandButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : Expansion.animation) {
                isExpanded.toggle()
            }
        } label: {
            HStack(spacing: Inline.spacing) {
                Text("Filter")
                    .font(.system(size: 12))
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .medium))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.vertical, Header.controlPadding)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            isExpanded
                ? "Hide filters and sort options"
                : "Show filters and sort options"
        )
        .help(
            isExpanded
                ? "Hide filters and sort options"
                : "Show filters and sort options"
        )
    }

    private var expandedPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsGridSizeSlider || showsCovers != nil
                || onResetFilters != nil
            {
                HStack(spacing: Header.spacing) {
                    Spacer(minLength: 0)

                    if showsGridSizeSlider {
                        HStack(spacing: Inline.spacing) {
                            Image(systemName: "square.grid.2x2")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Slider(value: $gridItemSize, in: 120...260, step: 5)
                                .controlSize(.small)
                                .frame(width: 110)
                                .help("Adjust grid item size")
                        }
                    }

                    if let showsCovers {
                        Toggle("Show album cover", isOn: showsCovers)
                            #if canImport(AppKit)
                                .toggleStyle(.checkbox)
                            #endif
                            .controlSize(.small)
                            .font(.system(size: 12))
                    }

                    if let onResetFilters {
                        Button("Reset Filters", action: onResetFilters)
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(
                                hasActiveFilters
                                    ? Color.accentColor : .secondary
                            )
                            .disabled(!hasActiveFilters)
                    }
                }
            }

            HStack(alignment: .top, spacing: Header.filterColumnSpacing) {
                filterColumns()
            }
        }
        .padding(.horizontal, Column.contentInset)
        .padding(.vertical, 14)
    }
}

extension CollectionControlBar
where TitleContent == CollectionTitleText, TrailingContent == EmptyView {
    init(
        title: String,
        summaryDescription: String = "",
        subtitle: String?,
        hasActiveFilters: Bool = false,
        showsGridSizeSlider: Bool = true,
        showsCovers: Binding<Bool>? = nil,
        onResetFilters: (() -> Void)? = nil,
        @ViewBuilder filterColumns: @escaping () -> FilterColumns
    ) {
        self.subtitle = subtitle
        self.hasActiveFilters = hasActiveFilters
        self.showsGridSizeSlider = showsGridSizeSlider
        self.showsCovers = showsCovers
        self.onResetFilters = onResetFilters
        self.titleContent = {
            CollectionTitleText(
                title: title,
                summaryDescription: summaryDescription
            )
        }
        self.trailingContent = { EmptyView() }
        self.filterColumns = filterColumns
    }
}

extension CollectionControlBar where TitleContent == CollectionTitleText {
    init(
        title: String,
        summaryDescription: String = "",
        subtitle: String?,
        hasActiveFilters: Bool = false,
        showsGridSizeSlider: Bool = true,
        showsCovers: Binding<Bool>? = nil,
        onResetFilters: (() -> Void)? = nil,
        @ViewBuilder trailingContent: @escaping () -> TrailingContent,
        @ViewBuilder filterColumns: @escaping () -> FilterColumns
    ) {
        self.subtitle = subtitle
        self.hasActiveFilters = hasActiveFilters
        self.showsGridSizeSlider = showsGridSizeSlider
        self.showsCovers = showsCovers
        self.onResetFilters = onResetFilters
        self.titleContent = {
            CollectionTitleText(
                title: title,
                summaryDescription: summaryDescription
            )
        }
        self.trailingContent = trailingContent
        self.filterColumns = filterColumns
    }
}
