import SwiftUI

extension View {
    @ViewBuilder
    func settingsDetailToolbar(
        title: String,
        onBack: (() -> Void)? = nil
    ) -> some View {
        #if os(macOS)
            navigationBarBackButtonHidden()
                .toolbar {
                    SettingsDetailToolbar(title: title, onBack: onBack)
                }
        #else
            self
        #endif
    }
}

#if os(macOS)
    private struct SettingsDetailToolbar: ToolbarContent {
        let title: String
        let onBack: (() -> Void)?

        var body: some ToolbarContent {
            if let onBack {
                ToolbarItem {
                    Button("Back", systemImage: "chevron.left", action: onBack)
                        .help("Back")
                }
            }
            if #available(macOS 26.0, *) {
                ToolbarItem {
                    titleLabel
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarSpacer(.flexible)
            } else {
                ToolbarItem {
                    titleLabel
                }
                ToolbarItem {
                    Spacer()
                }
            }
        }

        private var titleLabel: some View {
            Text(title)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .fixedSize()
                .padding(.leading, onBack == nil ? 12 : 0)
        }
    }
#endif
