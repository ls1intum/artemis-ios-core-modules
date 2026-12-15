import Foundation

/// A native button substituted for a Markdown link with the matching destination.
public struct MarkdownInlineAction {
    let title: String
    let systemImage: String
    let summary: String
    let summaryActionTitle: String
    let open: (@MainActor () -> Void)?

    public init(title: String, systemImage: String, summary: String, summaryActionTitle: String, open: (@MainActor () -> Void)?) {
        self.title = title
        self.systemImage = systemImage
        self.summary = summary
        self.summaryActionTitle = summaryActionTitle
        self.open = open
    }
}
