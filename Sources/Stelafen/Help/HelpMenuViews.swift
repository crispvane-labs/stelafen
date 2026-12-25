import StelafenCore
import SwiftUI

public struct SearchHelpView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var query: String = ""
    @State private var selectedTopic: HelpTopicID = .featuresAndUsage

    public init() {}

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)
        let matches = HelpSearchEngine.search(query)

        VStack(alignment: .leading, spacing: 16) {
            Text("Search Help")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(palette.primaryText)

            TextField("Search Stelafen Help (supports AND, OR, NOT, \"phrase\", -exclude)", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(palette.primaryText)
                .padding(10)
                .background(palette.windowBackground)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 1.5)
                )

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    if matches.isEmpty {
                        Text("No matching Help topics.")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.primaryText)
                    } else {
                        ForEach(matches) { topic in
                            MonochromeActionButton(
                                topic.menuTitle,
                                isSelected: selectedTopic == topic,
                                fullWidth: true
                            ) {
                                selectedTopic = topic
                            }
                        }
                    }
                    Spacer()
                }
                .frame(width: 240)

                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(selectedTopic.menuTitle)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(palette.primaryText)
                        Text(selectedTopic.bodyMarkdown)
                            .font(.system(size: 13))
                            .foregroundStyle(palette.primaryText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 1.5)
                )
            }
        }
        .padding(20)
        .background(palette.windowBackground)
        .frame(minWidth: 680, minHeight: 460)
    }
}

public struct HelpTopicWindowView: View {
    @Environment(\.colorScheme) private var colorScheme
    public let topic: HelpTopicID

    public init(topic: HelpTopicID) {
        self.topic = topic
    }

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(topic.menuTitle)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(palette.primaryText)

                Text(topic.bodyMarkdown)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.primaryText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(24)
        }
        .background(palette.windowBackground)
        .frame(minWidth: 540, minHeight: 380)
    }
}

public struct AboutStelafenView: View {
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)

        VStack(spacing: 14) {
            if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
               let icon = NSImage(contentsOf: iconURL) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 72, height: 72)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(palette.inverseBackground)
                        .frame(width: 68, height: 68)
                    Text("♔")
                        .font(.system(size: 40))
                        .foregroundStyle(palette.inverseText)
                }
            }

            Text("Stelafen")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(palette.primaryText)

            Text("Version 0.1.0 (Slice 1 Foundation)")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.primaryText)

            Text("Monochrome macOS AI Chess Studio\nCopyright © 2026 CrispVane Labs")
                .font(.system(size: 12))
                .multilineTextAlignment(.center)
                .foregroundStyle(palette.primaryText)
        }
        .padding(28)
        .frame(width: 360, height: 240)
        .background(palette.windowBackground)
    }
}
