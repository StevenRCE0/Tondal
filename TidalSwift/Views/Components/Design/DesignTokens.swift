import SwiftUI

typealias BasicShadowSettings = (colour: Color, blur: CGFloat)

private let unit: CGFloat = 2

private enum Tone {
    static let faint = 0.06
    static let subtle = 0.08
    static let soft = 0.12
    static let tint = 0.18
    static let medium = 0.36
    static let strong = 0.45
    static let bold = 0.6
}

private enum Pace {
    static let quick = 0.12
    static let standard = 0.2
    static let slow = 0.35
}

enum Artwork {
    static let cornerRadius = unit
    static let placeholder = Color.primary.opacity(Tone.subtle)
    static let scrim = Color.black.opacity(Tone.strong)
    static let border = Color.primary.opacity(Tone.soft)
}

enum Selection {
    static let fill = Color.accentColor.opacity(Tone.soft)
    static let stroke = Color.accentColor.opacity(Tone.strong)
    static let strokeWidth: CGFloat = 1.5
    static let scrollAnimation = Animation.easeOut(duration: Pace.quick)
}

enum Hover {
    static let fill = Color.primary.opacity(Tone.faint)
    static let activeFill = Color.primary.opacity(Tone.subtle)
    static let animation = Animation.easeOut(duration: Pace.quick)
}

enum InactiveWindow {
    static let contentOpacity = 0.5
    static let selectedFill = Color.primary.opacity(Tone.soft)
}

enum Expansion {
    static let animation = Animation.smooth(duration: Pace.slow)
}

enum Inline {
    static let spacing = unit * 2
}

enum Metadata {
    static let lineSpacing = unit
    static let fieldSpacing = unit * 2
}

enum Column {
    static let headerHeight: CGFloat = 72
    static let contentInset = unit * 8
    static let animation = Animation.easeInOut(duration: Pace.standard)
    static let collapseAnimation = Animation.smooth(duration: Pace.slow)
}

enum Header {
    static let spacing = unit * 6
    static let itemSpacing = unit * 4
    static let controlPadding = unit * 2
    static let filterColumnSpacing = unit * 12
}

enum Filter {
    static let sectionSpacing = unit * 5
    static let itemSpacing = unit * 4
    static let optionSpacing = unit * 3
}

enum Tile {
    static let padding = unit * 3
    static let cornerRadius = unit * 3
    static let captionSpacing = unit * 3
    static let textInset = unit * 4
    static let rowInset = unit * 5
}

enum ListRow {
    static let spacing = unit * 5
    static let iconSpacing = unit * 4
    static let horizontalPadding = unit * 4
    static let verticalPadding = unit * 3
    static let columnGap = unit * 3
    static let cornerRadius = unit * 3
    static let listSpacing = unit
}

enum Sidebar {
    static let spacing = unit * 3
    static let horizontalPadding = unit * 6
    static let verticalPadding = unit * 2
}

enum Panel {
    static let sectionSpacing = unit * 8
    static let contentSpacing = unit * 6
    static let actionSpacing = unit * 6
    static let groupSpacing = unit * 5
    static let itemSpacing = unit * 4
    static let scrollAnimation = Animation.smooth(duration: Pace.slow)
}

enum Popover {
    static let padding = unit * 8
    static let columnSpacing = unit * 8
    static let contentSpacing = unit * 6
    static let indent = unit * 6
    static let sectionSpacing = unit * 5
    static let itemSpacing = unit * 4
}

enum Sheet {
    static let sectionSpacing = unit * 8
    static let contentSpacing = unit * 6
    static let itemSpacing = unit * 4
    static let fieldSpacing = unit * 3
    static let cornerRadius = unit * 4
}

enum PlayerBar {
    static let horizontalPadding = unit * 8
    static let verticalPadding = unit * 4
    static let sectionSpacing = unit * 8
    static let groupSpacing = unit * 5
    static let buttonSpacing = unit * 4
    static let cardMaxWidth: CGFloat = 520
    static let controlSpacing = unit
    static let controlPadding = unit * 4
    static let controlInset = unit
    static let controlCornerRadius = unit * 3
    static let coverSpacing = unit * 3
    static let infoPadding = unit * 4
    static let progressTrack = Color.primary.opacity(Tone.subtle)
    static let progressFill = Color.primary.opacity(Tone.strong)
    static let loadingAnimation = Animation.easeInOut(duration: Pace.standard)

    static let panelDominantShadow: BasicShadowSettings = (
        colour: Color.black.opacity(0.04),
        blur: 8
    )
    static let panelBrimShadow: BasicShadowSettings = (
        colour: Color.black.opacity(0.1),
        blur: 1
    )

    static func surfaceGradient(for colorScheme: ColorScheme) -> LinearGradient
    {
        LinearGradient(
            colors: colorScheme == .light
                ? [Color.white.opacity(0.42), Color.black.opacity(0.04)]
                : [Color.white.opacity(0.045), Color.black.opacity(0.14)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func surfaceTopHighlight(for colorScheme: ColorScheme) -> Color {
        Color.white.opacity(colorScheme == .light ? 0.55 : 0.055)
    }

    static func controlBorderStyle(for colorScheme: ColorScheme)
        -> AnyShapeStyle
    {
        AnyShapeStyle(
            LinearGradient(
                colors: [
                    Color.primary.opacity(0.15), Color.primary.opacity(0.09),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .shadow(
                .drop(
                    color: Color.white.opacity(
                        colorScheme == .light ? 0.65 : 0.06
                    ),
                    radius: 0,
                    x: 0,
                    y: 0.75
                )
            )
        )
    }

    static let raisedButtonOutset = unit

    static func activeControlGradient(for colorScheme: ColorScheme)
        -> LinearGradient
    {
        LinearGradient(
            colors: colorScheme == .light
                ? [Color.white.opacity(0.08), Color.black.opacity(0.09)]
                : [Color.white.opacity(0.05), Color.black.opacity(0.12)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func activeControlStroke(for colorScheme: ColorScheme) -> Color {
        Color.black.opacity(colorScheme == .light ? 0.12 : 0.22)
    }

    static func activeControlHighlight(for colorScheme: ColorScheme) -> Color {
        Color.white.opacity(colorScheme == .light ? 0.55 : 0.06)
    }

    static func labelStyle(for colorScheme: ColorScheme, isActive: Bool)
        -> LinearGradient
    {
        if isActive {
            return LinearGradient(
                colors: [Color.white, Color.white.opacity(0.84)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        if colorScheme == .light {
            return LinearGradient(
                colors: [Color.black.opacity(0.64), Color.black.opacity(0.42)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [Color.white.opacity(0.52), Color.white.opacity(0.70)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func iconStyle(for colorScheme: ColorScheme, isActive: Bool)
        -> AnyShapeStyle
    {
        let gradient = labelStyle(for: colorScheme, isActive: isActive)
        if isActive {
            return AnyShapeStyle(gradient)
        }
        if colorScheme == .light {
            return AnyShapeStyle(
                gradient.shadow(
                    .inner(
                        color: Color.black.opacity(0.28),
                        radius: 0.4,
                        x: 0,
                        y: 0.6
                    )
                )
            )
        }
        return AnyShapeStyle(
            gradient.shadow(
                .inner(
                    color: Color.black.opacity(0.45),
                    radius: 0.5,
                    x: 0,
                    y: 0.6
                )
            )
        )
    }

    static func iconShadowColor(for colorScheme: ColorScheme, isActive: Bool)
        -> Color
    {
        if isActive {
            return Color.black.opacity(0.28)
        }
        return colorScheme == .light
            ? Color.white.opacity(0.85) : Color.black.opacity(0.75)
    }

    static func iconShadowRadius(for colorScheme: ColorScheme, isActive: Bool)
        -> CGFloat
    {
        if isActive {
            return 0.5
        }
        return colorScheme == .light ? 0 : 0.4
    }

    static func iconShadowOffsetY(for colorScheme: ColorScheme, isActive: Bool)
        -> CGFloat
    {
        if isActive {
            return -0.5
        }
        return colorScheme == .light ? 0.75 : -0.75
    }

    static func downloadIconStyle(for colorScheme: ColorScheme) -> AnyShapeStyle
    {
        if colorScheme == .light {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.blue, Color.blue.opacity(0.76)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .shadow(
                    .inner(
                        color: Color.black.opacity(0.22),
                        radius: 0.4,
                        x: 0,
                        y: 0.6
                    )
                )
                .shadow(
                    .drop(
                        color: Color.white.opacity(0.8),
                        radius: 0,
                        x: 0,
                        y: 0.75
                    )
                )
            )
        }
        return AnyShapeStyle(
            LinearGradient(
                colors: [Color.blue.opacity(0.82), Color.blue],
                startPoint: .top,
                endPoint: .bottom
            )
            .shadow(
                .inner(
                    color: Color.black.opacity(0.35),
                    radius: 0.4,
                    x: 0,
                    y: 0.6
                )
            )
            .shadow(
                .drop(
                    color: Color.black.opacity(0.7),
                    radius: 0.4,
                    x: 0,
                    y: -0.75
                )
            )
        )
    }

    static func placeholderIconStyle(for colorScheme: ColorScheme)
        -> AnyShapeStyle
    {
        if colorScheme == .light {
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.32), Color.black.opacity(0.20),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .shadow(
                    .inner(
                        color: Color.black.opacity(0.18),
                        radius: 0.3,
                        x: 0,
                        y: 0.5
                    )
                )
                .shadow(
                    .drop(
                        color: Color.white.opacity(0.65),
                        radius: 0,
                        x: 0,
                        y: 0.75
                    )
                )
            )
        }
        return AnyShapeStyle(
            LinearGradient(
                colors: [Color.white.opacity(0.24), Color.white.opacity(0.36)],
                startPoint: .top,
                endPoint: .bottom
            )
            .shadow(
                .inner(
                    color: Color.black.opacity(0.35),
                    radius: 0.4,
                    x: 0,
                    y: 0.5
                )
            )
            .shadow(
                .drop(
                    color: Color.black.opacity(0.6),
                    radius: 0.3,
                    x: 0,
                    y: -0.75
                )
            )
        )
    }
}

enum FormatSwatch {
    static let fillOpacity = Tone.tint
    static let legendOpacity = Tone.medium
    static let strokeOpacity = Tone.bold
}
