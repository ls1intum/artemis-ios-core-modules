import Foundation

/// A native button substituted for a Markdown link with the matching destination.
public struct MarkdownInlineAction {
    public struct Group {
        let additionalActions: [MarkdownInlineAction]
        let badge: String
        let previousTitle: String
        let nextTitle: String
        let openTitle: String

        public init(additionalActions: [MarkdownInlineAction], badge: String, previousTitle: String, nextTitle: String, openTitle: String) {
            self.additionalActions = additionalActions
            self.badge = badge
            self.previousTitle = previousTitle
            self.nextTitle = nextTitle
            self.openTitle = openTitle
        }
    }

    let title: String
    let systemImage: String
    let summary: String
    let summaryActionTitle: String
    let open: (@MainActor () -> Void)?
    let group: Group?

    public init(title: String, systemImage: String, summary: String, summaryActionTitle: String,
                open: (@MainActor () -> Void)?, group: Group? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.summary = summary
        self.summaryActionTitle = summaryActionTitle
        self.open = open
        self.group = group
    }
}
