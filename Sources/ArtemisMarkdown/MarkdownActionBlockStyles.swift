import SwiftUI
@preconcurrency import MarkdownUI

/// MarkdownUI sets the text of paragraphs, headings and table cells itself, so these block styles repeat the layout of
/// `Theme.gitHub` and put a cited paragraph in place of the text whenever the block contains an inline action.
struct MarkdownActionBlockStyles: ViewModifier {
    let actions: [URL: MarkdownInlineAction]
    let baseURL: URL?

    func body(content: Content) -> some View {
        content
            .markdownBlockStyle(\.paragraph) { configuration in
                text(configuration.label, source: configuration.content.renderMarkdown())
                    .fixedSize(horizontal: false, vertical: true)
                    .relativeLineSpacing(.em(0.25))
                    .markdownMargin(top: 0, bottom: 16)
            }
            .markdownBlockStyle(\.heading1) { configuration in
                VStack(alignment: .leading, spacing: 0) {
                    heading(configuration, level: 1, typography: .heading(scale: 2))
                        .relativePadding(.bottom, length: .em(0.3))
                        .markdownTextStyle { FontWeight(.semibold); FontSize(.em(2)) }
                    Divider().overlay(Color.divider)
                }
            }
            .markdownBlockStyle(\.heading2) { configuration in
                VStack(alignment: .leading, spacing: 0) {
                    heading(configuration, level: 2, typography: .heading(scale: 1.5))
                        .relativePadding(.bottom, length: .em(0.3))
                        .markdownTextStyle { FontWeight(.semibold); FontSize(.em(1.5)) }
                    Divider().overlay(Color.divider)
                }
            }
            .markdownBlockStyle(\.heading3) { configuration in
                heading(configuration, level: 3, typography: .heading(scale: 1.25))
                    .markdownTextStyle { FontWeight(.semibold); FontSize(.em(1.25)) }
            }
            .markdownBlockStyle(\.heading4) { configuration in
                heading(configuration, level: 4, typography: .heading(scale: 1))
                    .markdownTextStyle { FontWeight(.semibold) }
            }
            .markdownBlockStyle(\.heading5) { configuration in
                heading(configuration, level: 5, typography: .heading(scale: 0.875))
                    .markdownTextStyle { FontWeight(.semibold); FontSize(.em(0.875)) }
            }
            .markdownBlockStyle(\.heading6) { configuration in
                heading(configuration, level: 6, typography: .heading(scale: 0.85, isTertiary: true))
                    .markdownTextStyle { FontWeight(.semibold); FontSize(.em(0.85)); ForegroundColor(.tertiaryText) }
            }
            .markdownBlockStyle(\.tableCell) { configuration in
                text(configuration.label, source: configuration.content.renderMarkdown(), typography: configuration.row == 0 ? .tableHeader : .body)
                    .markdownTextStyle {
                        if configuration.row == 0 {
                            FontWeight(.semibold)
                        }
                        BackgroundColor(nil)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 13)
                    .relativeLineSpacing(.em(0.25))
            }
    }

    private func heading(_ configuration: BlockConfiguration, level: Int, typography: MarkdownActionParagraph.Typography) -> some View {
        text(configuration.label, source: Self.headingText(configuration.content.renderMarkdown(), level: level), typography: typography)
            .relativeLineSpacing(.em(0.125))
            .markdownMargin(top: 24, bottom: 16)
    }

    @ViewBuilder
    private func text(_ label: some View, source: String, typography: MarkdownActionParagraph.Typography = .body) -> some View {
        if let paragraph = MarkdownActionParagraph(source: source, baseURL: baseURL, actions: actions, typography: typography) {
            paragraph
        } else {
            label
        }
    }

    /// MarkdownUI renders a heading block in ATX form. The cited paragraph needs only its inline text.
    static func headingText(_ source: String, level: Int) -> String {
        let marker = String(repeating: "#", count: level) + " "
        return source.hasPrefix(marker) ? String(source.dropFirst(marker.count)) : source
    }
}
